# Changelog

Notable changes to bhpan-for-mac, newest first. Versions are SemVer; every release also has notes on GitHub Releases.

## [0.12.0] - 2027-01-01

### Added

- **Upload resume:** multipart uploads checkpoint `uploadid`/`docid`/`rev` and per-part ETags; retries and restarts after a crash resume missing parts, restart once if the server session is gone, and abort cleanly on real cancel.
- **Upload queue:** choose the destination library, drag and drop files/folders onto Settings, reorder waiting items, pause/resume, cancel/retry/remove, **Pause All** (interrupts the active upload while keeping its checkpoint) and **Clear Queue**.
- **Live popover:** SwiftUI status panel with quota, active transfers, queue, last transfer actions, favorites, pins and quick actions; adaptive height; status icon progress ring and completion flash.
- **Guided onboarding:** four resumable steps (Welcome, Sign in, Finder, Ready), cancellable browser login, remembered student ID, Finder check button, greyed-switch hint, Later + Overview banner, 1 MB upload test, and relaunch from Settings.
- **Conflict-copy actions:** Open Both, Replace Original and Delete Copy with confirmation alerts.
- **French:** System / 中文 / English / Français with a full French fallback dictionary and explicit translations for interpolated core messages.
- **Diagnostics and hotkey:** connection, 1 MB upload and Finder-extension tests; global hotkey presets (⌥⌘B, ⌥⌘Space, ⌃⌘B, off).
- **Transfer feedback:** error details in history, history filter and clear, debounced batch notifications, optional completion sound, Sync Now, search download button.

### Changed

- Adopted the shared Lightfast design system (radius/spacing/motion tokens, system-accent chrome, tint-aware glass surfaces, hover highlights) and added reduce-motion-gated animations across settings, onboarding, popover and auxiliary windows.
- Multipart uploads sign part URLs in bounded batches (16) and upload 3 parts concurrently with retries and re-signing on 401/403.

### Fixed

- Large uploads no longer fail after the pre-signed part URLs expire; previously all part URLs were requested up front and later parts received 403.
- Status popover no longer leaves empty space below its content.
- `ActivityStore` no longer prunes an active transfer while it is still making progress.

## [0.11.1] - 2026-12-26

### Fixed

- **Liquid Glass controls:** removed the `swift(>=6.2)` guard that kept the glass button/card/pill styles out of the build on macOS 26; buttons now use capsule shapes and prominent actions use `.glass(.regular.tint(…))` on 26.1+ (where `.glassProminent` drops the capsule border). Shared with Keepers/Shrinkers.

## [0.11.0] - 2026-12-24

### Performance

- **Metadata cache:** `MetadataIndex` now keeps parent→children and docid-leaf indexes (O(1) lookups, O(n²) folder stabilization gone) and `save()` skips the whole-file JSON rewrite when nothing changed. The app reuses one shared index and reloads it when the extension replaces the file, instead of re-decoding `metadata.json` several times per tick.
- Finder library categories are fetched in parallel and cached briefly (30 s libraries, 2 s pins) to cut daemon polling traffic.

### Reliability

- **Resumable downloads:** downloads stream into a partial file, resume with HTTP `Range` after a transient failure, and retry up to three attempts with backoff (resource timeout raised to 1 h for large files). Transfer progress is reported twice a second.
- **Session expiry:** a notification fires 48 h before / at expiry once per token; the menu-bar icon and menu show the expired state with **重新登录… / Sign In Again…**.
- **Finder sidebar:** Settings and onboarding detect when Finder's **Cloud Storage** sidebar section is off (`com.apple.finder showcloudservices`) and offer **在访达侧边栏中显示 / Show in Finder Sidebar**.
- **Diagnostics:** Settings → Advanced → **导出诊断报告 / Export Diagnostics** writes a state summary plus the last 80 lines of `fp-debug.log` (no tokens) into `~/Library/Application Support/BHPan/diagnostics/` and reveals it.

### Changed

