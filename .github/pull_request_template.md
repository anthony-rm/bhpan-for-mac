## What changed

## Why

## Checklist
- [ ] `./scripts/verify.sh` passes
- [ ] Module boundaries intact (`BHPanCore` is Foundation/Security-only; only `BHPanFileProvider` imports FileProvider; only `BHPanApp` imports AppKit/SwiftUI)
- [ ] No real credentials, tokens, personal library names or state files committed
- [ ] Safety contract intact: own OAuth client, never overwrite a newer remote edit silently, sandboxed extension, zero third-party runtime dependencies
