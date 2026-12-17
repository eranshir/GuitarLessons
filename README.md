# Guitar Lessons

A free, open source Mac practice player for learning a particular recording. Start with a YouTube link or a local recording. A Guitar Pro file is optional. The app builds a lesson with time-linked tablature, a fretboard, section markers and short practice cues.

**Guitar Lessons in action · 14 seconds**

https://github.com/user-attachments/assets/85e7e00d-a5c0-496e-9be5-c01a4c8dc358

*Watch [Alisa Gladyseva play Spanish Romance](https://commons.wikimedia.org/wiki/File:Alisa_Gladyseva-Romanza_Espa%C3%B1ola.ogv), then follow the same passage on the fretboard.*

[Download for Mac](https://guitar-lessons.studio/) · [Installation and support](https://guitar-lessons.studio/support/)

Created by **Eran Shir**. This repository contains the source for the development build. To build from a fresh checkout, [supply a guitar SoundFont](#build-on-a-mac). To preview the website, see [Website preview](#website-preview).

## License and responsibility

The original source, website, documentation and original example lessons are available under the [Apache License 2.0](LICENSE). See [NOTICE](NOTICE) for attribution, including the Swift adaptations of [Basic Pitch](https://github.com/spotify/basic-pitch). Dependencies and separately supplied assets retain their own licenses. This repository contains no personal tab collection, Composer database, sound bank, model weights, commercial recordings or private lessons.

Guitar Lessons is provided **AS IS**, without warranties, subject to applicable law. You are responsible for your use, including permissions to download, process and distribute content, any third-party fees and what you share. See sections 7 and 8 of the license. The [website terms](Website/terms.md) and [privacy policy](Website/privacy.md) describe the website and the Mac app. They do not restrict rights under the open-source license.

Report reproducible bugs and feature requests in [GitHub Issues](https://github.com/eranshir/GuitarLessons/issues). Issues are public. Remove private information and never post keys, recordings or private lessons.

## First launch

Play the first bar of **First Light** or click a note to hear it. Select **Get started** to set up Astra. You can skip setup. Select **Play First Light** to add the full eight-bar study to your library. Press Space to play. The study works offline and needs no account or recording.

To use Astra, [create an OpenAI API key](https://platform.openai.com/api-keys). Paste it into the secure field and select **Save & continue**. The app saves the key in macOS Keychain. Setup does not send the key to OpenAI or check that the account can use Astra. OpenAI charges separately for API use. You can add, replace or remove the key in **Settings**.

The welcome screen appears once after you install this update. To see it again, choose **Help → Welcome to Guitar Lessons**.

## Mac updates

If you have 0.17, replace the app once with the [latest download](https://guitar-lessons.studio/). The distributed app checks daily while open. Choose **Guitar Lessons → Check for Updates…** to check immediately. Use **Settings** to disable daily checks or enable automatic downloads and installation on quit. Finish active work before restarting.

The distributed build uses [Sparkle](https://sparkle-project.org/) to verify signed updates. Local development builds omit the updater so they stay independent of published releases.

## Portable lessons

In version 0.18, double-click a .glesson or .glessons file in Finder, or drag one or more files onto the main window. The app opens the last valid lesson. Opening the same file again reuses an identical library copy and preserves any local edits.

Choose **File → Open Lesson File** (Command-O) to add a .glesson file to the library. Version 0.18 loads the YouTube player for linked lessons. Choose **Tab only** to play the score offline. On an older imported tab, choose **Link YouTube…** and paste the original video link. Use **Imported tab → Change video…** to replace or remove the link.

Choose **File → Export Lesson File** (Shift-Command-E) to save the score and timing. Linked lessons include the YouTube video ID by default. Clear that option for privacy or compatibility with version 0.17. Section names and practice text require an extra selection. Review the labels before sharing. The file excludes the recording, private paths, keys and usage history. See [lesson files](Website/lessons.md) for the draft format.

## Website preview

Run the following commands at the repository root with Python 3.11 or later, jsonschema 4, OpenSSL 3, Pandoc 3.8 or later and Wrangler 4 installed. The checks compare the original study, sample files and a signed test edition. Use a matching zlib for exact gzip reproduction. The [header configuration](https://developers.cloudflare.com/workers/static-assets/headers/) applies to the local static site. Serve the generated build/Website folder through the local Worker for [private website statistics](Website/REPORT.md).

~~~sh
python3 Website/check.py
python3 Website/build.py
WRANGLER_SEND_METRICS=false wrangler dev --local --ip 127.0.0.1 --port 8799 --var LOCAL_REPORT:1 --config Website/wrangler.jsonc
~~~

The homepage includes the 14-second film and links to the Mac app, Community and developer documentation. The film uses an excerpt of [Alisa Gladyseva’s performance](https://commons.wikimedia.org/wiki/File:Alisa_Gladyseva-Romanza_Espa%C3%B1ola.ogv). The student scene is illustrative. The browser loads the film when you select **Watch the film**.

To add the private **Download for Mac** button on this Apple silicon Mac, run `./build.sh` and then `python3 Website/build.py --local-app`. The script checks both Mac binaries, creates a disk image and includes its checksum. The image contains the local development app. It lacks Apple notarization and the external analysis tools. Keep this build on the loopback server. Run `python3 Website/build.py` without the flag to remove development downloads from the site before preparing a public build.

See the [direct download instructions](Release/README.md) for the notarized build. The site has a film, example files and draft policy pages. The public domain is closed. Confirm the publisher, contact channels, rights, terms, privacy and launch configuration before publication.

## Start with a YouTube link

1. Press Command-N. Paste the link to one public YouTube video. Use a recording that you have permission to download. The limits are 15 minutes and 250 MB.
2. **YouTube · Astra** opens by default if you have a saved key. Otherwise, the app selects **YouTube · Local**. To use Astra, select **YouTube · Astra**. Select **Queue with Astra** to send the full audio and sampled video frames to OpenAI. Only use recordings you have permission to share. This is a paid operation.
3. Astra first maps the main guitar part, tuning, capo and sections. It then transcribes up to ten passages at once with high reasoning effort. Each passage covers up to 20 seconds, plus short overlaps for continuity. The Mac supplies possible attack times from the recording. Astra supplies the timed notes, finger numbers, picking actions and practice tips.
4. When the job is ready, click **Open** in the queue. Use the arrow keys to step through the tab. The right hand label shows the stroke or picking fingers and string numbers. String 1 is the highest. The fretboard shows the left hand. Use **Symbols and timing** to check the tuning and capo.

**Passages at once** starts at 10. Choose any value from 1 to 10. The app remembers your choice for new lessons. This setting applies to a single song. The queue still runs one song at a time. With one passage at a time, Astra can use the previous grip directly. Parallel requests share the same song map and return notes in the overlap, up to 0.8 seconds on each side. That can increase token costs. The app matches attacks by time, string and fret. When it detects a conflict, choose **Review joins** above the tab to loop the transition. Matching cannot guarantee that every note is correct.

The countdown accounts for the number of active requests. When OpenAI limits the request rate, the app pauses new requests and halves the number of simultaneous passages. Several refusals from the same group cause one reduction. Repeated limits reduce 10 to 5, then 2, then 1. The app waits at least as long as the server requests. The initial delay is about four seconds and doubles after repeated limits. The app adds one slot at a time as requests succeed. It can retry a rate-limited song map or passage up to four times. Credit and spending limits stop analysis. If a passage fails permanently, the app finishes the other active requests and saves their results. Retry reuses completed passages, including those that finished out of order.

Each analysis makes one overview request and one request per passage. It can recheck each passage once for transcription errors. Rate limit retries are separate. **Stop** ends local processing. OpenAI can still charge for requests already sent. Start again with the same recording to resume completed passages. Partial results stay in the local Analysis folder until the lesson saves. A YouTube retry downloads a fresh temporary input. It can reuse completed passages if the file and analysis settings match. The app requests no response storage. OpenAI retention rules can still apply.

For a saved lesson, click **Transcribe both hands**. This saves a separate lesson. It uses the original local file or makes a new temporary YouTube download. **Ask Astra** provides coaching on an existing tab.

**YouTube · Local** provides quick chord changes or estimated notes without calling OpenAI. This mode has no right hand analysis. An Astra failure never switches you to this mode.

Astra can infer several plausible fingerings for the same sound. The labels **visible**, **inferred** and **uncertain** report the model's assessment. Still images and album covers give no evidence of exact hand positions. Video sampling can miss fast movements. A mixed recording can obscure the guitar. Check difficult passages at reduced speed.

### Playback and temporary recordings

For a YouTube lesson, the app loads the [official YouTube player](https://developers.google.com/youtube/iframe_api_reference) in a nonpersistent Mac web view. Opening a lesson connects to YouTube. Playback starts on request. The tab, hand guide and practice cues follow the player clock. You can seek, loop and select a speed supported by the player. A stream can buffer. Timing can vary near jumps. Use **Tab only** to practise offline. If YouTube blocks playback, choose **Retry YouTube** or **Open on YouTube**. The external browser cannot synchronize the tab.

Both the development build and the direct download use yt-dlp for temporary analysis. It ignores playlists and browser cookies. It stores temporary media under the app's TemporaryMedia folder. After a job succeeds, fails or stops, the app removes that job's folder. It checks for abandoned jobs on launch and before the next download. Lessons retain the video ID, waveform summary, tab and coaching data. Local file imports keep their original paths. The app leaves the files you supply untouched.

Use only recordings you have permission to download, analyze and send. Temporary storage does not grant permission under the [YouTube terms](https://www.youtube.com/static?template=terms) or [developer policies](https://developers.google.com/youtube/terms/developer-policies). Review this analysis path before distribution.

## Start with a local recording

1. Open **Guitar Lessons**. Choose a saved recording from **Library**, or choose **New lesson**.
2. Select **Local file** and choose a recording, preferably one that Apple’s media player can play. An optional YouTube or Spotify link looks up the title only.
3. Search the local tab folder by artist, title or venue. Pick the version and track. Without a tab, the app estimates the notes in standard tuning.
4. Choose **Add to queue**. When the job is ready, click **Open**. Start playback with Space. Gold circles show the current notes. Green rings show the next notes.
5. Choose a section, or click a note to pause there. The left and right arrows step through notes. **Practice at 60%** repeats the current cue.
6. For a custom loop, press A at the start and B at the end. Press L to toggle repeat. Select a speed to change it.
7. If timing drifts, pause on a distinctive sound. Open **Symbols and timing**. Choose the corresponding note and save the match. A second point corrects the interval between them. Use the delay setting for a constant shift.

## Lesson queue

Press Command-N to add a lesson in a separate window. Press Command-J or click **Lesson queue** in the player to see progress, elapsed time and reported usage. You can close the window and keep practising. The app runs one job at a time in submission order. A failed job does not block the next job. Completed lessons appear in **Library**. The player keeps your current lesson open until you choose another one.

Use **Stop** to stop the current job. Use **×** to remove an inactive job from the list. Saved lessons stay in **Library**. On restart, pending jobs stay paused until you choose **Resume**. Choose **Retry** for a failed job. Both actions put the job at the end of the queue. For Astra retries, save a key in Settings or submit a new job with a temporary key. The app stores unfinished jobs in `Queue.json` on this Mac. It never saves temporary keys in this file.

Full-song analysis shows elapsed time, estimated time left and estimated total duration. Estimates start after the recording loads. The first estimate uses 90 seconds for the overview, 135 seconds per passage and 20 seconds for optional web research. Timings from recent requests on this Mac replace those starting values. The estimate updates on each completed stage or retry and excludes saved passages. Local jobs use the previous time for the same type of import when available. The countdown can increase. If a request takes longer, the app shows **Updating estimate…** until the next report.

## Check and correct the tab

Select **Tab only** and press Space. Each string has a separate sampled classical guitar voice. The player uses the tuning, capo, frets, tempo, stroke order and timing adjustments. The sound of a slide, bend, mute, harmonic or legato note is an approximation. The original recording stays silent. Switch to **YouTube** or **Recording** to compare at the playhead. Set A and B to loop a hard passage and slow it down.

Click a note and choose **Edit tab** (Command-E). One attack means the notes that sound together. Select strings, change frets, adjust the start and length, set a stroke, and change fingers or technique. Choose **Pluck** to set picking fingers. You can insert a new attack after the current one, remove an attack, undo and redo. **Hear selection** plays a short excerpt with context.

For **Fix with Astra**, select the number of attacks to correct. Describe the error and click **Propose fix**. This paid request sends the selected notes, tuning, capo and description. If a recording exists, it includes up to 14 seconds of matching audio and sampled video frames, including brief context. Without media, Astra can only use your description and the tab. Compare **Before**, **After** and the recording when available. Reject the proposal or **Apply to draft**. **Save edited copy** creates a new lesson and leaves the original tab intact. Practice tips do not change automatically. Correction costs belong to the new copy, or to the current lesson if you discard the draft.

## Community

Press Command-K or choose **Library → Community**. The public network and volunteer storage both start off. Joining connects to other installations through Hyperswarm. Peers can see network addresses and infer video interests. The app reconnects on launch and wake. It uses public discovery infrastructure. There is no central Guitar Lessons account, check-in endpoint or catalogue.

* Search by song, artist, technique, author or level. Paste a YouTube link to find the same upload. The new lesson window also looks for matches when you join. Results depend on which peers are available.
* **Add to library** saves a separate local lesson at no Astra cost. Use **YouTube** to stream the linked video or **Tab only** to practise offline.
* **Publish current lesson** requires the exact YouTube link, a public alias and permission to distribute the content. Review your practice notes first. The app shares the tab, timing, tuning, capo, practice notes, sections, public metadata and signature. It omits the recording, credentials, usage history, local paths and web research. Other users can keep and share copies after you stop sharing.
* **Keep public copies** contributes 50, 250, 500 or 1,000 MB. Copies use a separate folder. Choose Off while connected to clear it. Disconnecting stops transfers and retains the stored copies for the next session. The app favors rare lessons among connected peers. **My publications** lets you stop sharing your own edition.

See the [peer protocol](Network/PROTOCOL.md) for interoperability and limits.

## Hand guide

The current chord name appears in gold above the first frets. It stays in the same place in both views. Open **Hand guide** for the finger key.

Press **Command-F** to switch the fretboard between finger numbers and fret numbers. The tablature always shows fret numbers. The highlighted region shows the suggested hand position. Its first fret is the home position of the index finger.

| Marker | Meaning |
| --- | --- |
| 1, 2, 3, 4 | Index, middle, ring, little finger |
| T | Thumb on the low string |
| 0, ×, ? | Open, muted, or no suitable grip found |
| Gold connecting line | Use the same finger across multiple strings |
| Gold circle | Current pick or strum |
| Muted violet circle | A finger that probably stays down between picks |
| Mint outline | Next note |

**Held frets** starts on. Use the checkbox above the fretboard to turn it off in either **Fingers** or **Frets** mode. The app remembers the setting. Play the first bar of **First Light** to try it. Hold the three fretted notes of A minor and watch the gold marker move as the picking pattern changes.

The guide estimates a common grip from nearby notes that fit together. It respects finger assignments, string changes, mutes and rests. For common open chords in standard tuning without a capo, it can suggest a missing finger if at least two fretted notes support the shape and all observed strings agree. These are practice suggestions. They do not add notes to the tab or change the sound.

**Hand guide** pauses playback and lists each string, fret and finger. Step through the notes to see how a grip changes. Disable thumb use here if you prefer to keep your thumb behind the neck. **Loop shift** repeats the transition at 60% speed or the nearest available YouTube speed.

The guide compares possible grips across the score. It favors keeping fingers in position across repeated notes, maintaining a slide on one finger, preparing pull-offs and supporting bends. It preserves the string and fret assignments in the tab. These suggestions cannot confirm the original player's hand movements. They can miss sustained notes, unusual stretches or individual hand preferences.

## What runs locally

- SwiftUI draws the player and tablature. AVFoundation controls local playback and preserves pitch at lower speeds.
- A local Python helper uses FFmpeg and PyGuitarPro to read media and GP3, GP4 or GP5 files. It aligns the score with the recording by comparing pitch classes over time. Distinct arrangements stay separate. The importer reads the original files to preserve playing techniques.
- Without a tab, a Swift helper runs the Basic Pitch model through Core ML. It estimates pitches and chooses playable string positions. The note detector adapts code from Guitar Composer in this workspace.
- The app stores lesson files under `~/Library/Application Support/GuitarLessons/Lessons`. A lesson stores its YouTube video ID or a reference to your local file. Use **Locate recording** to reconnect a moved file. Private recordings, models, lessons and tablature stay out of Git.
- Quick local lessons use local practice rules.

## Lesson usage

Click the token count beside the lesson title to see input tokens, output tokens, response count and estimated US dollars. The app also shows usage as each response arrives. Local creation costs zero OpenAI tokens. Older Astra lessons can show **Usage unavailable**. **Partial** means that some requests have no usage data.

Each response counts once, including retries, video tool calls and completed passages from a resumed analysis. **Ask Astra** adds passage costs to the open lesson. When you save a new full coaching lesson, that lesson receives the coaching cost. It does not inherit charges from the original.

The estimate applies [GPT-6.3 Astra pricing](https://developers.openai.com/api/docs/models/gpt-6.3-astra) from 12 December 2026 per response. It accounts for long inputs and [cache reads and writes](https://developers.openai.com/api/docs/guides/prompt-caching). The count of output tokens already includes reasoning. Prices can change. Account discounts, premiums and charges for requests without a usage report can affect your invoice.

## Optional network features

### Your Guitar Pro folders and web search

New installations start with no tab folders. Choose **Settings → Guitar Pro folders → Add folders…** or **Folders…** in New lesson. Select one or more folders. You can close Settings during the scan. Click **Rescan** after you change files. Click the minus button to forget a folder and keep its files. Removing the last folder clears the index. Saved lessons and analysis checkpoints retain their own references.

The app checks subfolders and skips hidden files and symbolic links. It recognizes GP, GPX and GP3 through GP8 extensions. It groups identical files by content and keeps different arrangements separate. The local index at `~/Library/Application Support/GuitarLessons/LocalTabs.jsonl` stores folder choices, paths, fingerprints, track information and musical summaries. It contains no copies of the scores. The app does not send the index or tab files to OpenAI or Community.

**New lesson → YouTube · Astra** and **Transcribe both hands** check local tabs first. Use **Choose a version…** to search offline by artist or song. You can select a playable six-string guitar track. The picker lists other instruments and incomplete tracks for reference. Choose **Use automatic match** to return to automatic selection. **Local file** also searches these folders for GP3, GP4 and GP5 files. You can use **Open tab…** for a single file without adding a folder.

The app matches artist and title, then ranks arrangements and guitar parts. It can choose a different performance. For a match, Astra receives a short summary of details such as tuning, capo, tempo, chord shapes, fret use and string order. The recording takes precedence. Only the local lesson shows the reference filename and track name.

**Search the web if no tab matches** starts on. A usable local match or manual selection skips web search. On a miss, including an empty library, the app can send the title and artist for a paid search. Turn the option off to use the recording alone on a miss. If a configured folder is missing or a matching file has changed, check the folders and rescan before retrying. You can disable local hints for one lesson.

Open **Lesson details** and select **Local tab**, **Web sources** or **Recording only** to check the result. Retry checks the current local source. Changing the reference can require a new paid analysis.

### Other network features

Under **Local file**, **Look up title** sends the selected link to YouTube or Spotify for the title only.

**Ask Astra** uses the OpenAI Responses API with `gpt-6.3-astra`. Open **Guitar Lessons → Settings…** with Command-comma. Paste your OpenAI API key and click **Save in Keychain**. The app reuses the same key for all passages and full lessons after you restart. Use **Replace** or **Remove** in Settings to change it. You can also enter a key in **Ask Astra** and skip saving it.

Local analysis works without a key. For a local file, select **Show Ask Astra when I open the result from the queue** to review the goal. Click **Send to Astra** to start the OpenAI request. The app passes the key to the helper through a pipe. It does not save the key in lesson files or preferences. Use only content you have permission to send. API charges and provider retention policies apply.

Set **Advice language** in **Settings** to choose the language of coaching text. Astra then writes new section names, practice tips, coaching answers and explanations of tab corrections in that language. A queued lesson keeps the language that you selected when you added it. Text that Astra wrote for a saved lesson does not change. The hand cues beside the fretboard, the tips from local analysis and the notes that the app adds are available in English and Japanese. Other languages use English for this text. The practice tips in First Light stay in English. The hand cues and the added notes follow the setting at once, also in saved lessons. The sheet for publishing a lesson shows the stored English notes, because those are what you share. To add a translation, extend `BUILT_IN` in `Tools/advice.py`, `HandCue` in `App/Fingering.swift` and `Tip.shown` in `App/AdviceLanguage.swift`. App labels stay in English.

For streamed lessons, **Ask Astra** and **Fix with Astra** use your tab and instructions. The app does not extract audio or frames from the embedded player. For lessons with a local recording, these options can include media as follows.

- **Current passage** sends the question, tuning and estimated tab for up to 14 seconds. Choose **Save note** to insert a short cue in the current lesson.
- **Full lesson** sends a goal and the whole tab. Review the timed coaching instructions before saving a separate lesson. The original tab remains the basis of the fretboard.
- Audio uses inline audio input. For video, the Mac answers individual frame and audio requests within the chosen time range. The reader allows 48 frames and six API rounds per request. It uses `store: false`. This setting does not guarantee zero retention.

## Build on a Mac

Use Xcode, FFmpeg, ffprobe, Deno, uv, Homebrew Node.js 22 or later and npm. Supply a guitar SoundFont with instrument 0 in bank 0. Set `GUITAR_SF2` to its absolute path. The optional `BASIC_PITCH_MODEL` variable points to a Basic Pitch Core ML package. Check your rights before redistributing either asset. The build creates a Python environment under Application Support. When the variables are unset, the build checks for these resources in an adjacent Guitar Composer checkout. Without a model, use rhythm chords or import a tab.

```sh
export GUITAR_SF2="/path/to/your/guitar.sf2"
./build.sh
open "build/Guitar Lessons.app"
```

This is a locally signed development build. The build includes the alphaTab reader and its license. It does not read or package a Composer database, a tab index or Guitar Pro files. The local scan and picker use the Python environment. New scores also require Node.js.

## Verification

```sh
"$HOME/Library/Application Support/GuitarLessons/runtime/bin/python" -m unittest discover -s Tests -v
bash Tests/queue_check.sh
(cd Network && npm ci --ignore-scripts && node --test test.js)
"build/Guitar Lessons.app/Contents/MacOS/GuitarLessons" --self-test
```

Run the fingering checks with an optional lesson file as the last argument.

```sh
swiftc -O App/Fingering.swift Tests/HandTests.swift -o build/handtests
build/handtests
```

Test Keychain access with an isolated temporary entry and a second process.

```sh
swiftc -O App/OpenAIKey.swift Tests/KeyTests.swift -o build/keytests
build/keytests
```

The Python tests use synthetic media and simulated OpenAI replies. Set `TEST_GP` and `TEST_MEDIA` to local files for the score integration test. Optionally set `TEST_REFERENCE` to a lesson with the same ordered notes and independently established times. The playback test uses a separate preferences suite and a muted player. It needs a saved lesson longer than eight seconds with at least two sections.

## Limits and first user test

Choose matching versions of a performance. The timing algorithm assumes a continuous score in written order. It can drift across repeats, alternate endings, long pauses or improvised changes. Audio-only estimates can include other instruments. The player accepts recordings up to 15 minutes long.

The first test is whether an intermediate guitarist learns a passage faster with this player. Use three unfamiliar passages, including one without a reliable tab. For each, compare against a similar passage learned by the guitarist's usual method. Alternate the order. Count a success when the guitarist plays the passage twice at 75% speed with correct notes and rhythm in under 20 minutes and beats the comparison time. Record attempts and mistakes. Continue if at least two of three succeed. Revise alignment or transcription if errors block practice. Stop expanding the catalogue if accurate lessons still give no improvement. Defer distribution and student performance grading until that test yields evidence.
