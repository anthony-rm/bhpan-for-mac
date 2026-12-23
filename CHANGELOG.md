# Changelog

Notable changes to bhpan-for-mac, newest first. Versions are SemVer; every release also has notes on GitHub Releases.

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
