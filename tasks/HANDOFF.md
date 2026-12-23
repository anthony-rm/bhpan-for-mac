# Handoff — bhpan-for-mac (state at 2026-12-23, v0.10.0)

Resume checklist for a fresh session (profile `macos-swift`, repo
`/Users/anthonyrm/Projets/bhpan-for-mac`):

1. Read `AGENTS.md`, then `tasks/evidence.md` tail and this file.
2. `git log --oneline -5` → HEAD: v0.10.0 (Liquid Glass UI/UX redesign).
3. `./scripts/verify.sh` (98 tests, 5 suites) — green. `./scripts/build_app.sh` builds
   `dist/BHPan-0.10.0.zip`.
4. Do **not** launch the app / screenshots without asking; the user was interrupted by test
   GUI instances. `BHPAN_HOME=<dir>` isolates data for CLI/tests. Headless hooks:
   `--probe-domain`, `--probe-root`, `--probe-signal [itemId]`, `--probe-list <path>`,
   `--probe-write <path> <text>`, `--probe-menu`, `--probe-ui` (builds every screen
   detached with fake data, no window ordered).
   (AGENTS.md still says 76 tests / CLI list lacks link/share/search/etc. — edits to
   AGENTS.md timed out earlier, do not retry without consent.)

## v0.10.0 notes

- New `NativeControls.swift` (Keepers/Shrinkers guarded Liquid Glass controls: `.glass`
  buttons, `.glassEffect` cards/pills/bars, pre-26 material/bordered fallback, macOS 13
  floor), `Theme.swift` (brand blue gradient backdrop, app-icon tile, page headers,
  status pills, quota bar, stat tiles, loading/empty/status lines).
- Settings is now a sidebar dashboard: Overview (account + quota bar, Finder status card,
  storage tiles + clear cache), Transfers (active + recent), Sharing (`SharingPanels.swift`:
  own-links create form, table, inline editor + shared-link subscriptions), Offline &
  Favorites, Advanced (mirror, language, version/session). `AppModel.settingsSection`
  holds the tab (no `@State` under CLT).
- Onboarding: progress capsules, app-icon hero + library preview card, browser/password
  glass card, numbered System Settings steps, Back from login, disabled Open Finder/Done
  styling. Share: glass form/result cards, copy confirmation, centered loading/result
  states, return submits. Search: clear button, result count pill, empty/error cards.
  Versions: subtitle file name, restore status line + error flag, list/empty cards.
- Windows: transparent hidden titlebar + full-size content + draggable background via
  `AppDelegate.makeWindow`; menu items get SF Symbol icons and Settings gets ⌘,.
- Fixed notification titles that rendered a literal `\(noun)` (double-escaped
  interpolations in AppModel); added `linkMessageIsError`, `searchMessageIsError`,
  `copiedOwnLinkID` for honest status feedback.
- Verified headless: `./scripts/verify.sh` 98 tests green; `./scripts/build_app.sh`
  builds 0.10.0; `BHPAN_HOME=<tmp> .build/debug/BHPanApp --probe-ui` renders all 16
  screen states without windows. Visual check in a running app not done (no consent).

## v0.9.0 notes

- Share from Finder: extension action `com.anthonyrm.bhpan.action.share` enqueues
  `ActionRequest(.share, payload: identifier)`; AppModel calls `onShareRequested`, AppDelegate
  opens `ShareView`/`ShareModel` (new `Sources/BHPanApp/ShareView.swift`). Fields: title,
  expiry segmented (permanent/7/30/custom date), code + random, preview/download toggles,
  visit limit. `createShareLink` takes `allow` and `limitedTimes`. Finder action plist and
  `ACTION_SHARE` strings are in `scripts/build_app.sh`.

## v0.8.2 notes

- Share link revoke now has an alert confirmation via `AppModel.pendingRevokeOwnLink`
  (CLT has no SwiftUI `@State` macro — all view state lives in AppModel), a progress
  spinner (`revokingOwnLinkID`), success/error messages (`ownLinkMessageIsError`), and
  treats DELETE 404 as already revoked. Section UI is a web-style table card.

## v0.8.1 notes

