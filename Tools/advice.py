"""The language of coaching text. Notes, chords and fixed field values stay the same."""

# Keep these codes in step with App/AdviceLanguage.swift.
LANGUAGES = {
    "en": "English",
    "de": "German",
    "es": "Spanish",
    "fr": "French",
    "id": "Indonesian",
    "it": "Italian",
    "nl": "Dutch",
    "pl": "Polish",
    "pt-BR": "Brazilian Portuguese",
    "vi": "Vietnamese",
    "tr": "Turkish",
    "ru": "Russian",
    "uk": "Ukrainian",
    "hi": "Hindi",
    "ja": "Japanese",
    "ko": "Korean",
    "zh-Hans": "Simplified Chinese",
    "zh-Hant": "Traditional Chinese",
}
# These scripts use wide characters and need fewer of them.
WIDE = {"ja", "ko", "zh-Hans", "zh-Hant"}


def language(req):
    code = req.get("language") or "en"  # Older queue entries have no language.
    if code not in LANGUAGES:
        raise ValueError("Choose an advice language in Settings.")
    return code


def instruction(code, fields, headline=None, body=None):
    """Ask Astra for another language. English prompts stay exactly as they were."""
    if code == "en":
        return ""
    text = (
        f"\nWrite {fields} in natural {LANGUAGES[code]}. Localize the meaning. "
        "Do not translate word for word from English. Use the wording, tone and usual "
        "guitar terms of a native-speaking teacher who talks to a student. "
        "Read the text again and rewrite anything that sounds translated or clipped. "
        "Keep chord symbols, pitch names, numbers and fixed field values unchanged."
    )
    if code in WIDE:
        headline, body = headline and min(headline, 25), body and min(body, 120)
    if headline:
        text += f" Use at most {headline} characters for each headline."
    if body:
        name = "each body" if headline else fields
        text += (
            f" Write {name} in complete sentences that connect to each other and make"
            f" sense on their own. Use at most {body} characters for {name}."
        )
    return text


# Text written on this Mac without Astra. Add a table here to translate it.
# Languages without a table use English.
BUILT_IN = {
    "en": {
        "opening": "Opening",
        "part": "Part {number}",
        "listen": ("Listen first", "Count along until the guitar comes back in."),
        "bend": (
            "Control the bend",
            "Listen for the target pitch at fret {fret}. Support the bend with a second finger and release it slowly.",
        ),
        "connect": (
            "Connect the notes",
            "Pick the first note. Use the fretting hand for the next note and keep both notes at the same volume.",
        ),
        "slide": (
            "Keep the slide smooth",
            "Keep even pressure on the string. Look at the target fret before you move.",
        ),
        "shift": (
            "Plan the position change",
            "This passage spans frets {low} to {high}. Loop the jump slowly and aim for a quiet shift.",
        ),
        "grip": (
            "Build the grip",
            "Play each string separately. Then sound the notes together and listen for any muted strings.",
        ),
        "pulse": (
            "Find the pulse",
            "Play the line at half speed. Match the spaces between notes before you increase the speed.",
        ),
        "strum": "Strum {chord} from string {string}. {move}",
        "keep": "Keep string {string} at fret {fret} if comfortable.",
        "form": "Form the next shape just above the strings before pressing.",
        "ring": "Let each note ring. Check the high strings for muted notes.",
        "hold": "Hold {chord}",
    },
    "ja": {
        "opening": "最初",
        "part": "パート {number}",
        "listen": ("まずは聴いてみよう", "ギターがもう一度入ってくるまで、拍を数えながら待ちましょう。"),
        "bend": (
            "チョーキングの音程を合わせる",
            "{fret}フレットのチョーキングは、目標の音を耳で覚えてから上げましょう。もう1本の指を添えて支え、ゆっくり戻します。",
        ),
        "connect": (
            "音をつなげる",
            "右手で弾くのは最初の音だけで、次の音は左手で鳴らします。2つの音が同じ大きさになるようにしましょう。",
        ),
        "slide": (
            "なめらかにスライドする",
            "弦を押さえる力を変えずに動かします。動き出す前に、行き先のフレットを見ておきましょう。",
        ),
        "shift": (
            "ポジション移動に備える",
            "このフレーズでは{low}〜{high}フレットを使います。移動するところだけをゆっくり繰り返して、余計な音が出ないようにしましょう。",
        ),
        "grip": (
            "コードの形を確かめる",
            "1弦ずつ鳴らして、音が出ていない弦がないか確かめます。そのあと、まとめて弾いてみましょう。",
        ),
        "pulse": (
            "リズムをつかむ",
            "まずは半分の速さで弾いてみましょう。音と音の間隔が安定してきたら、少しずつ速くします。",
        ),
        "strum": "{chord} を{string}弦から弾き始めます。{move}",
        "keep": "{string}弦{fret}フレットは、無理がなければ押さえたままにしましょう。",
        "form": "次のコードの形を弦のすぐ上で作ってから、押さえましょう。",
        "ring": "すべての音を響かせましょう。高音弦の音が詰まっていないかも確かめます。",
        "hold": "{chord} を響かせる",
    },
}


def text(code, name, **values):
    entry = BUILT_IN.get(code, BUILT_IN["en"])[name]
    if isinstance(entry, str):
        return entry.format(**values)
    return tuple(part.format(**values) for part in entry)
