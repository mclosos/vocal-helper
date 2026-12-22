# Vocal Helper

> **Disclaimer: this is vibe code.** The app was written by AI agents, with a human steering and testing.
> Expect rough edges, read the code before you rely on it, and use it at your own risk.

A local vocal pitch trainer for macOS. Pick a note, hear it, sing it, and see in real time how many cents
off you are. No servers, no accounts, no ML: everything stays on your Mac.

![Holding F3 in the single-note mode](docs/images/screenshot_singing_f3.png)

- Three modes: a single note, a sequence of notes, and a scale or any custom set of notes.
- A tuner that measures against the note you chose, octave included, not just the nearest one.
- Adjustable accuracy thresholds, success criterion and A4 tuning.
- A report after each session, a history of past sessions and CSV export.
- Any Core Audio input: the built-in microphone, a USB microphone or an audio interface.

## Requirements

- macOS 26 or later. Earlier versions are not supported.
- To build: Xcode 26 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen)
  (`brew install xcodegen`).

## Build and run

From the repository root:

```sh
xcodegen generate
xcodebuild -scheme VocalHelper -configuration Release -destination 'platform=macOS' \
  -derivedDataPath DerivedData build
open DerivedData/Build/Products/Release/VocalHelper.app
```

Drag `VocalHelper.app` to Applications to keep it. To work on the code, open `VocalHelper.xcodeproj` in
Xcode and press Run (⌘R).

The app is signed to run locally, so no Apple developer account is needed. macOS asks for access to the
microphone the first time the app listens.

## Microphone and headphones

- Choose your microphone or audio interface under **Audio → Input device**. **System default** follows
  System Settings → Sound → Input. The choice is remembered. You can switch while the microphone is on: the
  current attempt ends, so press **Start** again.
- Choose the input your microphone is plugged into under **Input channel**. On most audio interfaces the
  first physical input is **Input 1**.
- While the microphone is on, the line under the tuner names the device, the input and the sample rate in use.
- The app never plays the microphone back, to avoid feedback. To hear yourself, turn on direct monitoring on
  your audio interface.

Headphones work best. The reference tone is never graded as singing, even through speakers.

## Single note

1. Click a piano key. It becomes the target (outlined in blue) and the reference tone plays.
2. Sing when the tone ends. The tuner shows the deviation from the target itself, octave included.
3. Hold the note in the green zone for about half a second to complete the attempt. **Stop** ends the attempt
   with whatever result it has.

| Action | Key |
|---|---|
| **Play target**: play the reference, then listen | Space |
| **Repeat**: a new attempt without the reference | R |
| **Start**: listen without the reference | |
| **Stop**: end the attempt and turn the microphone off | Esc |
| Target a semitone down / up (in a sequence: previous / next step) | ← → |
| Target an octave down / up | ↓ ↑ |

### Reading the tuner

- **Note** and **Frequency**: what you are singing now.
- **¢**: the deviation from the target in cents (100 cents = 1 semitone), `+` for sharp and `−` for flat.
  Beyond ±100 the pointer stays at the edge while the number shows the real error.
- Colors and symbols: green ✓ is accurate, yellow ~ is close, red ✗ is a miss, and gray means no signal (too
  quiet, noise, or no reliable pitch). Silence is neither a hit nor a miss.
- **Microphone level**: the strength of the signal. **CLIP** means it is overloaded: turn the gain down.
- Under the tuner is the median error of the last attempt. If you sang a different note, it shows separately
  how many semitones away that note was and how many cents you were off it.

## Sequence

Switch **Mode** to **Sequence**.

- **Build it.** Clicking a key adds the note to the end and plays it. **New sequence** starts an empty one,
  and the **Sequences** menu has a ready-made example. Drag a card to move it, or right-click it and choose
  **Remove**. A sequence cannot be edited while the app is listening.
- **Hear it.** **Play sequence** plays all the notes in a row. This is never graded.
- **Sing it.** Each step is sung on its own. With **Advance after a hit** on, a hit moves you to the next
  step. Leave a short pause between notes: the next step does not count while you are still holding the
  previous note, even if both are the same.
- **Repeat or skip.** Click a card to select its step, or use ← → to move to its neighbors. Space plays the
  reference of the step, R starts a new attempt.
- Each card shows the error and the symbol of its latest attempt, or "—" if there was no signal.

**Rename…** changes the name and keeps the results. Changing the notes clears the results on the cards.
Your sequences are saved automatically and listed in the **Sequences** menu, where you can also delete them.
Editing a ready-made sequence creates your own copy.