- Own share links are fetched from the server (`GET /api/doc-share/v1/docs-shared-with-anyone`,
  paginated 100/page; response shape `{entries:[{doc:{id,path,type},link_configs:[…]}], total_count}`)
  and synced to `owned-links.json`; `bhpan share list` lists them; Settings has Refresh.
  Creating/editing/revoking still uses `/shared-link/v1/document/anonymous`.

## v0.8.0 notes

- Offline mode: Finder action **离线可用 / Keep Offline** pins the file or folder in
  `pins.json` and downloads the subtree; pinned records return FileProvider
  `contentPolicy = .downloadEagerlyAndKeepDownloaded` (kept by macOS, no low-pressure
  eviction, remote updates eager). `移除本地副本` / **Clear Downloaded Cache** skip
  offline content; **取消离线 / Remove Offline** unpins (only shown for direct pins;
  remove a pinned folder to unpin its descendants). Offline pins are listed in the
  menu-bar menu and Settings (count/size, Show, Remove Offline + open Finder to choose).
- Finder sidebar: locations are controlled by Finder → Settings → Sidebar → **Cloud
  Storage** (`defaults write com.apple.finder showcloudservices -bool true`); the
  earlier `.sfl4` hidden-marker/visibility edits are not needed once that is on.

## v0.7.10 notes

- App icon text 315 px; sidebar symbol artworkScale 0.82 + sideBearing 12 (both in the
  generators, regenerate with make_icon.swift / ./scripts/make_symbol.sh).

## v0.7.9 notes

- Identity is now a plain "北航" wordmark, not the official emblem: app icon
  (scripts/make_icon.swift) and sidebar symbol (scripts/make_wordmark_template.swift +
  scripts/make_symbol.sh driving CoreThemeDefinition). Preview: dist/icon-preview.png
  (also dist/emblem-symbol-preview.png is the older emblem preview). Regenerate app icon
  with make_icon.swift + sips/iconutil; sidebar with ./scripts/make_symbol.sh.

## v0.7.8 notes

- Sidebar emblem symbol now has a bold outer ring (`OUTER_RING_SHRINK = 0.86` in
  scripts/make_symbol_template.py) so the border stays visible at 14 px. Regenerate with
  ./scripts/make_symbol.sh; Relaunch Finder to pick it up.

## v0.7.7 notes

- Finder sidebar icon is configured in the appex Info.plist `CFBundleIcons >
  CFBundlePrimaryIcon > CFBundleSymbolName = custom.bhpan`, backed by `Assets.car`
  compiled from the official emblem SVG via `scripts/make_symbol.sh` (drives
  CoreThemeDefinition directly — no Xcode needed). Regenerate with ./scripts/make_symbol.sh.
  If Finder keeps the old glyph, Relaunch Finder.

## v0.7.6 notes

- Icon source is `Resources/BUAALogo.png` (official emblem, blue on transparent);
  regenerate `AppIcon.icns` with `swift scripts/make_icon.swift <out.png>
  Resources/BUAALogo.png` then sips/iconutil (or reuse the existing icns). Restart Finder
  if the Locations sidebar still shows the old cloud icon.

## v0.7.5 notes

- Icon: Resources/AppIcon.icns (regenerate with scripts/make_icon.swift + sips/iconutil),
  copied into app and appex Resources, CFBundleIconFile=AppIcon in both Info.plists.
  Restart Finder (or app) if the sidebar keeps the cached generic icon.

## v0.7.4 notes

- Timestamps: DirEntry.created (create_time micros), Library.created/modified (ISO),
  FinderItemRecord.created, BHPanItem.creationDate; metadataVersion includes dates.
  Existing folder contents need one refresh/reopen to pick up created dates. Finder
  "Date Added" remains local enrollment time (system-owned).

## v0.7.3 notes

- No library picker: extension always enumerates all libraries; `AppConfig` no longer has
  `enabledLibraryIds`/`libraryFilterExplicit` (unknown legacy keys ignored). Onboarding is
  welcome → login → Finder enable. Mirror sync targets the personal library; CLI sync
  same with `--root/--dest` override.

## v0.7.2 notes

- Library visibility: `libraryFilterExplicit` defaults false = show every library;
  extension `enabledIds()` returns nil until the user toggles a library, which snapshots
  all ids and sets the flag. Onboarding/Settings show all checked by default; mirror still
  defaults to personal libraries. If Finder shows stale empty categories after updating,
  signal `cat:shared_user_doc_lib` (or use Refresh / reopen the folder).

