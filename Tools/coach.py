"""A bounded client-side reader. Sends inline media directly to OpenAI on request."""

import base64
import io
import json
import math
import shutil
import subprocess
import urllib.error
import urllib.request
import wave
from datetime import datetime, timezone
from email.utils import parsedate_to_datetime

import advice
from usage import Meter
from fractions import Fraction
from pathlib import Path

FF = shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg"


def url(mime, data):
    return f"data:{mime};base64," + base64.b64encode(data).decode("ascii")


class Passage:
    def __init__(self, request):
        self.path = str(Path(request["media"]).resolve(strict=True))
        self.start = float(request["start"])
        self.length = float(request["end"]) - self.start
        limit = 900 if request.get("whole") else 14.001
        if not 0 < self.length <= limit or self.start < 0:
            raise ValueError("Choose a passage of up to 14 seconds.")
        self.video = None
        self.budget = 48
        if request["video"]:
            probe = subprocess.check_output(
                [
                    str(Path(FF).with_name("ffprobe")),
                    "-v",
                    "error",
                    "-protocol_whitelist",
                    "file",
                    "-show_streams",
                    "-of",
                    "json",
                    self.path,
                ],
                timeout=15,
            )
            s = next(
                s
                for s in json.loads(probe)["streams"]
                if s["codec_type"] == "video"
                and not s.get("disposition", {}).get("attached_pic")
            )
            self.video = {
                "duration_seconds": self.length,
                "width": s["width"],
                "height": s["height"],
                "source_fps": float(Fraction(s["avg_frame_rate"])),
                "has_audio": True,
            }

    def extract(self, t, length, args):
        if not (
            0 <= t < self.length and length > 0 and t + length <= self.length + 0.00001
        ):
            raise ValueError("Outside the selected passage.")
        return subprocess.check_output(
            [
                FF,
                "-v",
                "error",
                "-nostdin",
                "-protocol_whitelist",
                "file",
                "-ss",
                str(self.start + t),
                "-i",
                self.path,
                "-t",
                str(length),
                *args,
                "-",
            ],
            timeout=25,
        )

    def audio(self, t, stop):
        raw = self.extract(
            t, stop - t, ["-vn", "-ar", "16000", "-ac", "1", "-f", "s16le"]
        )
        b = io.BytesIO()
        with wave.open(b, "wb") as f:
            f.setparams((1, 2, 16000, 0, "NONE", "not compressed"))
            f.writeframes(raw)
        return url("audio/wav", b.getvalue())

    def read(self, call):
        if call["type"] == "video_metadata_call":
            return {
                "type": "video_metadata_call_output",
                "call_id": call["call_id"],
                "execution": "client",
                "output": self.video,
            }
        reply = {
            "type": "video_read_call_output",
            "call_id": call["call_id"],
            "execution": "client",
            "status": "completed",
        }
        try:
            first = float(call["start_seconds"])
            stop = min(self.length, float(call["end_seconds"]))
            if not 0 <= first < stop or call.get("video_id") != "passage":
                raise ValueError()
            data = {}
            if "frames" in call["modalities"]:
                opts = call["frames"]
                fps = float(opts["fps"])
                w, h = [int(opts["size"][k]) for k in ("width", "height")]
                if not (0 < fps <= 30 and 0 < w <= 1920 and 0 < h <= 1920):
                    raise ValueError()
                count = math.ceil((stop - first) * fps - 1e-8)
                if count > self.budget:
                    raise ValueError()
                self.budget -= count
                vf = ""
                if opts.get("crop"):
                    x, y, cw, ch = [
                        int(opts["crop"][k]) for k in ("x", "y", "width", "height")
                    ]
                    if (
                        min(x, y) < 0
                        or min(cw, ch) < 1
                        or x + cw > self.video["width"]
                        or y + ch > self.video["height"]
                    ):
                        raise ValueError()
                    vf = f"crop={cw}:{ch}:{x}:{y},"
                frames = []
                for i in range(count):
                    t = first + i / fps
                    buf = self.extract(
                        t,
                        self.length - t,
                        [
                            "-an",
                            "-frames:v",
                            "1",
                            "-vf",
                            vf + f"scale={w}:{h}",
                            "-f",
                            "image2pipe",
                            "-c:v",
                            "mjpeg",
                        ],
                    )
                    if not buf:
                        raise ValueError()
                    frames.append(
                        {"timestamp_seconds": t, "image_url": url("image/jpeg", buf)}
                    )
                data["frames"] = frames
            if "audio" in call["modalities"]:
                data["audio"] = {
                    "start_seconds": first,
                    "audio_url": self.audio(first, stop),
                }
            reply["output"] = data
        except (
            KeyError,
            TypeError,
            ValueError,
            OverflowError,
            subprocess.SubprocessError,
        ):
            reply["output"] = (
                "Unavailable. Try a shorter read within this passage and fewer frames."
            )
        return reply


