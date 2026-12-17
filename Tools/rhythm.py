"""An estimated rhythm part for a band mix. No score or song database needed."""

import numpy as np

import advice
import lesson

TUNING = [64, 59, 55, 50, 45, 40]
# Low E to high E. Use short barre shapes where an open shape is not available.
SHAPES = {
    "C": "x32010",
    "D♭": "x43121",
    "D": "xx0232",
    "E♭": "xx1343",
    "E": "022100",
    "F": "xx3211",
    "G♭": "xx4322",
    "G": "320003",
    "A♭": "xx6544",
    "A": "x02220",
    "B♭": "x13331",
    "B": "x24442",
    "Cm": "x35543",
    "D♭m": "x46654",
    "Dm": "xx0231",
    "E♭m": "xx4342",
    "Em": "022000",
    "Fm": "xx3111",
    "G♭m": "xx4222",
    "Gm": "xx5333",
    "A♭m": "xx6444",
    "Am": "x02210",
    "B♭m": "x13321",
    "Bm": "x24432",
}


def chord_notes(name):
    return [
        {"string": i, "fret": int(fret), "tech": ""}
        for i, fret in enumerate(reversed(SHAPES[name]), 1)
        if fret != "x"
    ]


def chords(samples, duration):
    # Fit 24 triads to acoustic pitch classes. A change costs evidence across several
    # frames, so a passing melody note does not trigger an immediate grip change.
    step = 0.125
    grid = np.arange(0, min(duration, len(samples) / lesson.RATE), step)
    chroma = lesson.chroma(samples, grid)
    templates, names = [], []
    for root, name in enumerate(lesson.NAMES):
        for third, suffix in [(4, ""), (3, "m")]:
            v = np.zeros(12)
            v[[root, (root + third) % 12, (root + 7) % 12]] = [1, 0.8, 0.85]
            templates.append(v)
            names.append(name + suffix)
    fit = chroma @ lesson.normalize(np.array(templates)).T
    score = np.zeros(len(names))
    trace = []
    for frame in fit:
        best = int(score.argmax())
        stay = score >= score[best] - 0.74
        trace.append(np.where(stay, np.arange(len(names)), best))
        score = np.where(stay, score, score[best] - 0.74) + frame
    state = int(score.argmax())
    path = np.empty(len(grid), dtype=int)
    for i in reversed(range(len(grid))):
        path[i] = state
        state = trace[i][state]
    bounds = [0, *(np.nonzero(np.diff(path))[0] + 1), len(path)]
    events = []
    for a, b in zip(bounds, bounds[1:]):
        label = path[a]
        strength = fit[a:b, label]
        good = np.flatnonzero(strength >= 0.72)
        if len(good) < 3:
            continue
        t = float(grid[a + good[0]])
        name = names[label]
        if events and events[-1]["chord"] == name:
            continue
        if events:
            events[-1]["duration"] = t - events[-1]["time"]
        events.append(
            {
                "time": t,
                "duration": duration - t,
                "notes": chord_notes(name),
                "bar": 0,
                "chord": name,
            }
        )
    if not events:
        raise ValueError(
            "No clear chords found. Try the Notes option or a clearer recording."
        )
    return TUNING, events


def cues(events, language="en"):
    tips = []
    for i, event in enumerate(events):
        name = event["chord"]
        notes = event["notes"]
        root = notes[-1]["string"]
        if i + 1 < len(events):
            following = events[i + 1]
            same = next(
                (n for n in notes if n["fret"] and n in following["notes"]), None
            )
            move = (
                advice.text(
                    language, "keep", string=same["string"], fret=same["fret"]
                )
                if same
                else advice.text(language, "form")
            )
            title = f"{name} → {following['chord']}"
        else:
            move = advice.text(language, "ring")
            title = advice.text(language, "hold", chord=name)
        tips.append(
            {
                "time": event["time"],
                "headline": title,
                "body": advice.text(
                    language, "strum", chord=name, string=root, move=move
                ),
                "chord": name,
            }
        )
    return tips