## v0.7.1 notes

- New `.versions` ActionRequest kind handled by AppDelegate.showVersions → VersionsView /
  RevisionsModel; Finder action visible after the folder is re-enumerated (cached userInfo).
- Actions count is now 10 (plutil-validated).

## v0.7.0 notes

- System search: extension conforms `NSFileProviderSearching` (@available macOS 26);
  `NSFileProviderDomain.supportsStringSearchRequest` is true on our real domain (updated
  in place via `addDomain`; `--probe-search` reports `addIfNeeded added=false`,
  `supportsStringSearchRequest=true`). Hits are cached as metadata records so they resolve
  through item/fetch. Spotlight/Finder search UI itself was not headless-verified.
- Share link edit: `PUT /shared-link/v1/document/anonymous/{id}` (204); Settings inline
  edit + access counts refreshed by `refreshOwnLinks()`; CLI `bhpan share edit`.
  Note: server `password` is returned in listing (we keep it locally and show a lock only).

## v0.6.1 notes

- New state file: `cancel-requests.json` (0600, flock, `CancelRequestStore`). The
  extension polls it every 250 ms during transfers and aborts the URL session; cancelled
  records carry `ok=false, cancelled=true`. Daemon may briefly retry a cancelled fetch.
- Finder actions now 9: download, evict, pin, unpin, favoriteAdd, favoriteRemove,
  openWeb, copyLink, refresh. Their `userInfo` keys appear after the daemon
  re-enumerates a folder (FPFS caches item metadata; `fileproviderctl evaluate` showed
  old cached userInfo until refreshed).
- `BHPanApp --probe-list` on a dataless file verified cancel end-to-end on the 170 MB zip.
- Extension `modify` no longer blind-overwrites: `uploadResolvingConflict` (Core,
  unit-tested) uploads a timestamped conflict copy when remote rev moved.
- Version retention caveat: fresh test files often only expose the current revision.
- Remaining known gaps: no in-flight transfer cancel (FileProvider owns URLSession),
  no multi-account, Finder search integration not implemented (menu-bar + CLI only).


Resume checklist for a fresh session (profile `macos-swift`, repo
`/Users/anthonyrm/Projets/bhpan-for-mac`):

1. Read `AGENTS.md`, then `tasks/evidence.md` tail and this file.
2. `git log --oneline -5` → HEAD: shared links visible in Finder (root `共享链接` now
   propagated through the working-set enumerator; change enumeration uses a time anchor).
3. `./scripts/verify.sh` (82 tests, 4 suites) — green at handoff.
4. Do **not** launch the app / screenshots without asking; the user was interrupted by test
   GUI instances. `BHPAN_HOME=<dir>` isolates data for CLI/tests. Headless check:
   `dist/BHPan.app/Contents/MacOS/BHPanApp --probe-domain` prints `plist=… probe=…` with no UI.
   (AGENTS.md still says 76 tests / CLI list lacks `link` — two edit prompts timed out.)

## What works (verified live earlier)

- Core + CLI: login (browser OAuth default, password RSA fallback), ls/mkdir/upload/download/
  mv/rm/sync (conflict copies, baseline deletes), `link <url> [--password] [--json]` +
  single-file link download, 82 unit tests, live CLI round trips.
- Shared links (subscriptions): `links.json` (0600) managed from Settings (`共享链接`
  section: paste URL + optional 提取码, list, remove); anonymous `ShareLinkClient`
  (link_token cookie → Bearer, password form POST, 401 refresh, entry-item/dir/list/
  osdownload, live-verified open + password links); Finder shows `共享链接` at the root
  only when ≥1 subscription → subscription folder (flattens a single shared folder) →
  read-only namespaced items `link:<link-id>:<leaf>`. Finder/Settings UI not yet
  live-verified (needs consent).
