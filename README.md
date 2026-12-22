# Vocal Helper

> **Disclaimer**: I made this app with AI agents. I hope it will be helpful for anyone who wants to learn how to sing.

A vocal pitch trainer for macOS. Pick a note, hear it, sing it, and see how many cents off you are in real
time. Everything stays on your Mac.

## Modes

**Single note**: hold one target note. **Sequence**: sing a series of notes step by step.

![Single note](docs/images/screenshot_singing_f3.png)

**Scale**: sing freely against the nearest note of a scale or your own set.

![Scale](docs/images/screenshot_singing_e_maj.png)

[More about modes, shortcuts and settings](docs/modes.md)

## Report

Each session ends with a report. You can export it to CSV.

![Report](docs/images/screenshot_singing_e_maj_report.png)

[More about reports](docs/report.md)

## Install

Requires macOS 26+, Xcode 26+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
xcodegen generate
xcodebuild -scheme VocalHelper -configuration Release -destination 'platform=macOS' \
  -derivedDataPath DerivedData build
open DerivedData/Build/Products/Release/VocalHelper.app
```

Allow microphone access when asked, and use headphones for the best results.

Something wrong? See [Troubleshooting](docs/troubleshooting.md).

## License

[MIT](LICENSE)