- Conflict copies from Finder uploads now use the same seconds-precision name as local mirror sync: `name (conflict 2026-12-24 14.05.11).ext` (one shared helper).
- Core error text (session refresh, download/upload, share links, OAuth login, path lookup, mirror) is localized zh/en through the shared `L10n` moved into `BHPanCore`; the extension applies the configured language on start.
- FileProvider change diffs use a deterministic `FinderChanges.diff` helper; FileProvider search paginates through all requested results.
- Search window: clicking a hit reveals it in Finder when cached (web client fallback), a globe button always opens the web client, and **加载更多 / Load more** fetches server results past the first 50.
- Menu bar: **上传文件或文件夹… / Upload Files or Folder…** accepts multiple files and folders (unique-named into the personal library).

### Added

- Transfer progress bars and percentages in Settings → Transfers for active downloads.
- **冲突副本 / Conflict copies** card under Transfers listing detected conflict copies with Show (Finder reveal, web fallback).
- `TransferRecord.bytesDone` and `ActivityStore.progress(_:done:total:)` for cross-process progress reporting.

## [0.10.0] - 2026-12-23

### Changed

- **Liquid Glass UI/UX redesign:** Settings is a sidebar workspace (Overview, Transfers, Sharing, Offline & Favorites, Advanced) with glass cards, a quota bar, live status lines, inline share editing and empty states; onboarding, share, search and version windows share the same visual language. macOS 26 gets Liquid Glass; macOS 13-25 gets a material/bordered fallback.
- Every window uses transparent chrome with content under the titlebar and opens Settings with ⌘, from the menu bar.

### Fixed

- Notification titles no longer render a literal interpolation placeholder.
- Honest status feedback for share-link, search and copy actions.

## [0.9.3] - 2026-12-23

### Added

- Show and edit share-link permissions (preview / download / upload, or view-only) in Settings.

## [0.9.2] - 2026-12-23

### Changed

- Share dialog uses native app labels.

## [0.9.1] - 2026-12-23

### Added

- Upload permission for folder shares in the Finder share dialog.

## [0.9.0] - 2026-12-23

### Added

- **Share directly from Finder:** right-click a file or folder and choose **分享… / Share…** for a web-style dialog with title, expiry (permanent / 7 days / 30 days / custom), extraction code generator, preview/download/upload permissions and visit limit; copy or open the link from the dialog.

## [0.8.2] - 2026-12-23

### Fixed

- Revoking share links asks for confirmation, shows progress and treats an already-deleted link as revoked.
- Web-style share-link table in Settings.

## [0.8.1] - 2026-12-23

### Fixed

- List **all** active server-side share links (including ones created in the web client), paginated and synced into `owned-links.json`; `bhpan share list` added.

## [0.8.0] - 2026-12-23

### Added

- **Offline mode:** right-click a file or folder in Finder and choose **离线可用 / Keep Offline** to pin the whole subtree. Pinned content uses FileProvider's keep-downloaded policy, survives low disk pressure, downloads remote updates eagerly, and is skipped by cache cleanup and evict. **取消离线 / Remove Offline** releases it.
- Offline items are listed in the menu-bar menu and Settings (count, size, Show, Remove Offline), with a Finder picker for choosing more.

## [0.7.10] - 2026-12-23

### Changed

- Sidebar symbol margins and wordmark sizing polish.

## [0.7.9] - 2026-12-23

### Changed

- App icon and Finder sidebar symbol use a plain **北航** wordmark instead of the official emblem.

## [0.7.8] - 2026-12-23

### Fixed

- Sidebar symbol keeps a visible outer ring at small sizes.

## [0.7.7] - 2026-12-23

### Added

- Finder sidebar symbol configured through `CFBundleSymbolName` (custom asset compiled without Xcode).

## [0.7.6] - 2026-12-23

### Changed

- App icon and Finder symbol updated.

## [0.7.5] - 2026-12-23

### Added

- Custom app icon and Finder location icon.

## [0.7.4] - 2026-12-23

### Fixed

- Expose server creation and modification timestamps in Finder metadata.

## [0.7.3] - 2026-12-23

### Changed