- Finder FileProvider extension: domain `bhpan` (北航云盘) built into
  `dist/BHPan.app/Contents/PlugIns/BHPanFileProvider.appex`; enumerates categories →
  libraries → folders → files live; `fetchContents` materialises cloud-only files (19.8 MB
  zip tested); create/modify(overwrite)/delete write to efast; rename + move implemented
  v0.4.0 (stable identifiers from the docid leaf, `docid` stored per record, collision →
  `filenameCollision`; Finder-driven rename/move not yet verified in a running app);
  custom actions `com.anthonyrm.bhpan.action.download` (recursive folder) and `.evict`;
  metadata cache `metadata.json`; `fileproviderctl evaluate` showed action rules YES.
- App: onboarding wizard (browser login default → libraries → enable in Finder with numbered
  System Settings steps), bilingual zh/en, granular Settings (account + quota bar, Finder
  location state/buttons, Transfers, Storage stats, library checkboxes, optional mirror,
  language), menu bar with quota/transfers + working Quit.
- Dashboard data: quota `/quota/user` (200 GB, used ~9.99 GB), transfer ledger
  `activity.json` written by extension (flock, stale prune), local cache stats via
  `CacheAnalyzer` (allocated bytes via lstat of cached metadata paths — no cloud tree walk),
  disk free, session expiry, version.

## Open issue status (enablement probe)

User report: **"app shows 'Enable in System Settings' even when it's already enabled"**.
The `Domains.plist` `Enabled` flag can disagree with the live switch. v0.3.1 added a
behavioural probe (`FinderLocation.probeEnabled()`, root enumeration; `-2011` = disabled)
with plist fallback, polled every 3 s + triggered by `refreshDomainStatus()`.

v0.3.2 (this session): probe verified headless via `BHPanApp --probe-domain`
(`plist=true probe=true`, 0.4 s); `domainDisabled` from `getUserVisibleURL` now also
counts as false; the 1 s monitor no longer lets a stale plist overwrite a conclusive
probe (`BHPanShared.resolvedEnabled`, tested). **Still not verified in a running app**:
the disabled direction flipping the UI live, and onboarding/menu-bar reacting to the
System Settings switch without restart. Verify with the user's consent (or leave until
the user confirms the report is fixed).

## Pending / next steps (backlog)

- Verify in a running app when the user consents: the System Settings switch flipping the
  status live, Finder-driven rename/move, and the 共享链接 folder (add a link in Settings,
  browse and download from Finder).
- Conflict detection on `modifyItem` (compare baseVersion rev with current; avoid blind
  overwrite).
- Working-set / change notifications so remote edits appear without reopening.
- Optional quicklook/thumbnails, pin ("keep downloaded") controls.
- Notarisation/polish later; ad-hoc + xattr clear remains documented.
- Clean remaining probe orphans in ~/Library/CloudStorage (FPProbe-*, disappears on reboot).

## Useful commands

```
./scripts/verify.sh
./scripts/build_app.sh          # → dist/BHPan.app + dist/BHPan-0.5.0.zip
dist/BHPan.app/Contents/MacOS/BHPanApp --probe-domain   # headless: plist=… probe=…
dist/BHPan.app/Contents/MacOS/BHPanApp --probe-signal   # headless: signal root + workingSet
dist/BHPan.app/Contents/MacOS/BHPanApp --probe-list "<visible path>"  # headless: list dir / read file
dist/BHPan.app/Contents/MacOS/BHPanApp --probe-root     # headless: signal root + list visible root
dist/BHPan.app/Contents/MacOS/BHPanApp --probe-menu      # headless: Edit menu entries
BHPAN_HOME=/tmp/bhpan-x .build/debug/bhpan status
fileproviderctl dump | grep -A8 bhpan
plutil -p ~/Library/Application\ Support/FileProvider/com.anthonyrm.bhpan.fileprovider/Domains.plist
log show --last 30s --style compact --predicate 'process == "BHPanFileProvider"'
```

State: `~/Library/Application Support/BHPan/` (real user session present; do not print
tokens). Domain enabled; CloudStorage mount exists; user's account `73246201`.

## Profile migration (this session)

- Sticky default profile switched: `hermes profile use macos-swift`.
- Project info moved into `macos-swift`: memory entry + AGENTS.md/HANDOFF in repo +
  `macos-fileprovider-sync` skill copied (see below).
- `bhpan-for-mac` profile archived to `~/.hermes/backups/` and deleted (it had 0 sessions).