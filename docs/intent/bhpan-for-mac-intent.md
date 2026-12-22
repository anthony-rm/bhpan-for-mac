# bhpan-for-mac — intent

## Problem

BUAA students use 北航云盘 (`bhpan.buaa.edu.cn`, AnyShare 7). The official macOS
client has failure modes that make sync untrustworthy:

- An expired token is treated as "logged in": the app opens no window at all
  while the sync extension fails with `userAuthenticationRequired`.
- A stale document cache crashes the sync host (`EXC_BREAKPOINT` in WCDBSwift)
  as soon as the cache holds ids the server no longer knows (404002006).
- The FileProvider mount is dataless; CLI tools and editors reading a cloud-only
  file get `EDEADLK` ("Resource deadlock avoided") until a GUI app materializes it.
- No selective library sync, no CLI, no conflict visibility, no offline control.

## Who it is for

BUAA students (and staff) on macOS who want their cloud folders as real files on
disk and a working, predictable sync — plus a CLI for scripts and backups.

## v1 scope

- Sign in with BUAA account via the site's OAuth2 flow: own dynamically
  registered client, RSA-encrypted password sign-in, browser (SSO) sign-in
  fallback, token refresh.
- Menu-bar app: login window, settings (libraries grouped by 我的/共享/部门/自定义,
  local folder picker, sync now, pause, logout), status in the menu bar; sync loop
  every 60 s.
- Sync: mirror enabled libraries to `<localRoot>/<category>/<library>/` with the
  safety rules in `README.md`; conflict copies; Trash for local deletions; state in
  Application Support.
- CLI: `bhpan login|logout|whoami|status|ls|mkdir|upload|download|rm|sync`.
- Ad-hoc signed app bundle + zip; GitHub Actions CI (build + tests).

## Non-goals (v1)

- FileProvider/dataless mount — needs Xcode + a Developer ID and a signed appex.
- Windows/Linux clients, though the API knowledge transfers.
- Background daemon when the app is closed (the app must be running).
- Multi-account profiles, sharing-link management, search.

## Later candidates

- Keep-available-offline pinning / per-folder selection inside a library.
- Incremental change detection (folder `rev` short-circuit; per-dir `listDir` skip).
- Menu-bar Dock badge / notifications on conflicts.
- `bhpan login --token` import for headless servers.

## Open questions

- Do some BUAA accounts require 验证码/OTP on password sign-in? Browser flow is the
  answer; error messages are surfaced verbatim.
- Does `/entry-doc-lib` ever paginate for very large shared libraries? Currently
  unpaginated (tested on 38 shared libs).
