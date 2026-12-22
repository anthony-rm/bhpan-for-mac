# Implementation Plan: bhpan-for-mac

## Overview

A free, open-source macOS client for BUAA's bhpan (AnyShare 7): a menu-bar app plus a
`bhpan` CLI. It logs in with a BUAA account against `bhpan.buaa.edu.cn` using the
site's own OAuth2 flow, mirrors chosen document libraries into a local folder
(`~/北航云盘`) with safe two-way sync, and never loses a file in a conflict. The
official app's FileProvider mount stays untouched; this is a second, independent
client that works where the official one doesn't: real local files for CLI tools,
selective libraries, conflict copies, a CLI, and honest sync state.

## Architecture Decisions

- **Local mirror sync, not a FileProvider mount.** No Xcode / signing identity on this
  machine, so a signed `appex` is not buildable or distributable ad-hoc; a plain folder
  of real files is also what students' editors, git and scripts need (the official
  FileProvider mount returns EDEADLK to CLI reads of cloud-only files).
- **Zero third-party dependencies.** SwiftPM package, CLT toolchain only, like
  `~/Projets/keepers`. RSA via `Security` (`SecKeyCreateWithData` +
  `SecKeyCreateEncryptedData`, `.rsaEncryptionPKCS1`), OAuth/HTTP via `URLSession`,
  JSON via Codable/JSONSerialization, local callback server via Darwin sockets.
- **Own OAuth client, registered at login.** `POST /oauth2/clients` returns a fresh
  client_id/secret (verified 201 on BUAA). No borrowed client credentials; the
  redirect URI is `http://127.0.0.1:8765/callback`.
- **Three targets**: `BHPanCore` (Foundation only: auth, API, sync planner/engine,
  state, path rules), `BHPanCLI` (`bhpan` executable), `BHPanApp` (AppKit status item +
  SwiftUI windows). Tests use Swift Testing, pure fake filesystem + fake remote API.
- **Sync safety invariants**: never delete remote unless the item is in the baseline
  state with a matching rev and vanished locally; never delete local unless it is in
  the baseline with matching size/mtime and vanished remotely; local deletions go to
  Trash; any both-changed or type-mismatch case keeps both sides (local renamed to
  `name (conflict YYYY-MM-DD HHmm).ext`, uploaded as a new remote file, remote
  downloaded to the original name).
- **macOS 13 minimum**, ad-hoc signed `.app` built by `scripts/build_app.sh` (the
  script is the distribution format; README explains the Gatekeeper step).

## Feasibility Evidence

| Claim | Probe | Status |
|---|---|---|
| OAuth client can be registered dynamically on BUAA | `POST https://bhpan.buaa.edu.cn/oauth2/clients` → `201 {client_id, client_secret}`; `/oauth2/auth?...` → 200 signin page with `challenge` + `csrftoken` | Verified |
| Login page publishes two RSA keys; 2048-bit one (`MIIBIjANBgkqh…`) is in the signin chunk | fetched `pages/signin-*.js`, regex found 1024-bit `MIGf…` and 2048-bit `MIIBIjANBgkq…`; cached in `tasks/buaa-pubkey.pem` | Verified |
| efast API accepts Bearer token from the app session | `GET /api/efast/v1/entry-doc-lib?type=user_doc_lib` → 200 with the user's library | Verified |
| Library types: `user_doc_lib`, `shared_user_doc_lib`, `department_doc_lib`, `custom_doc_lib` | all four return 200 arrays (1 / 38 / 2 / 10 items) | Verified |
| `/dir/list` shape | returns `{dirs, files}`, `modified` in microseconds, `rev` 32-hex, `size` −1 for dirs | Verified |
| Upload protocol: osbeginupload → PUT → osendupload | PUT 200, `osendupload` returns `{editor, modified, name}` | Verified |
| Download: `file/osdownload {docid, authtype: QUERY_STRING}` → `authrequest[1]` URL | downloaded 22 bytes, byte-identical | Verified |
| Delete: `file/delete` (200 empty), `dir/delete` (200 `{isdirexist:false}`, recursive) | probe dir with child removed | Verified |
| CLT can build NSStatusItem/NSHostingView/SecKey RSA/URLSession async at macOS 13 target | `swiftc -typecheck -target arm64-apple-macos13.0` on probe file → exit 0 | Verified |
| `Swift Testing` works via SwiftPM (not bare swiftc) | Keepers uses it on this machine; `swift test` retry for CLT macro flake | Verified (reference project) |
| Password sign-in with own credentials | not run (no credentials in this session; user will test) | Unverified |

## Task List

### Phase 1: Core (pure Foundation)
- [x] Task 1: Package scaffold, Models, PathRules, state/config stores
- [x] Task 2: ASN.1 + PEM → SecKey RSA encryption; login field / JS key extraction (tests incl. local RSA roundtrip)
- [x] Task 3: OAuth client (register, password login, code exchange, refresh, browser URL) + unit tests for parsers
- [x] Task 4: efast API client (libraries, list, mkdir, delete, upload, download) + decoding tests from captured fixtures

### Phase 2: Sync engine
- [x] Task 5: SyncPlanner pure function + full case matrix tests
- [x] Task 6: SyncEngine executor with fake API/FS tests (roundtrip, conflicts, deletions, adopt)

### Phase 3: CLI
- [x] Task 7: `bhpan` CLI: login (password/browser), whoami, status, ls, mkdir, download, upload, sync (scoped or all), rm
- [x] Task 8: Live API verification with injected session: ls / download / upload / sync roundtrip, deletions, cleanup