- Removed the library picker from Settings and onboarding; every accessible library is shown by default.

## [0.7.2] - 2026-12-23

### Fixed

- 共享文档库 is no longer empty: all libraries are enumerated by default.

## [0.7.1] - 2026-12-23

### Added

- **版本历史 / Version History** Finder action opens the app's revisions window with one-click restore.

## [0.7.0] - 2026-12-23

### Added

- **macOS 26 system search:** Finder/Spotlight search through the server index, cached as FileProvider items so hits open and download.
- Share-link editing (title, expiry, code, permissions) from the app and CLI.

## [0.6.1] - 2026-12-23

### Added

- Cancel in-flight transfers from Settings (extension polls `cancel-requests.json` and aborts the URL session); cancelled entries show as 已取消.
- Failed downloads can be retried; long and failed transfers post a macOS notification once allowed.
- Save-from-Finder never overwrites a newer remote revision: the local edit becomes a timestamped conflict copy.

### Fixed

- Refresh visibility after writes; menu-bar Refresh Finder signals all libraries, categories and shared links.

## [0.6.0] - 2026-12-23

### Added

- Own share links listed, edited and revoked from Settings / CLI.
- Import of 外链 links into 共享链接, with extraction codes and **Save to My Drive**.
- Search window and `bhpan search` / `bhpan url`.
- Conflict copies when a file changed on the server since it was cached.
- Version history and restore (`bhpan revisions`, `bhpan restore`).
- Offline pins groundwork, transfer activity ledger, favourites / quick locations.
- Open in Web and Copy Link Finder actions.
- Chunked multipart uploads for large files, retried per part.

## [0.5.0] - 2026-12-23

### Added

- **Shared links (共享链接)** in Finder: save read-only 外链 links from Settings (with optional extraction code), browse and download them without the owner's login; `bhpan link <url>`.
- Shared-link subscriptions are namespaced so a link to your own folder never collides with the library view.

## [0.4.0] - 2026-12-23

### Added

- Rename and move files and folders from Finder, with stable item identifiers (docid leaf) so items keep their identity across moves; a name collision is handed back to Finder to resolve.
- `bhpan mv` in the CLI.

### Fixed

- FileProvider change enumeration uses `currentSyncAnchor` with diffed changes.

## [0.3.2] - 2026-12-23

### Fixed

- The enablement probe is authoritative: a stale `Domains.plist` no longer overrides a conclusive probe; `domainDisabled` from `getUserVisibleURL` counts as not enabled.
- Added `--probe-domain` headless hook.

## [0.3.1] - 2026-12-23

### Fixed

- Detect whether the Finder location is enabled behaviourally (probe the domain root) with a `Domains.plist` fallback, polled while the app runs; the System Settings switch now takes effect without a restart.

## [0.3.0] - 2026-12-22

### Added

- **Finder FileProvider location 北航云盘:** categories → libraries → folders → files, cloud-only placeholders, on-demand downloads, writes, delete.
- Browser sign-in as the default onboarding flow; RSA-encrypted student-ID + password as fallback.
- Numbered System Settings instructions for enabling the extension; the app notices the switch within a second.
- Live dashboard: quota, active/last transfers, downloaded bytes, metadata cache size, disk free, session expiry.
- Fixed the Quit menu item.

## [0.2.0] - 2026-12-22

### Added

- Menu-bar app with AppKit status item and SwiftUI onboarding/settings windows.
- `scripts/build_app.sh` produces a universal ad-hoc-signed `BHPan.app`, embeds the CLI, zips it; CI workflow added.

## [0.1.0] - 2026-12-22

### Added

- Core: BUAA OAuth2 login (own dynamically registered client, browser flow, password fallback, RSA encryption via Security), efast API client, session store with coordinated refresh across processes.
- Sync planner/engine with conflict copies and baseline-safe deletions.
- `bhpan` CLI: login, whoami, status, ls, mkdir, upload, download, mv, rm, sync.
- Swift Testing suite with a fake remote API; module-boundary gate in `scripts/verify.sh`.
