# Contributing to bhpan-for-mac

Thanks for wanting to help. bhpan-for-mac is free, open source, and an independent (unofficial) client for BUAA's 北航云盘.

## Ground rules

1. **Your own credentials only.** Never borrow another client's OAuth client ID/secret, never ship a hard-coded password, and never commit `session.json` or any token. The app registers its own OAuth client at login.
2. **Never overwrite a remote edit silently.** If the server revision moved since a file was cached, the local edit becomes a `name (conflict …).ext` copy; keep that guarantee.
3. **Module boundaries are real:** `BHPanCore` imports only Foundation/Security (no AppKit, SwiftUI, FileProvider, UTType); `BHPanCLI` imports no AppKit/SwiftUI; only `BHPanFileProvider` imports FileProvider; only `BHPanApp` imports AppKit/SwiftUI. `scripts/verify.sh` enforces this.
4. **Run the verifier before opening a PR:** `./scripts/verify.sh` (module boundaries + build + tests). CI runs the same script.
5. **Zero third-party runtime dependencies.** Keep it a Swift package built with the Command Line Tools (no Xcode, no Python/Node, no bundled vendor client).
6. **The extension stays sandboxed.** It may not use AppKit; actions that need `NSWorkspace`/`NSPasteboard` go through `action-queue.json` to the app.
7. **Be honest about limitations.** If the server retention policy, a macOS version, or an AnyShare quirk prevents something, say so in the UI and the README instead of guessing.

## Development setup

```bash
git clone https://github.com/anthony-rm/bhpan-for-mac.git
cd bhpan-for-mac
./scripts/verify.sh
./scripts/build_app.sh --launch
```

Requirements: a toolchain with the macOS 26 SDK (Xcode 26+ or matching Command Line Tools). No Apple Developer account. The app deploys to macOS 13+. Tests use Swift Testing (not XCTest) because the CLT ships no XCTest.

Useful headless hooks (they do not open windows):

```bash
BHPAN_HOME=/tmp/bhpan-dev dist/BHPan.app/Contents/MacOS/BHPanApp --probe-domain
BHPAN_HOME=/tmp/bhpan-dev dist/BHPan.app/Contents/MacOS/BHPanApp --probe-ui
BHPAN_HOME=/tmp/bhpan-dev .build/debug/bhpan status
```

`BHPAN_HOME=<dir>` isolates all state so experiments never touch your real session. **Do not launch the built app or take screenshots of a user's screen without asking** — the FileProvider extension and menu-bar app can interrupt whatever they are doing. Test logic through the test suite and the CLI first.

To try changes against a real account, prefer the CLI (`bhpan ls`, `bhpan download`, etc.) with `BHPAN_HOME` set, and clean up any test files you create on the server.

## Pull requests

- One logical change per PR; include a test when behavior changes.
- If Finder or UI behavior changes, describe before/after and attach a screenshot or short recording if useful. Do not include personal file names, student IDs, or tokens.
- For UI strings, update both languages (`Sources/BHPanApp/L10n.swift` and the action names in `scripts/build_app.sh`).
- For protocol changes, add or update parser tests with captured response fixtures (redact account ids and tokens).

## Ideas and bugs

Open an issue with:

- macOS version and whether you're on the released app, a built `dist/BHPan.app`, or the CLI.
- Steps to reproduce, expected, actual.
- Whether the Finder location is enabled and which library/folder the action was in.
- Screenshots or logs if visual (redact personal names/ids). Never paste tokens or session files.

## License

By contributing, you agree your contributions are licensed under the MIT License.
