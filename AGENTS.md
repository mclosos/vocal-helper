# Vocal Helper

Local vocal pitch trainer: the user picks target notes, hears them, sings, and sees the deviation in cents in real time.
macOS first (Swift, SwiftUI, macOS 26+). iOS may come later. No servers, accounts or ML.

`README.md` and `docs/` describe the behavior; the tests hold the scoring rules and accuracy limits.

## Principles

- Write the simplest thing that works. No speculative abstractions, no protocols with a single implementation, no layers "for later".
- Reuse before you write. Check Apple frameworks first (AVFAudio, Accelerate/vDSP, Swift Charts, SwiftData), then maintained SPM packages (e.g. AudioKit / SoundpipeAudioKit `PitchTap`), and only then write your own code.
- New dependency: it must support SPM, macOS and iOS, and be actively maintained. Propose it in one line with the reason before adding it.
- Maintainability over cleverness: obvious names, small files, no optimization outside the audio hot path.
- Stay inside the scope described in `README.md` and `docs/`. Don't build new features unless asked.

## Structure

- `VocalCore/`: local Swift package with no UI frameworks, so a future iOS app can share it. It holds pitch math (MIDI/Hz/cents, scales), the pitch detector wrapper, the exercise engine and scoring. AVFAudio and Accelerate are allowed here.
- `VocalHelper/`: the macOS app, with SwiftUI views, wiring and persistence.
- Data flows one way: audio tap → preallocated buffer → analysis worker → timestamped pitch frames → exercise engine → `@Observable` UI state.

## Hard rules (audio and scoring)

- IMPORTANT: inside the audio callback, never allocate, lock, log, or touch the UI. Copy the samples out and analyze them somewhere else.
- Never hardcode the sample rate. Read it from the actual format. When the format or device changes, restart the engine.
- Never route the microphone to the output (feedback risk).
- Use one explicitly chosen input channel. Never average all channels (some interfaces have loopback channels).
- In M1/M2, measure cents against the exact target, octave included: B3 sung for A3 is +200, not 0.
- Silence, noise or low confidence means "no signal". Never score it as a hit or a miss.

## Commands

Update this section if the scaffold changes.

- Smoke tests (≤30 s), after every change: `swift test --package-path VocalCore --skip VocalCoreSlowTests`
- Full suite (≤5 min), before merging to `main`: `swift test --package-path VocalCore && xcodegen generate && xcodebuild -scheme VocalHelper -destination 'platform=macOS' build`
- After adding or removing app files: `xcodegen generate`.
- Agents can't hear the mic or see the UI. Check audio logic with synthetic signals in tests. Ask the user to check the real mic, latency and UI.

## Testing

- Test pure logic only: pitch math, scale mapping, thresholds, exercise state transitions, and detector accuracy on synthetic tones.
- Don't test SwiftUI views, Apple APIs or trivial code. No mocking frameworks.
- Use Swift Testing (`import Testing`). Prefer table-driven `@Test(arguments:)` over many near-identical tests.
- Fast tests go in `VocalCoreTests`. Slow tests (detector accuracy sweeps, long runs) go in `VocalCoreSlowTests`. If the smoke run takes longer than 30 s, move the slow tests out.

## Code style

- Swift 6. Use `@Observable` for state, async/await instead of Combine, and value types by default.
- No force unwraps outside tests. Problems the user can fix (mic permission denied, device unplugged) become an explicit UI state, not a crash or a silent failure.
- Comments explain *why*, not *what*.

## Workflow

- Always work in an isolated git worktree on its own branch. Never edit `main` directly.
- After merging to `main`, clean up: remove the worktree (`git worktree remove`), delete the branch, and delete temporary files and build artifacts outside `.gitignore`.
- Keep changes small and focused, one concern per commit. Write short commit messages in English.
- Before calling work done, the smoke tests must pass, plus the full suite before a merge. Don't claim it works with a real mic until the user confirms it.
- Reply in the language the user writes in. Code, comments, docs and commits are in English.

## When to ask the user

- A request contradicts this file, the docs or existing behavior: say what conflicts and ask permission before overriding. Don't silently follow either side.
- Requirements are vague or ambiguous: ask clarifying questions before writing code.

## Documentation

- Don't keep dev-history docs: no specs, plans, progress notes, ADRs, changelogs or task write-ups in the repo. Delete working notes before merging.
- Code and its tests are the documentation for developers. User-facing docs are `README.md` (short overview, screenshots, links) and `docs/` (details). Update them when visible behavior changes.
- Keep docs short, precise and clear. Less text is better.
- If you find a non-obvious convention, propose adding one line here. Keep this file short.