### Phase 4: App
- [x] Task 9: AppModel (login, library fetch, timer-driven sync loop, progress)
- [x] Task 10: AppKit status item + NSMenu, SwiftUI login window, settings window (libraries, folder picker, sync now, logout)
- [x] Task 11: `scripts/build_app.sh` (universal release, Info.plist, ad-hoc sign, zip, embed CLI), `scripts/verify.sh`
- [x] Task 12: Launch smoke test: logged-out shows login window; logged-in runs with session (no login window, no crash)

## v2 — Finder FileProvider location, browser login default, actions, onboarding

- [x] Task 20: Browser login as the default onboarding action; password form collapsed behind "使用学号密码"
- [x] Task 21: FileProvider extension target `BHPanFileProvider` (replicated extension, `_NSExtensionMain` entry) + `MetadataIndex` cache in BHPanCore
- [x] Task 22: Enumerate categories/libraries/folders/files on demand; `fetchContents` download; create/modify(contents)/delete
- [x] Task 23: Custom Finder actions `下载到本机` (recursive folder) and `移除本地副本` with activation rules + zh-Hans/en names
- [x] Task 24: App: domain add/remove/status, onboarding wizard (welcome → login → libraries → enable), bilingual L10n, granular settings
- [x] Task 25: Build script assembles `BHPan.app/Contents/PlugIns/BHPanFileProvider.appex` with sandbox + app-group + path-exception entitlements
- [x] Task 26: Live verification: app adds domain, root/library enumeration, 19.8 MB materialization, action rules evaluated, overwrite upload API; test artifacts cleaned
- [x] Task 27: Docs updated (README, intent, evidence) + 66 unit tests green

## v3 — onboarding help, live status, info dashboard

- [x] Task 30: exact numbered System Settings instructions in onboarding + settings hint; auto-detect toggle via 1 s polling (no restart)
- [x] Task 31: fix Quit menu item (target/action so NSMenu enables it)
- [x] Task 32: quota via `/quota/user`, transfer ledger from extension (`activity.json`), local cache stats, disk free, session expiry, version
- [x] Task 33: Settings + menu bar show quota and active transfers; 72 tests green; live screenshots verified

## v4 — rename / move

- [x] Task 34: probe efast rename/move: `/file/rename {docid,name,ondup:1}` for files+dirs, `/file/move` for files, `/dir/move` for dirs; `ondup:1` → 403002039 collision; docids are path-based so move changes prefix, leaf survives; descendant docids change prefix
- [x] Task 35: `BHPanClient.rename/move` + RemoteAPI + FakeRemoteAPI
- [x] Task 36: stable FileProvider identifiers (docid leaf `gns:<leaf>`), `FinderItemRecord.docid`, leaf-based cache reuse, legacy cache compatibility, descendant docid rewrite on folder move
- [x] Task 37: backend `modify` handles rename/move/contents in one call; collision → `filenameCollision`; `modifyItem` returns no pending fields
- [x] Task 38: CLI `bhpan mv` (rename/move via path resolution); live CLI round trip verified; 76 tests green

## v5 — shared links (subscriptions)

- [x] Task 39: probe share-link API on BUAA: public info endpoint, `/link/<id>` token cookie as Bearer, anonymous `entry-item`/`dir/list`/`osdownload`, nested folders, password form POST `/link`, collision-free docids
- [x] Task 40: `ShareLink` model + `ShareLinkStore` (`links.json` 0600) + `ShareLinkClient` (token cache, password form, 401 refresh, parsers) + 6 unit tests
- [x] Task 41: CLI `bhpan link <url> [--password] [--json]` and single-file download; live-verified open link, password link (missing/wrong/right), byte-identical download
- [x] Task 42: FileProvider: `共享链接` root folder (only when ≥1 link), subscription folders, namespaced read-only records, listing/download routing, write guards, root change enumeration
- [x] Task 43: Settings "共享链接" section (add URL + extraction code, list, remove) with validation; 82 tests green

### Phase 5: Ship
- [x] Task 13: README, AGENTS.md, intent doc, CI workflow, LICENSE, initial commits

### Checkpoint: Final
- [x] `./scripts/verify.sh` passes (boundaries + build + tests)
- [x] dist/BHPan.app built and smoke-launched
- [x] live CLI verification recorded in tasks/evidence.md

## Risks and Mitigations

| Risk | Impact | Mitigation |
|---|---|---|
| BUAA login requires SMS/OTP for a new device | Password login fails for some accounts | Surface the server message; browser login flow (OAuth redirect to localhost) as fallback |
| RSA public key discovery (fetching Next.js chunks) fragile | Login breaks | Key discovery tries all script chunks, picks largest PEM, caches in session; password login error clearly reported |
| Refresh token rotation | Two clients sharing a refresh token invalidate each other | App is the sole holder of its own registered client's token; never copy tokens between clients |
| Full-library sync downloads GBs | Surprise disk use | Only personal library enabled by default; libraries opt-in; CLI `sync --root` scoped |
| Two-way sync data loss | Severe | Baseline-gated deletes; conflicts keep both; local deletes go to Trash; tests cover the matrix |
| Swift 6.4 CLT macro flake | CI noise | verify/build scripts retry only on the known signature |

## Open Questions

- Should the app also offer on-demand (dataless) mount later? Deferred: needs Xcode + signing.
- Do BUAA accounts get asked for 验证码 on password sign-in? User will confirm on first real login.
