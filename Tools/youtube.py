"""Temporary inputs for analysis. The player uses only the video ID."""

from contextlib import contextmanager
import fcntl
import shutil

import json
import os
from pathlib import Path
import re
import signal
import subprocess
import sys
import tempfile
from urllib.parse import parse_qs, urlsplit

import lesson

INVALID = "Paste a YouTube video link, such as https://youtu.be/VIDEO_ID."
UNAVAILABLE = (
    "YouTube did not provide a public recording. Check the link and connection, "
    "or use Local file with a recording you have permission to use."
)
MAX_BYTES = 250 * 1024 * 1024


def video_id(link):
    # Never pass a user-supplied URL, tracking query or playlist to the downloader.
    try:
        url = urlsplit(link.strip())
        if url.scheme not in ("http", "https"):
            raise ValueError
        host = url.netloc.lower()
        path = url.path.strip("/").split("/")
        if host == "youtu.be" and len(path) == 1:
            value = path[0]
        elif host in (
            "youtube.com",
            "www.youtube.com",
            "music.youtube.com",
            "m.youtube.com",
        ):
            if path == ["watch"]:
                (value,) = parse_qs(url.query, keep_blank_values=True).get("v", [])
            elif len(path) == 2 and path[0] in ("shorts", "embed", "live"):
                value = path[1]
            else:
                raise ValueError
        else:
            raise ValueError
        if not re.fullmatch(r"[A-Za-z0-9_-]{11}", value):
            raise ValueError
        return value
    except ValueError:
        raise ValueError(INVALID) from None


def download(identifier, folder):
    # Keep the worker independent of the user's browser, plug-ins and command-line defaults.
    cmd = [
        sys.executable,
        "-B",
        "-m",
        "yt_dlp",
        "--ignore-config",
        "--no-plugin-dirs",
        # Node ships with the Mac package. Development also supports Deno.
        "--js-runtimes", "node",
        "--no-remote-components",
        "--no-cache-dir",
        "--no-playlist",
        "--no-progress",
        "--socket-timeout",
        "15",
        "--retries",
        "2",
        "--fragment-retries",
        "2",
        "--extractor-retries",
        "1",
        "--abort-on-unavailable-fragments",
        "--max-filesize",
        str(MAX_BYTES),
        "--match-filters",
        "availability=public & !is_live & !is_upcoming & duration>=1 & duration<=900 & age_limit<=?17",
        "-f",
        "bv[height<=720][vcodec^=avc1]+ba[ext=m4a]/b[height<=720][vcodec^=avc1][ext=mp4]/ba[ext=m4a]/ba",
        "--merge-output-format",
        "mp4",
        "-o",
        "recording.%(ext)s",
        "--print",
        "after_move:%(.{id,title,artist,uploader,filepath})j",
        "--no-simulate",
        "--",
        "https://www.youtube.com/watch?v=" + identifier,
    ]
    with subprocess.Popen(
        cmd,
        cwd=folder,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    ) as child:
        try:
            output, _ = child.communicate(timeout=240)
        finally:
            if child.poll() is None:
                try:
                    os.killpg(child.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
    if child.returncode:
        raise ValueError(UNAVAILABLE)
    if not output.strip():
        raise ValueError(
            "Choose one public video up to 15 minutes and 250 MB. Live and restricted videos are unavailable."
        )
    try:
        info = json.loads(output)
        path = (folder / info["filepath"]).resolve(strict=True)
        if (
            info["id"] != identifier
            or path.parent != folder.resolve()
            or path.stem != "recording"
            or not path.is_file()
            or path.stat().st_size > MAX_BYTES
        ):
            raise ValueError
    except (OSError, ValueError, KeyError, TypeError):
        raise ValueError(UNAVAILABLE) from None
    if path.suffix not in (".mp4", ".m4a"):
        # Convert audio-only formats that AVPlayer cannot open.
        converted = folder / "audio.m4a"
        subprocess.run(
            [
                lesson.FF,
                "-nostdin",
                "-v",
                "error",
                "-protocol_whitelist",
                "file",
                "-i",
                str(path),
                "-vn",
                "-t",
                "901",
                "-c:a",
                "aac",
                "-b:a",
                "160k",
                str(converted),
            ],
            check=True,
            timeout=90,
        )
        path = converted
    return path, info


_current = None


def cleanup_current():
    # The parallel Astra worker can exit immediately on cancellation.
    if _current is not None:
        shutil.rmtree(_current, ignore_errors=True)


def sweep():
    root = lesson.ROOT / "TemporaryMedia"
    if not root.is_dir() or root.is_symlink():
        return
    for folder in root.glob("job-*"):
        if folder.is_symlink():
            continue
        try:
            with (folder / ".active").open("rb") as handle:
                # A worker can outlive the main app. Never touch its input.
                fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
                shutil.rmtree(folder)
        except (FileNotFoundError, BlockingIOError, NotADirectoryError):
            continue


@contextmanager
def recording(identifier):
    global _current
    root = lesson.ROOT / "TemporaryMedia"
    root.mkdir(mode=0o700, parents=True, exist_ok=True)
    sweep()
    with tempfile.TemporaryDirectory(prefix="job-", dir=root) as tmp:
        folder = Path(tmp)
        with (folder / ".starting").open("xb") as handle:
            fcntl.flock(handle, fcntl.LOCK_EX)
            (folder / ".starting").rename(folder / ".active")
            _current = folder
            try:
                yield download(identifier, folder)
            finally:
                _current = None
                if folder.exists():
                    shutil.rmtree(folder)


def create(request, progress=lambda stage: None):
    identifier = video_id(request["link"])
    with recording(identifier) as (source, info):
        progress("transcribing")
        data = lesson.create(
            {
                "media": str(source),
                "title": info.get("title") or identifier,
                "artist": info.get("artist") or info.get("uploader") or "YouTube",
                "rhythm": request.get("rhythm", False),
                "language": request.get("language"),
            }
        )
        data["media"] = ""
        data["videoID"] = identifier
        data["source"] += " · https://youtu.be/" + identifier
        return lesson.save(data)
