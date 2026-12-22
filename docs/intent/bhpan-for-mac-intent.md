# bhpan-for-mac — intent

## Problem

BUAA students use 北航云盘 (`bhpan.buaa.edu.cn`, AnyShare 7). The official macOS
client has failure modes that make sync untrustworthy:

- An expired token is treated as "logged in": the app opens no window at all
  while the sync extension fails with `userAuthenticationRequired`.
- A stale document cache crashes the sync host (`EXC_BREAKPOINT` in WCDBSwift)
  as soon as the cache holds ids the server no longer knows (404002006).
- The FileProvider mount is dataless; CLI tools and editors reading a cloud-only
  file get `EDEADLK` until an app materializes it; login is opaque and there is
  no CLI, no selective library control, no conflict visibility.

## Who it is for

BUAA students (and staff) on macOS who want their cloud folder to appear as a
native Finder location with on-demand downloads, plus a CLI for scripts.

## v2 scope (current)

- **Browser sign-in by default** via the site's OAuth2 flow (own dynamically
  registered client); RSA-encrypted student-ID + password as fallback; token
  refresh coordinated across app + extension.
- **Finder FileProvider location** (`bhpan`, display name 北航云盘): categories →
  libraries → folders → files, enumerated on demand; dataless files with native
  cloud/download badges; `fetchContents` downloads; create/modify(contents)/rename/move/delete
  write back to efast; metadata index cached locally with stable identifiers (docid leaf)
  so moves keep the item identity.
- **Finder actions** `下载到本机` (file or recursive folder) and `移除本地副本`
  via `NSFileProviderCustomAction`, names localised zh-Hans / en.
- **Onboarding** (welcome → browser login → library choice → enable in System
  Settings) and **granular settings** (account, location status/reveal/enable,
  per-library toggles grouped by category, optional mirror, language).
- **Bilingual UI** 中文 / English, system-following with manual override.
- **Shared links** (`共享链接` in Finder, read-only): save 外链 links from Settings
  (`links.json`, 0600, optional extraction code); anonymous access via the link token
  (`/link/<id>` cookie used as Bearer, password form POST when protected); browse and
  download through `entry-item` / `dir/list` / `osdownload`; namespaced identifiers so a
  link to your own folder does not collide with the library view; CLI `bhpan link`.
- **Optional local mirror** (original conflict-safe sync engine) off by default;
  CLI `sync` still available.
- CLI `bhpan login|logout|whoami|status|ls|mkdir|upload|download|mv|link|rm|sync`.
- Ad-hoc signed app + appex built without Xcode (`_NSExtensionMain` entry,
  sandbox + app-group + temporary path exception); zip distribution; CI.

## Non-goals

- Windows/Linux clients.
- Developer ID notarisation (ad-hoc only; users clear quarantine once).
- Background daemon independent of the FileProvider extension host.
- Multi-account profiles, sharing links, search.

## Later candidates

- Conflict detection on modify (compare `baseVersion` with current rev before overwriting).
- Working-set change notifications so remote edits appear without reopening.
- Thumbnails / QuickLook via `fetchThumbnails`.
- Pinning / "keep downloaded" policy controls, decorations for library types.
- `bhpan login --token` import for headless servers.

## Open questions

- Do some BUAA accounts require 验证码/OTP on password sign-in? Browser flow is the
  answer; error messages are surfaced verbatim.
- Does `/entry-doc-lib` ever paginate for very large shared libraries? Currently
  unpaginated (tested on 38 shared libs).
