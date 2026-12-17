"""Convert a local recording and optional Guitar Pro file to a private lesson."""

import json
import math
import shutil
import subprocess
import sys
import uuid
from pathlib import Path

import guitarpro
import numpy as np
import advice
import usage

HERE = Path(__file__).resolve().parent
ROOT = Path.home() / "Library/Application Support/GuitarLessons"
FF = shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg"
RATE = 22050
NAMES = ["C", "D♭", "D", "E♭", "E", "F", "G♭", "G", "A♭", "A", "B♭", "B"]


def decode(media):
    flags = ["-v", "error", "-protocol_whitelist", "file"]
    meta = json.loads(
        subprocess.check_output(
            [
                str(Path(FF).with_name("ffprobe")),
                *flags,
                "-show_streams",
                "-show_format",
                "-of",
                "json",
                str(media),
            ],
            timeout=20,
        )
    )
    length = float(meta["format"].get("duration", 0))
    if not 0.75 <= length <= 900:
        raise ValueError("Choose a recording from one second to 15 minutes long.")
    video = next(
        (
            s
            for s in meta["streams"]
            if s["codec_type"] == "video"
            and not s.get("disposition", {}).get("attached_pic")
        ),
        None,
    )
    raw = subprocess.check_output(
        [
            FF,
            *flags,
            "-nostdin",
            "-i",
            str(media),
            "-t",
            "900",
            "-vn",
            "-ac",
            "1",
            "-ar",
            str(RATE),
            "-f",
            "f32le",
            "-",
        ],
        timeout=120,
    )
    audio = np.frombuffer(raw, dtype="<f4")
    if len(audio) < RATE // 2 or np.max(abs(audio)) < 0.0001:
        raise ValueError("The recording has no detectable audio.")
    return audio, video, length


def waveform(audio):
    return [
        round(float(np.sqrt(np.mean(x * x))), 5) for x in np.array_split(audio, 480)
    ]


def technique(n):
    fx = n.effect
    if n.type.name == "dead":
        return "×"
    if fx.bend:
        return "b"
    if fx.slides:
        return "/"
    if fx.hammer:
        return "h/p"
    if fx.vibrato:
        return "~"
    if fx.harmonic:
        return "◇"
    if fx.palmMute:
        return "PM"
    if n.type.name == "tie":
        return "tie"
    return ""


def guitar_tracks(song):
    return [
        t for t in song.tracks if not t.isPercussionTrack and 4 <= len(t.strings) <= 8
    ]


def read_score(path, track_index):
    song = guitarpro.parse(str(path))
    tracks = guitar_tracks(song)
    if not tracks:
        raise ValueError("This tab has no supported string tracks.")
    track = (
        tracks[track_index]
        if 0 <= track_index < len(tracks)
        else next((t for t in tracks if len(t.strings) == 6), tracks[0])
    )
    tuning = [s.value + track.offset for s in track.strings]
    beats, sections, bars = {}, [], {}
    for m in track.measures:
        tick = (m.start - 960) / 960
        bars[m.number] = tick
        if m.header.marker:
            sections.append((tick, m.header.marker.title.strip()))
        for v in m.voices:
            for b in v.beats:
                if not b.notes:
                    continue
                at = (b.start - 960) / 960
                group = beats.setdefault(
                    at, {"bar": m.number, "notes": [], "length": b.duration.time / 960}
                )
                if b.effect.chord and b.effect.chord.name:
                    group["chord"] = b.effect.chord.name.strip()
                for n in b.notes:
                    if 0 < n.string <= len(tuning) and 0 <= n.value <= 36:
                        group["notes"].append(
                            {"string": n.string, "fret": n.value, "tech": technique(n)}
                        )
    beats = sorted((x, y) for x, y in beats.items() if y["notes"])
    if len(beats) < 2:
        raise ValueError("Select a track with more notes.")
    return song, track, tuning, beats, sections, bars


