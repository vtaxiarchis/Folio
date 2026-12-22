# Contributing

Thanks for taking a look at Folio! Issues and pull requests are welcome.

## Development

Requirements: macOS 14+ and the Swift 6 toolchain (Command Line Tools are enough).

```bash
swift build
swift run FolioCoreTests
./scripts/build-app.sh release
open build/Folio.app
```

If you change the app icon source, regenerate it with `./scripts/make-icon.sh`.

## Pull Requests

- Keep changes focused; describe what changed and why.
- Run `swift run FolioCoreTests` and build the app before opening a PR.
- Include screenshots for UI or icon changes.
- By contributing, you agree that your contributions are licensed under the
  [MIT License](LICENSE).
