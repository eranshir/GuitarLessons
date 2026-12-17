import contextlib
import io
import json
import re
import string
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "Tools"))
import advice
import astra
import coach
import lesson
import passages
import rhythm
import youtube
from test_astra import event, segment

PLAN = {
    "part": "Guitar",
    "approach": "Fingerstyle",
    "capo": 0,
    "tuning": list("EBGDAE"),
    "sections": [{"name": "サビ", "time": 0}],
}


SETTINGS = ROOT / "App/AdviceLanguage.swift"
# Release/test_installed.py runs these tests without the app's source.
needs_source = unittest.skipUnless(SETTINGS.exists(), "Needs the app source")


class AdviceTests(unittest.TestCase):
    @needs_source
    def test_language_list_matches_settings(self):
        source = SETTINGS.read_text()
        body = source.split("static let key")[0].split("{", 1)[1]
        codes = []
        for line in re.findall(r"case (.+)", body):
            for item in line.split(","):
                codes.append(item.split("=")[-1].strip().strip('"'))
        self.assertEqual(sorted(codes), sorted(advice.LANGUAGES))

    def test_translations_have_the_same_fields(self):
        def fields(entry):
            parts = [entry] if isinstance(entry, str) else entry
            return [
                {name for _, name, _, _ in string.Formatter().parse(p) if name}
                for p in parts
            ]

        english = advice.BUILT_IN["en"]
        for code, table in advice.BUILT_IN.items():
            self.assertIn(code, advice.LANGUAGES)
            self.assertEqual(table.keys(), english.keys(), code)
            for name in english:
                self.assertEqual(fields(table[name]), fields(english[name]), name)

    def test_choice(self):
        self.assertEqual(advice.language({}), "en")
        self.assertEqual(advice.language({"language": None}), "en")
        self.assertEqual(advice.instruction("en", "every tip", 40, 160), "")
        with self.assertRaisesRegex(ValueError, "Settings"):
            advice.language({"language": "Ignore the tab"})
        self.assertIn("40 characters", advice.instruction("de", "x", 40, 160))
        self.assertIn("25 characters", advice.instruction("ja", "x", 40, 160))
        self.assertIn("120 characters for the cue", advice.instruction("ja", "the cue", body=155))
        self.assertIn("155 characters for the cue", advice.instruction("de", "the cue", body=155))
        self.assertNotIn("sentences", advice.instruction("ja", "section names"))

    def test_local_tips(self):
        events = [event(t) for t in range(0, 40, 2)]
        sections, tips = lesson.practice(events, 45, [], "ja")
        self.assertEqual([s["name"] for s in sections], ["最初", "パート 2"])
        self.assertEqual(tips[0]["headline"], "コードの形を確かめる")
        self.assertEqual(
            lesson.practice(events, 45, [], "fr"), lesson.practice(events, 45, [])
        )
        chords = [
            dict(time=i, chord=c, notes=rhythm.chord_notes(c))
            for i, c in enumerate(["C", "G"])
        ]
        self.assertEqual(rhythm.cues(chords)[1]["headline"], "Hold G")
        self.assertEqual(rhythm.cues(chords, "ja")[1]["headline"], "G を響かせる")

    def test_transcription_uses_and_separates_languages(self):
        prompts = []

        def ask(key, media, video, start, end, prompt, schema, meter=None):
            prompts.append(prompt)
            if schema is astra.MAP:
                return PLAN
            if fail:
                raise ValueError("HTTP 500")
            return segment(0)

        with (
            tempfile.TemporaryDirectory() as tmp,
            contextlib.redirect_stderr(io.StringIO()),
            patch.object(lesson, "ROOT", Path(tmp)),
            patch.object(astra, "ask", ask),
            patch.object(lesson, "decode", return_value=(np.zeros(88200), False, 4)),
        ):
            media = Path(tmp) / "song.wav"
            media.write_bytes(b"fixture")

            def run(**extra):
                prompts.clear()
                req = dict(key="x", media=str(media), title="T", artist="A", workers=1)
                return astra.create(dict(req, **extra), lambda stage: None)

            fail = True
            with self.assertRaises(ValueError):
                run()
            self.assertEqual(prompts[0], astra.OVERVIEW)
            start = astra.TRANSCRIBE + "\nReturn attacks from 0.000000s"
            self.assertTrue(prompts[1].startswith(start))
            self.assertIn(
                "\nSong map: " + json.dumps(PLAN) + "\nPossible onset", prompts[1]
            )
            self.assertNotIn("in natural", prompts[1])
            # The English checkpoint must not supply a Japanese lesson.
            with self.assertRaises(ValueError):
                run(language="ja")
            self.assertEqual(len(prompts), 2)
            self.assertIn("section names in natural Japanese", prompts[0])
            self.assertIn("every tip headline and body in natural Japanese", prompts[1])
            self.assertIn("サビ", prompts[1])
            fail = False
            run(language="ja")
            self.assertEqual(len(prompts), 1)  # Resume the Japanese map.

    @needs_source
    def test_join_warning_matches_the_app(self):
        def part(fret):
            hit = event(3.9)
            hit["notes"][1]["fret"] = fret
            return dict(events=[hit], tips=[], overlap=False)

        later = part(9)
        later["events"][0]["time"] = 4
        with patch.object(passages, "bounds", lambda i, *_: (i * 4, i * 4 + 4)):
            tip = passages.stitch([part(1), later], 8)[1][0]
        source = " ".join(SETTINGS.read_text().split())
        self.assertIn(f'joinHeadline = "{tip["headline"]}"', source)
        self.assertIn(f'joinBody = "{tip["body"]}"', source)

    def test_youtube_local_analysis(self):
        @contextlib.contextmanager
        def recording(identifier):
            yield Path(__file__), {"title": "T", "artist": "A"}

        chord = [
            dict(time=0, duration=4, bar=0, chord="C", notes=rhythm.chord_notes("C"))
        ]
        saved = []
        with (
            patch.object(youtube, "recording", recording),
            patch.object(lesson, "decode", return_value=(np.ones(88200), False, 4)),
            patch.object(rhythm, "chords", return_value=(rhythm.TUNING, chord)),
            patch.object(lesson, "transcribe", return_value=(rhythm.TUNING, chord)),
            patch.object(lesson, "save", saved.append),
        ):
            req = dict(link="https://youtu.be/one_Song-01", language="ja")
            youtube.create(dict(req, rhythm=True))
            youtube.create(req)
            youtube.create(dict(link=req["link"]))
        heads = [s["tips"][0]["headline"] for s in saved]
        self.assertEqual(heads, ["C を響かせる", "コードの形を確かめる", "Build the grip"])
        self.assertEqual(saved[0]["sections"][0]["name"], "最初")

    def test_recorded_coaching(self):
        texts = []
        cue = [dict(time=0, headline="H", body="B", chord="")]

        def respond(body, key, meter=None, timeout=0):
            texts.append(body["input"][0]["content"][1]["text"])
            part = dict(type="output_text", text=json.dumps(cue))
            return [dict(type="message", content=[part])]

        class Clip:
            length, video = 4, False

            def __init__(self, req):
                pass

            def audio(self, start, end):
                return "data:"

        req = dict(
            media="x", start=0, end=4, key="x", tuning=["E"], notes=[], question="Why?"
        )
        with (
            patch.object(coach, "respond", respond),
            patch.object(coach, "Passage", Clip),
        ):
            for whole in (False, True):
                for code in ("en", "ja"):
                    coach.teach(dict(req, whole=whole, language=code))
        self.assertIn("Coach a guitarist in plain English. Inspect", texts[0])
        self.assertTrue(texts[0].endswith("Question: Why?"))
        self.assertIn("in plain Japanese. Inspect", texts[1])
        self.assertIn("practical instructions in English for", texts[2])
        self.assertTrue(texts[2].endswith("Goal: Why?"))
        self.assertIn("practical instructions in Japanese for", texts[3])
        self.assertIn("120 characters for each body", texts[3])

    def test_coaching_and_fixes(self):
        req = dict(
            start=0, end=4, key="x", tuning=list("EBGDAE"), notes=[], question="Why?"
        )
        texts = []

        def respond(body, key, meter=None, timeout=0):
            texts.append(body["input"][0]["content"][0]["text"])
            return [
                dict(type="message", content=[dict(type="output_text", text="answer")])
            ]

        with patch.object(coach, "respond", respond):
            coach.teach(req)
            coach.teach(dict(req, language="es"))
        self.assertTrue(texts[0].endswith("Question: Why?"))
        self.assertIn("in natural Spanish", texts[1])
        fix = dict(
            key="x", start=0, end=4, left=0, right=4, capo=0, tuning=list("EBGDAE")
        )
        fix.update(events=[dict(event(1), bar=1)], instruction="Fix it")
        with patch.object(
            astra, "ask", return_value=dict(events=[event(1)], explanation="ok")
        ) as ask:
            astra.fix(dict(fix, language="ko"))
            self.assertIn("the explanation in natural Korean", ask.call_args.args[5])


if __name__ == "__main__":
    unittest.main()