class RateLimit(ValueError):
    def __init__(self, retry_after=0):
        super().__init__("OpenAI rate limit reached (HTTP 429). Try again later.")
        self.retry_after = retry_after


def limit_error(error):
    # A billing failure cannot be fixed by reducing concurrency.
    try:
        details = json.loads(error.read(16384)).get("error") or {}
        codes = (details.get("code"), details.get("type"))
    except (ValueError, AttributeError, OSError):
        codes = ()
    if any(
        code
        in (
            "insufficient_quota",
            "credit_balance_exhausted",
            "billing_hard_limit_reached",
        )
        or str(code).endswith(("_spend_limit_exceeded", "_usage_limit_exceeded"))
        for code in codes
    ):
        return ValueError(
            "OpenAI returned HTTP 429. Check account credit and spending limits before retrying."
        )
    headers = error.headers or {}
    for name, divisor in (("retry-after-ms", 1000), ("Retry-After", 1)):
        raw = headers.get(name)
        if not raw:
            continue
        try:
            delay = float(raw) / divisor
        except ValueError:
            try:
                delay = (
                    parsedate_to_datetime(raw) - datetime.now(timezone.utc)
                ).total_seconds()
            except (TypeError, ValueError, OverflowError):
                continue
        if math.isfinite(delay) and delay > 0:
            return RateLimit(delay)
    return RateLimit()


def respond(body, key, timeout=240, meter=None):
    if not key.strip().isascii() or not key.strip().isprintable() or " " in key.strip():
        raise ValueError("Check your API key.")
    req = urllib.request.Request(
        "https://api.openai.com/v1/responses",
        data=json.dumps(body).encode(),
        headers={
            "Content-Type": "application/json",
            "Authorization": "Bearer " + key.strip(),
        },
    )
    if meter:
        meter.start()
    try:
        with urllib.request.urlopen(req, timeout=timeout) as reply:
            response = json.load(reply)
    except urllib.error.HTTPError as e:
        if meter:
            meter.incomplete()
        if e.code == 429:
            raise limit_error(e) from None
        raise ValueError(
            f"OpenAI returned HTTP {e.code}. Check the key, model access and usage limits."
        ) from None
    except Exception:
        if meter:
            meter.incomplete()
        raise
    if meter:
        meter.finish(response)
    return response["output"]