def normalize(x):
    return x / np.maximum(0.0001, np.linalg.norm(x, axis=1, keepdims=True))


def chroma(samples, grid):
    # Compare pitch classes, allowing different timbres and octave doubling.
    freqs = np.fft.rfftfreq(4096, 1 / RATE)
    mask = (freqs > 68) & (freqs < 1500)
    pitches = 69 + 12 * np.log2(freqs[mask] / 440)
    diff = (pitches[:, None] - np.arange(12) + 6) % 12 - 6
    weights = np.exp(-0.5 * (diff / 0.42) ** 2)
    buf = np.pad(samples, 2048)
    result = []
    for part in np.array_split(grid, math.ceil(len(grid) / 256)):
        chunks = buf[(part * RATE).astype(int)[:, None] + np.arange(4096)]
        spectrum = abs(np.fft.rfft(chunks * np.hanning(4096)))[:, mask]
        result.append((spectrum**1.5) @ weights)
    return normalize(np.vstack(result))


def align(audio, beats, tuning, end):
    # Banded dynamic time warping. Allow slow/fast passages and short lead-ins.
    total = len(audio) / RATE
    n = min(5000, max(40, int(total * 14)))
    grid = np.arange(n) * total / n
    target = chroma(audio, grid)
    score = np.zeros((n, 12))
    start = beats[0][0]
    step = (end - start) / n
    for at, b in beats:
        i = round((at - start) / step)
        j = max(i + 1, round((at + b["length"] - start) / step))
        for note in b["notes"]:
            if note["tech"] != "×":
                p = tuning[note["string"] - 1] + note["fret"]
                score[i:j, p % 12] += 1
    score = normalize(score)
    radius = min(n // 3, max(15, int(n * 0.12)))
    trace = np.zeros((n, 2 * radius + 1), np.int8)
    prev = np.full(n + 3, 1e8)
    prev[: radius + 1] = np.arange(radius + 1) * 0.04
    previous = prev.copy()
    for i in range(n):
        a, z = max(0, i - radius), min(n, i + radius + 1)
        d = 1 - target[a:z] @ score[i]
        options = np.stack(
            [prev[a + 1 : z + 1], prev[a:z] + 0.18, previous[a + 1 : z + 1] + 0.18]
        )
        cur = np.full(n + 3, 1e8)
        cur[a + 2 : z + 2] = d + options.min(axis=0)
        trace[i, : z - a] = options.argmin(axis=0)
        previous, prev = prev, cur
    j = (
        n
        - radius
        + int(
            np.argmin(prev[n - radius + 2 : n + 2] + np.arange(radius, 0, -1) * 0.045)
        )
    )
    i = n - 1
    path = []
    while i >= 0 and j >= 0:
        path.append([start + i * step, grid[j]])
        w = trace[i, j - max(0, i - radius)]
        i -= 2 if w == 2 else 1
        j -= 2 if w == 1 else 1
    path.reverse()
    if len(path) < 2:
        raise ValueError("Cannot align the tab. Check the track and recording.")
    return path


def tab_events(beats, anchors, duration):
    xs, ys = np.transpose(anchors)

    def time(t):
        return float(np.interp(t, xs, ys))

    result = []
    for i, (x, b) in enumerate(beats):
        t = time(x)
        stop = time(x + b["length"]) if i + 1 < len(beats) else min(duration, t + 2.8)
        result.append(
            {
                "time": round(t, 4),
                "duration": round(max(0.055, stop - t), 4),
                "notes": b["notes"],
                "bar": b["bar"],
                "chord": b.get("chord", ""),
            }
        )
    return result, time


def transcribe(audio):
    helper = HERE / "pitch"
    model = HERE / "nmp.mlmodelc"
    if not model.exists():
        raise ValueError(
            "Install the local Basic Pitch model or choose a Guitar Pro tab."
        )
    estimates = json.loads(
        subprocess.check_output(
            [str(helper), str(model)], input=audio.tobytes(), timeout=240
        )
    )
    tuning = [64, 59, 55, 50, 45, 40]
    # Greedy playable positions for a sketch. Avoid assigning two pitches to one string.
    events = []
    hand = 4
    for a, b, p, amp in estimates:
        if not 40 <= p <= 85 or amp < 0.24 or b - a < 0.075:
            continue
        if not events or a - events[-1]["time"] > 0.048:
            events.append({"time": a, "duration": b - a, "notes": [], "bar": 0})
        e = events[-1]
        used = {x["string"] for x in e["notes"]}
        choices = [
            (abs(p - v - hand) + 0.13 * (p - v), i + 1, int(p - v))
            for i, v in enumerate(tuning)
            if 0 <= p - v <= 21
            and i + 1 not in used
            and (not used or not p - v or abs(p - v - hand) <= 4)
        ]
        if not choices:
            continue
        _, string, fret = min(choices)
        if fret:
            hand = fret
        e["notes"].append({"string": string, "fret": fret, "tech": ""})
    events = [e for e in events if e["notes"]]
    if len(events) < 2:
        raise ValueError("No clear guitar line. Try a cleaner recording or add a tab.")
    return tuning, events


def practice(events, duration, sections, language="en"):
    if not sections or sections[0]["time"] > 3:
        sections.insert(0, {"time": 0, "name": advice.text(language, "opening")})
    sections[0]["time"] = 0
    if len(sections) == 1:
        for i in range(30, int(duration - 5), 30):
            e = next((e for e in events if e["time"] >= i), None)
            if e and e["time"] - sections[-1]["time"] > 6:
                sections.append(
                    {
                        "time": e["time"],
                        "name": advice.text(language, "part", number=len(sections) + 1),
                    }
                )
    tips = []
    for i in np.arange(0, duration, 9.0):
        group = [e for e in events if i <= e["time"] < i + 9]
        notes = [n for e in group for n in e["notes"]]
        fx = {n["tech"] for n in notes}
        frets = [n["fret"] for n in notes if n["fret"]]
        if not notes:
            cue = advice.text(language, "listen")
        elif "b" in fx:
            f = next(n["fret"] for n in notes if n["tech"] == "b")
            cue = advice.text(language, "bend", fret=f)
        elif "h/p" in fx:
            cue = advice.text(language, "connect")
        elif "/" in fx:
            cue = advice.text(language, "slide")
        elif frets and max(frets) - min(frets) > 4:
            cue = advice.text(language, "shift", low=min(frets), high=max(frets))
        elif any(len(e["notes"]) > 1 for e in group):
            cue = advice.text(language, "grip")
        else:
            cue = advice.text(language, "pulse")
        chord = next((e["chord"] for e in group if e.get("chord")), "")
        tips.append(
            {"time": float(i), "headline": cue[0], "body": cue[1], "chord": chord}
        )
    return sections, tips


def create(req, anchors=None):
    language = advice.language(req)
    media = Path(req["media"]).expanduser().resolve(strict=True)
    audio, video, duration = decode(media)
    sections = []
    if req.get("rhythm"):
        from rhythm import chords

        tuning, events = chords(audio, duration)
        title, artist = media.stem, "Local recording"
        source, mode = (
            "Simplified major and minor chords · standard tuning",
            "Estimated chords",
        )
    elif req.get("tab"):
        tab = Path(req["tab"]).expanduser().resolve(strict=True)
        song, track, tuning, beats, markers, _bars = read_score(
            tab, req.get("track", -1)
        )
        end = max(
            beats[-1][0] + beats[-1][1]["length"], (track.measures[-1].end - 960) / 960
        )
        anchors = anchors or align(audio, beats, tuning, end)
        events, time = tab_events(beats, anchors, duration)
        sections = [
            {"time": time(t), "name": name}
            for t, name in markers
            if name and time(t) < duration
        ]
        # Merge coincident section markers from the lead-in.
        sections = [
            s
            for i, s in enumerate(sections)
            if i == 0 or s["time"] - sections[i - 1]["time"] > 0.3
        ]
        title, artist = song.title, song.artist
        source = f"{tab.name} · {track.name}"
        mode = "Tab · estimated timing"
    else:
        tuning, events = transcribe(audio)
        title, artist = media.stem, "Local recording"
        source, mode = "Basic Pitch · standard tuning", "Estimated notes"
    sections, tips = practice(events, duration, sections, language)
    if req.get("rhythm"):
        from rhythm import cues

        tips = cues(events, language)
    result = {
        "id": str(uuid.uuid4()),
        "usage": usage.empty(),
        "title": req.get("title") or title or media.stem,
        "artist": req.get("artist") or artist or "Local recording",
        "media": str(media),
        "video": bool(video),
        "source": source,
        "mode": mode,
        "duration": duration,
        "tuning": [NAMES[p % 12] for p in tuning],
        "wave": waveform(audio),
        "events": events,
        "sections": sections,
        "tips": tips,
    }
    return result


def save(data):
    directory = ROOT / "Lessons"
    directory.mkdir(parents=True, exist_ok=True)
    dest = directory / (str(uuid.UUID(data["id"])) + ".json")
    tmp = dest.with_suffix(".tmp")
    tmp.write_text(json.dumps(data, ensure_ascii=False, allow_nan=False))
    tmp.replace(dest)
    return str(dest)


if __name__ == "__main__":
    try:
        request = json.load(sys.stdin)
        if request.get("action") == "clearTemporaryMedia":
            import youtube

            youtube.sweep()
            print("true")
        elif request.get("action") == "astra":
            import astra
            import signal

            import os
            import threading

            def stop_analysis(*_):
                # Pool threads may be waiting on a long HTTP response. All
                # checkpoints are atomic. Do not wait or dispatch more paid work.
                if threading.active_count() > 1:
                    astra.youtube.cleanup_current()
                    os._exit(143)
                sys.exit("Analysis stopped.")

            signal.signal(signal.SIGTERM, stop_analysis)

            def progress(stage):
                sys.stderr.write("@stage " + stage + "\n")
                sys.stderr.flush()

            result = astra.create(request, progress)
            print(json.dumps(result))
        elif request.get("action") == "youtube":
            import signal
            import youtube

            signal.signal(signal.SIGTERM, lambda *_: sys.exit("Import cancelled."))
            result = youtube.create(
                request, lambda stage: print(stage, file=sys.stderr, flush=True)
            )
            print(json.dumps(result))
        elif request.get("action") in {"tabScan", "tabStatus", "tabSearch", "tabFiles"}:
            import tab_library

            action = request["action"]
            if action == "tabScan":
                result = tab_library.scan.update(
                    tab_library.index(),
                    request["folders"],
                    lambda stage: print("@stage " + stage, file=sys.stderr, flush=True),
                )
            elif action == "tabSearch":
                result = tab_library.browse(request["query"])
            elif action == "tabFiles":
                result = tab_library.read("files")
            else:
                result = tab_library.status()
            print(json.dumps(result))
        elif request.get("action") == "tracks":
            print(
                json.dumps(
                    [t.name for t in guitar_tracks(guitarpro.parse(request["tab"]))]
                )
            )
        elif request.get("action") == "fix":
            from astra import fix

            print(json.dumps(fix(request), allow_nan=False))
        elif request.get("action") == "coach":
            from coach import teach

            print(json.dumps(teach(request)))
        else:
            print(json.dumps(save(create(request))))
    except subprocess.TimeoutExpired:
        sys.exit("Analysis timed out. Try a shorter recording.")
    except subprocess.CalledProcessError:
        sys.exit("Cannot read this recording. Try an unprotected audio or video file.")
    except Exception as error:  # noqa: BLE001 - convert decoder errors to a short UI message
        sys.exit(str(error)[:360] or "Could not read the selected files.")