## Scale or set of notes

Switch **Mode** to **Scale**. There is no single target here: your voice is compared with the nearest allowed
note.

![Practicing the E major scale](docs/images/screenshot_singing_e_maj.png)

- **Notes.** Pick a set from **Presets**, choose a scale under **Tonic and type**, or toggle single notes with
  the C…B buttons.
- **Range.** Set it with the **From** and **to** steppers. The chromatic type limits only the range and does
  not judge harmony.
- **Piano.** Keys outside the set are dimmed. Clicking a key plays its note.
- **Sing.** Press **Start** and sing for as long as you like; **Stop** records the result. The line under the
  tuner says whether your note is **in set**, **out of set** or **out of range**. A note outside the range is
  measured against the nearest allowed note at its edge.

Your sets are saved automatically and listed under **Presets**, where you can also delete them. Editing a
ready-made set creates your own copy.

## Report

A session starts with the first attempt. **End session** finishes it and opens the report; **Report** shows
the report so far without finishing. Changing the mode, the sequence or the set of notes also finishes the
session. Changing the target in the single-note mode does not.

![Report of an E major session](docs/images/screenshot_singing_e_maj_report.png)

- **Latest attempts** covers only the last attempt at each step, **All attempts** covers everything: the
  median error with and without its sign, the share of time in the green zone, the share of time with a
  reliable signal, and the total time of stable hits.
- The table below lists the steps with the latest attempt and the number of attempts at each. **Retry** closes
  the report and selects that step.
- In the scale mode the table is grouped by target note over all attempts: the time spent at each note, its
  median error and its share of time in the green zone. The line above it gives the share of time outside the
  set and outside the range.
- A report always uses the current thresholds: change them and open it again to regrade.
- **Export CSV…** saves every raw measurement, one row per analysis frame, with the time, target, frequency,
  cents, confidence and level. `valid` marks frames with a signal, `counted` marks frames that were graded.
- **History…** lists finished sessions; **Open** shows the report of one. An unfinished session is saved when
  you quit.

## Settings

- **Green** and **Red**: the accuracy thresholds in cents. A change recolors the results at once.
- **A4**: the reference tuning, 440 Hz by default.
- **Success** (single note and sequence): when an attempt counts as a hit. Changes apply from the next attempt.
  - **Green share**: the share of time in the green zone, 80 % by default.
  - **Over the last**: the period it is measured over, 0.4 s by default.
  - **Voice for at least**: how much voice that period must contain, 0.3 s by default.
  - **Ignore the attack**: how much of the start of each phrase is not graded, 0.1 s by default.
  - **Time out**: ends the attempt with whatever result it has. Off by default.
- **Reference volume**: the loudness of the reference tone.
- **Record raw audio**: records the microphone during a session. Off by default.
- **Lowest key** and **Highest key**: the range of the piano.

## Where the data is kept

Settings, exercises, sessions and recordings stay in the app's sandbox:
`~/Library/Containers/local.vocalhelper/Data/Library/`.

Recordings are CAF files next to the session data, in `Application Support/VocalHelper/sessions/`. The file
name is the session identifier, and `-2`, `-3` and so on are added when the audio restarts. A session without
a single attempt is not saved, and neither is its recording. The app does not play recordings: open them in
QuickTime Player, for example. If recording fails, a warning appears and the practice goes on.

## Troubleshooting

- **No access to the microphone.** Click **Open Privacy Settings**, allow Vocal Helper, then quit and reopen
  the app.
- **No input device.** Connect a microphone or an audio interface and click **Retry**.
- **… is not connected.** The chosen input device is missing. Reconnect it and click **Retry**, or choose
  another one. The app never switches to another microphone by itself.
- **… was disconnected.** The system default device went away. Reconnect it, select it in System Settings →
  Sound → Input and click **Use current input**. The same button continues with another microphone.
- **Audio error.** Check the connection of the device and click **Retry**.
- **Input N is not available on this device.** The current device has fewer inputs, so Input 1 is used.
- **Cannot play the reference.** The tone did not play or was cut off, for example because the output device
  changed. Check System Settings → Sound → Output and try again.
- **The level does not move.** Check the input device, the input channel and the gain on your interface.

## Development

`VocalCore/` is a Swift package with the pitch detection, scoring and audio code. `VocalHelper/` is the
SwiftUI app. Run the fast tests with:

```sh
swift test --package-path VocalCore --skip VocalCoreSlowTests
```

[AGENTS.md](AGENTS.md) has the conventions and the rest of the commands.