def teach(req):
    language = advice.language(req)
    clip = Passage(req) if req.get("media") else None
    length = clip.length if clip else float(req["end"]) - float(req["start"])
    whole = req.get("whole")
    if not 0 < length <= (900 if whole else 14.001):
        raise ValueError("Choose a valid lesson passage.")
    if clip is None:
        instructions = (
            "Coach a guitarist using only the tab. No recording is available. "
            "Do not claim to hear or see the performance. "
            f"The passage lasts {length:.3f} seconds. "
        )
    elif whole:
        instructions = (
            "Teach a full guitar lesson on this recording. Use the audio. For video, inspect a few short visual samples "
            f"at important changes. Budget 48 frames total. Write practical instructions in {advice.LANGUAGES[language]} for the requested skill level. "
        )
    else:
        instructions = (
            f"Coach a guitarist in plain {advice.LANGUAGES[language]}. Inspect the provided passage. For video, request the audio and a few frames, "
            "at most 2 frames per second. Distinguish what you hear from inferred fingering. "
        )
    prompt = instructions + (
        "Give a concrete practice cue in 2 short sentences, up to 155 characters. No markdown. "
        "Tuning high to low: "
        + " ".join(req["tuning"])
        + ". Estimated tab by second, string/fret and effect: "
        + "\n".join(req["notes"])
        + "\nQuestion: "
        + req["question"]
        + advice.instruction(language, "the practice cue", body=155)
    )
    if whole:
        prompt = instructions + (
            "Return a JSON array only. Each element has time (number of seconds from start), headline (up to 38 characters), "
            "body (up to 150 characters), chord (shape, empty string if unclear). Start at 0, then a cue every 5 to 12 seconds, "
            "up to 90 cues. Explain the actual changes, rhythm and fingering. Treat the supplied tab as uncertain. "
            "No lyrics or generic praise. Tuning high to low: "
            + " ".join(req["tuning"])
            + ". Tab: time, then string/fret and effect.\n"
            + "\n".join(req["notes"])
            + "\nGoal: "
            + req["question"]
            + advice.instruction(language, "every headline and body", 38, 150)
        )
    content = [{"type": "input_text", "text": prompt}]
    body = {
        "model": "gpt-6.3-astra",
        "store": False,
        "include": ["reasoning.encrypted_content"],
        "input": [{"role": "user", "content": content}],
    }
    if clip and clip.video:
        body["tools"] = [{"type": "video_read", "execution": "client"}]
        content.insert(
            0,
            {
                "type": "input_video_reference",
                "execution": "client",
                "video_id": "passage",
            },
        )
    elif clip:
        content.insert(
            0, {"type": "input_audio", "audio_url": clip.audio(0, clip.length)}
        )
    meter = Meter()
    for _ in range(6):
        output = respond(body, req["key"], meter=meter)
        calls = [
            v for v in output if v["type"] in ("video_metadata_call", "video_read_call")
        ]
        if not calls:
            answer = " ".join(
                p["text"]
                for item in output
                if item["type"] == "message"
                for p in item["content"]
                if p["type"] == "output_text"
            )
            if answer.strip():
                if req.get("whole"):
                    return parse_tips(answer, length)
                return answer.strip()
            break
        if not clip:
            break
        body["input"].extend(output)
        body["input"].extend(clip.read(call) for call in calls)
    raise ValueError("Astra did not return a practice note. Try a shorter question.")


def parse_tips(text, length):
    try:
        cues = json.loads(
            text.strip().removeprefix("```json").removeprefix("```").removesuffix("```")
        )
        if not isinstance(cues, list) or not 1 <= len(cues) <= 100:
            raise ValueError()
        out = []
        for cue in cues:
            t = float(cue["time"])
            if not 0 <= t < length or (out and t <= out[-1]["time"]):
                raise ValueError()
            title, body = cue["headline"].strip(), cue["body"].strip()
            if not title or not body:
                raise ValueError()
            out.append(
                {
                    "time": t,
                    "headline": title[:45],
                    "body": body[:165],
                    "chord": str(cue.get("chord") or "")[:9],
                }
            )
        if out[0]["time"] > 2 or length - out[-1]["time"] > max(18, length / 8):
            raise ValueError()
        out[0]["time"] = 0
        return out
    except (ValueError, KeyError, TypeError, AttributeError):
        raise ValueError(
            "Astra returned an incomplete lesson. Your existing lesson is unchanged."
        ) from None
