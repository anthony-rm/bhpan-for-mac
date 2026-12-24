# bhpan-for-mac

**北航云盘 as a native Finder location — on demand, with cloud-only placeholders, working sync, and a CLI.**

非官方、免费开源的 macOS 原生北航云盘客户端：菜单栏应用 + 访达位置 **北航云盘**（FileProvider）+ `bhpan` 命令行。浏览器统一身份认证登录，文件按需下载、可离线固定；在访达中即可上传、重命名、移动、删除、分享与查看版本历史。零第三方依赖，macOS 13+。

An unofficial, free, open-source macOS client for Beihang University's 北航云盘 (`bhpan.buaa.edu.cn`, AnyShare 7): a menu-bar app, a Finder FileProvider location (**北航云盘**), and a `bhpan` CLI. Sign in with BUAA SSO in your browser and your cloud appears under **Locations** in Finder. Files stay in the cloud until you open them or click **Download Now**; edits upload back; new files and folders are created on the server; deletions sync. No AnyShare client dependency, no borrowed credentials, no third-party packages.

> **This project is not official.** It is not affiliated with, endorsed by, or supported by Beihang University (BUAA) or AISHU Technology (爱数). 北航云盘 is BUAA's service and AnyShare is AISHU's product; this is an independent client that talks to the same service with your own account. Use it at your own risk.

[![CI](../../actions/workflows/ci.yml/badge.svg)](../../actions/workflows/ci.yml)
![macOS 13+](https://img.shields.io/badge/macOS-13%2B-blue)
![Swift 5.9](https://img.shields.io/badge/Swift-5.9-orange)
![License: MIT](https://img.shields.io/badge/License-MIT-green)
![Tests: 106](https://img.shields.io/badge/tests-106%20passing-brightgreen)

Status: app version 0.11.0 (beta). Interface languages: 简体中文, English.

## Why bhpan-for-mac?

Every other client for 北航云盘 is a terminal tool (Python or Node), a wrapper around the official client's sync folder, or a small part of a multi-purpose campus app. None of them puts the drive where macOS users actually work: a real Finder location with cloud-only placeholders, right-click actions, shares and version history — plus a CLI that shares the same login.

The official desktop client syncs, but its FileProvider mount is dataless and opaque (CLI tools reading cloud-only files get `EDEADLK` until an app materializes them), it has no CLI and no conflict visibility, and the author hit login and stale-cache failure modes that made sync untrustworthy. bhpan-for-mac was built to be a dependable second client: native Finder integration for daily use, and a scriptable `bhpan` command for everything else.

## What's better here than in the other projects

| | bhpan-for-mac | Official AnyShare / 北航云盘 client | Terminal clients (`dist_bhpan`, PanCLI / Pansh, `bhpan-cli`, Node SDKs, etc.) | Official-client wrappers (e.g. MCP sync-folder tools) |
|---|---|---|---|---|
| Native Finder location (FileProvider) | Yes — `北航云盘` under Locations, cloud-only placeholders with download badges | Yes, but opaque mount and known failure modes | No | No |
| On-demand download, evict, and **Keep Offline** pins in Finder | Yes | Limited | No | No |
| Finder right-click actions (download, share, version history, favourites, copy link, refresh) | Yes | No | No | No |
| Finder writes: create, edit, rename, move, delete, conflict copies | Yes | Yes | Terminal only | Limited |
| Share links: create, edit permissions, revoke, subscribe and save to drive | Yes, from Finder or Settings | Web client | Some CLIs list/share | No |
| Version history with one-click restore | Yes (Finder action + CLI) | Web only | No | No |
| Search from Finder/Spotlight (macOS 26+) and from the menu bar / CLI | Yes | Web only | Some CLIs | No |
| Menu-bar dashboard: quota, live transfers, offline items, cache size, session expiry | Yes | Minimal | No | No |
| CLI sharing the app's login | Yes (`bhpan`) | No | Yes, but CLI only | No |
| Browser SSO login by default, own OAuth client | Yes | Yes | Mixed; many use password or borrowed flows | Reuses official client login |
| Zero third-party runtime dependencies | Yes — Swift package, no Python/Node/npm, no background service | Bundled vendor client | No (needs Python or Node) | Needs the official client |
| Uses your own credentials only | Yes | Yes | Yes | Yes |

What this means in practice: students who want their drive in Finder with the same controls as iCloud Drive or OneDrive use the app; scripts, servers and CI use the `bhpan` CLI without installing a GUI or the official client. The app and the CLI are one product sharing one login, not two separate projects.

## What it does

- **Browser sign-in by default** through the site's OAuth2 flow (北航统一身份认证); student-ID + password (RSA-encrypted) is available as a fallback. The app registers its own OAuth client.
- **Finder location** `北航云盘` (FileProvider domain `bhpan`): `我的文档库 / 共享文档库 / 部门文档库 / 自定义文档库 → library → folders → files`. Every library your account can access is shown (including all 共享文档库 libraries).
- **Dataless files**: everything starts cloud-only (Finder shows the cloud/download badge); opening a file downloads it, `Remove Download` frees the local copy. Size and dates come from the server.
- **Offline mode**: right-click a file or folder in Finder and choose **离线可用 / Keep Offline** — the whole subtree is downloaded and pinned in `pins.json`. Pinned items (and descendants of pinned folders) use FileProvider's `.downloadEagerlyAndKeepDownloaded` content policy, so macOS keeps them on this Mac even under low disk pressure and downloads remote updates eagerly; **清理已下载缓存 / Clear Downloaded Cache** and **移除本地副本** skip offline content. Choose **取消离线 / Remove Offline** to allow eviction again. Offline items appear in the menu-bar menu (click to reveal in Finder) and Settings shows the offline file count / size with Show / Remove Offline; **在 Finder 中选择离线内容…** jumps to the location to pick more.
- **Finder actions** (right-click / toolbar): **下载到本机 / Download Now** (temporary cache; file or the whole folder subtree), **移除本地副本 / Remove Download**, **离线可用 / Keep Offline** (pin + recursive download + keep downloaded), **取消离线 / Remove Offline**, **分享… / Share…** (opens a small share dialog for the selected file/folder with title, permanent/7-day/30-day/custom expiry, extraction code + random generator, preview/download/upload permissions, visit limit; shows the link with Copy / Open in Web), **添加到收藏 / Add to Favorites**, **从收藏移除 / Remove from Favorites**, **在网页中打开 / Open in Web**, **复制链接 / Copy Link**, **刷新 / Refresh** (re-enumerates the selected folder and its parent so new remote files appear without reopening), **版本历史 / Version History** (files; opens the app's revisions window with restore).
- **Uploads, edits, rename and move** from Finder: create files/folders, save changes in place (overwrite upload keeping the same docid), rename and move files/folders (item identifiers stay stable; a name collision is handed back to Finder to resolve), delete files/folders. Remote changes show up when a folder is refreshed/re-opened. If a file changed on the server since it was cached, saving from Finder never overwrites the remote edit: the local edit is uploaded as `name (conflict YYYY-MM-DD HH.mm.ss).ext` next to it. Large uploads (> 8 MB) use the server's chunked multipart API (4 MB parts, retried per part); folder uploads from Finder or `bhpan upload <folder>` recreate the tree.
- **Search**: system search (Spotlight/Finder search across accounts) through `NSFileProviderSearching` on macOS 26+ (the domain sets `supportsStringSearchRequest`; results come from the ecosearch index, paginate through all requested results, and are cached as provider items so they can be opened/downloaded), a menu-bar **搜索… / Search…** window (click a cached result to reveal it in Finder or open it in the web client, globe button for the web client, **Load more** past the first 50 results), and `bhpan search <keyword>` / `bhpan url <path>` from the terminal.
- **Transfer centre**: menu-bar icon switches to download/upload arrows with a transfer count tooltip, the menu lists active and failed transfers; active downloads show a live progress bar/percentage and can be cancelled from Settings (the extension polls `cancel-requests.json` and aborts the URL session; cancelled entries show as 已取消), failed downloads offer **重试 / Retry**, and long (≥ 4 MB or ≥ 3 s) or failed (non-cancelled) transfers post a macOS notification once allowed. Downloads stream into a partial file, resume with HTTP `Range` after a transient failure and retry up to three times; conflict copies from Finder saves appear in a **冲突副本 / Conflict copies** card in the same section.
- **Favourites / quick locations**: items starred with **添加到收藏** appear at the top of the menu-bar menu and in Settings (click to reveal in Finder); `bhpan fav` manages them from the terminal.
- **Own share links**: Settings → **我的分享链接** lists all active server-side anonymous links (including ones created in the web client) from `GET /api/doc-share/v1/docs-shared-with-anyone` (paginated), synced into `owned-links.json`; shows each link's permissions (预览 / 下载 / 上传, or 仅查看) and edits them with title/expiry/code via `PUT /shared-link/v1/document/anonymous/{id}`; create/edit/revoke from Settings or `bhpan share list|ls|edit|rm`.
- **Version history**: Finder action **版本历史** opens the app window listing server revisions with one-click Restore; `bhpan revisions <path>` and `bhpan restore <path> <n|rev>` do the same from the terminal (subject to the server's version-retention policy).
- **Onboarding + settings, 中文 / English** (follows the system, switchable in Settings): sign in → enable the Finder location, with exact step-by-step instructions for the System Settings switch.
- **Live dashboard** (updates every second, no restart): Finder-location enabled state (including a warning and one-click fix when Finder's Cloud Storage sidebar section is off), drive quota (used / allocated from `/quota/user`), current downloads/uploads with progress and the last transfers, downloaded files & bytes on disk, metadata cache size, disk free space, session expiry (with a macOS notification 48 h before it lapses), version, offline list (count/size, Show, Remove Offline), **清理已下载缓存 / Clear Downloaded Cache** (evicts non-pinned cached files) and **导出诊断报告 / Export Diagnostics** (state summary + log tail, no tokens, saved under `~/Library/Application Support/BHPan/diagnostics/`).
- **Liquid Glass dashboard (macOS 26+, material/bordered fallback to 13)**: Settings is a sidebar workspace (Overview, Transfers, Sharing, Offline & Favorites, Advanced) with glass cards, a quota bar, live error/success status lines, copy confirmation for share links, inline share editing, search clearing and empty states; every window uses transparent chrome with content under the titlebar, and the menu bar opens Settings with ⌘, .
- **Optional local mirror** (off by default): two-way folder sync with conflict copies and baseline-safe deletions (the original engine; available in Settings and through `bhpan sync`).
- **Shared links** (read-only): save 外链 links (e.g. `https://bhpan.buaa.edu.cn/link/…`) in Settings — paste the URL, plus the extraction code if one is required. Saved links appear under **共享链接** at the location root and can be browsed and downloaded without the owner's login; each subscription row offers **保存到我的网盘 / Save to My Drive** (downloads the link tree and uploads it into the personal library as a uniquely named folder); `bhpan link <url>` inspects, downloads or saves from a link in the terminal.
- **CLI** sharing the login: `bhpan ls`, `download`, `upload` (files or folders), `mkdir`, `mv`, `link`, `share`, `search`, `url`, `revisions`, `restore`, `fav`, `pins`, `rm`, `sync`, `status`, `whoami`.
- **Zero third-party dependencies** — Swift package, Foundation + Security + FileProvider + AppKit/SwiftUI. macOS 13+.

## Install

### Download the app (unsigned, ad-hoc signed)

[Download the latest release](https://github.com/anthony-rm/bhpan-for-mac/releases/latest) — a universal build for Apple Silicon and Intel, for macOS 13 Ventura or later.

bhpan-for-mac is free and open source, and the downloadable build is **not notarized by Apple** (there is no paid Developer ID certificate). macOS Gatekeeper will therefore warn the first time you open it. Only download bhpan-for-mac from this repository's Releases page.

1. Download `BHPan-<version>.zip` and unzip it.
2. Move `BHPan.app` to your Applications folder.
3. First launch:
   - **macOS 15 Sequoia or later:** double-click BHPan, dismiss the warning, then open **System Settings → Privacy & Security**, scroll to **Security**, click **Open Anyway**, authenticate, and click **Open Anyway** again.
   - **macOS 13–14:** Control-click (or right-click) `BHPan.app` → **Open** → **Open**.
   - **Terminal alternative** (removes or clears the download quarantine flag, works on all versions):

     ```bash
     xattr -dr com.apple.quarantine /Applications/BHPan.app
     open /Applications/BHPan.app
     ```

     If macOS says BHPan "is damaged and can't be opened", this is the quarantine flag talking — run the `xattr` command above, do not move the app to the Trash. Never disable Gatekeeper globally.
   - The release notes include the zip's SHA-256 checksum; verify your download with `shasum -a 256 BHPan-<version>.zip`.
4. Sign in with **通过浏览器登录** (default) or 学号 + 密码.
5. Click **Open System Settings** (it opens the right pane), find **bhpan** in the list and turn on its switch. The app notices the change by itself within a second — no restart.
6. Open Finder → sidebar **Locations → 北航云盘**.

The menu-bar cloud icon shows state (`exclamationmark.icloud` when the location is not enabled yet or an error occurred; download/upload arrows while transfers run). Its menu shows the drive usage, running transfers, favourite quick locations, plus *Open in Finder*, *Search…*, *Upload Folder…*, *Refresh Finder*, *Settings…*, *Quit*.

Optional CLI:

```bash
ln -sf /Applications/BHPan.app/Contents/MacOS/bhpan /usr/local/bin/bhpan
bhpan login                 # 学号 + 密码 (or: bhpan login --browser)
bhpan ls
bhpan sync --root "我的文档库/个人文档库/some-folder" --dest ~/some-folder
```

### Build from source

**Requirements:** a toolchain with the macOS 26 SDK — Xcode 26+ or the matching Command Line Tools (`xcode-select --install`, no Xcode app needed if your CLT is new enough). No Apple Developer account, no payment. The built app runs on macOS 13 or later; the macOS 26+ SDK is only needed to compile the `NSFileProviderSearching` search support.

```bash
git clone https://github.com/anthony-rm/bhpan-for-mac.git
cd bhpan-for-mac
./scripts/verify.sh            # module boundaries + swift build + swift test (98 tests)
./scripts/build_app.sh         # dist/BHPan.app (+ PlugIns/BHPanFileProvider.appex) + BHPan-<version>.zip
./scripts/build_app.sh --launch
```

The FileProvider extension is assembled without Xcode: a SwiftPM executable target linked with `-e _NSExtensionMain`, packed as `Contents/PlugIns/BHPanFileProvider.appex`, and ad-hoc signed with sandbox + app-group + a `home-relative-path` temporary exception for `Library/Application Support/BHPan/`. The extension shell (`dist/BHPan.app/Contents/MacOS/BHPanApp --remove-domain`) removes the Finder domain.

## How the Finder location behaves

| Action in Finder | What happens |
|---|---|
| Browse a folder | `listDir` on the server; metadata cached in `metadata.json`; contents start dataless |
| Open / copy a cloud-only file | `fetchContents` downloads it into the FileProvider storage |
| Save an edited file | Checks the parent listing first: if the server rev still matches the cached rev it uploads over the same docid; if the server rev advanced, the local edit is uploaded as a `name (conflict …).ext` copy and the original item is left untouched |
| Create file / folder | Upload / `dir/create`; appears on the server immediately |
| Delete | `file/delete` / `dir/delete` on the server |
| **下载到本机** on a folder | Enumerates the subtree (online if needed) and requests downloads for every file |
| **移除本地副本** | Evicts downloaded content for the item(s) |
| **离线可用** / **取消离线** | Records a pin (`pins.json`), enumerates and requests downloads for the subtree; offline records get `contentPolicy = .downloadEagerlyAndKeepDownloaded` (OS won't evict, remote updates download eagerly); cleanup/evict skip pinned files and descendants; unpin removes the pin and re-signals containers |
| **添加到收藏** / **从收藏移除** | Updates `favorites.json`; the app picks it up within a second for the menu-bar quick list and Settings |
| **在网页中打开** / **复制链接** | Queues an action request (`action-queue.json`) that the app executes with `NSWorkspace`/`NSPasteboard` — the sandboxed extension itself may not use AppKit |
| **刷新** | Signals the item's folder, its parent, the working set (and root for categories) so the daemon re-enumerates and diffs against the cache; the menu-bar *Refresh Finder* now also signals all libraries, categories and 共享链接 |
| Rename / move | `file/rename`; `file/move` for files, `dir/move` for folders; Finder keeps the item identity; a name clash comes back to Finder to resolve |
| Shared links (共享链接) | Read-only: subscription list from Settings (`links.json`); anonymous link token (revisit `/link/<id>`, or submit the extraction-code form) used as Bearer; `entry-item` + `dir/list` + `osdownload`; tokens refreshed on expiry/401; link items get namespaced ids (`link:<link-id>:<object>`) so a link to your own folder never collides with the library view |
| **保存到我的网盘** on a subscription | Largest effort: lists the link anonymously, creates a uniquely named folder in the personal library, recreates subfolders, downloads each file through the link and uploads it with the signed-in client |
| List own share links | `GET /doc-share/v1/docs-shared-with-anyone?offset=0&limit=100` (`{entries:[{doc:{id,path,type},link_configs:[…]}], total_count}`), paged and synced into `owned-links.json` |
| Edit a share link | `PUT /shared-link/v1/document/anonymous/{id}` with title/expires_at/password/allow (204); the path listing returns `accessed_times` |
| System search (macOS 26+) | Domain sets `supportsStringSearchRequest` (existing domains updated in place via `addDomain`); extension implements `NSFileProviderSearching` → `BHPanSearchEnumerator` queries ecosearch, caches result records in `metadata.json` so `item(for:)`/`fetchContents` resolve them |
| **版本历史** (files) | Queues a `.versions` action request; the app opens a revisions window (`RevisionsModel`: `file/revisions`, Restore → `file/restorerevision`, then signals the item) |
| Library toggle in Settings | Signals the extension; the Finder view updates on refresh |

State lives in `~/Library/Application Support/BHPan/` (`session.json` 0600, `config.json`, `metadata.json`, `activity.json` transfer ledger, `links.json` saved share links, `owned-links.json` links you created, `favorites.json`, `pins.json`, `action-queue.json`, `cancel-requests.json`, `fp-debug.log`, plus `sync-state.json` for the mirror). The signed app and extension share the login; token refreshes are serialised across processes (`session.lock`) so a refresh in the extension never breaks the app or vice versa.

Mirror sync (optional, off by default) keeps the original conflict-copy behaviour: both-changed keeps a `name (conflict …).ext` copy, deletions require a baseline match, local deletions go to the Trash.

## How it's built

Four SwiftPM targets with boundaries enforced by `scripts/verify.sh` and CI:

- **`Sources/BHPanCore`** — pure Foundation/Security: auth (`AuthCrypto`, `OAuthClient`), efast API client (`BHPanClient`), storage and session (`Storage`, `SharedContainer`, `SessionStore`, `SessionRefreshCoordinator`), `MetadataIndex` (Finder item cache), `ActivityStore` + `CacheAnalyzer`, and the mirror sync engine. Unit-tested without AppKit, FileProvider or a network.
- **`Sources/BHPanFileProvider`** — the Finder extension (`NSFileProviderReplicatedExtension`); `FileProviderBackend` is the actor doing enumeration, fetch, upload and writes.
- **`Sources/BHPanApp`** — the SwiftUI menu-bar app: onboarding, sidebar dashboard, share/favourites/search/versions windows, Liquid Glass controls with a macOS 13 fallback, bilingual `L10n`.
- **`Sources/BHPanCLI`** — the `bhpan` command line, sharing the app's login and state directory.

Tests use Swift Testing (106 tests, 6 suites) with a fake remote API and fake filesystem. CI runs `./scripts/verify.sh` and builds the app bundle on the `xcode-27` runner (the macOS 26+ SDK is needed to compile the `NSFileProviderSearching` search support; the built app still runs on macOS 13).

## Built with / prior art

bhpan-for-mac is a clean-room Swift implementation. **No code from other AnyShare clients is bundled, required, or copied**, and the package builds with Apple's Command Line Tools alone.

- **Apple frameworks and APIs** — FileProvider (`NSFileProviderReplicatedExtension`, `NSFileProviderCustomAction`, `NSFileProviderSearching`), Foundation, Security (RSA via `SecKey`), AppKit, SwiftUI, SwiftPM, Swift Testing.
- **AnyShare 7 protocol** — the efast and OAuth2 HTTP APIs exposed by BUAA's instance, plus the public AISHU AnyShare open API reference (`developers.aishutech.com`). The app registers its own OAuth client at login and never borrows another client's credentials.
- **Community projects in the same space** (none of these are dependencies; see them for terminal-first workflows and protocol notes):
  - [xdedss/dist_bhpan](https://github.com/xdedss/dist_bhpan) — Python CLI for 北航云盘, suited to headless servers.
  - [Fucov/Pansh](https://github.com/Fucov/Pansh) (formerly PanCLI) — Python AnyShare CLI with an interactive shell and multi-school host support.
  - [YingkeSu/bhpan-cli](https://github.com/YingkeSu/bhpan-cli) — TypeScript CLI and shell, `npm install -g bhpan-cli`.
  - [Extra2001/bhpan](https://github.com/Extra2001/bhpan) — Node.js SDK and CLI.
  - [HTwoOhwater/anyshare-university-cli](https://github.com/HTwoOhwater/anyshare-university-cli) — zero-dependency Node CLI targeting AnyShare campuses.
  - [StuHelper/stuhelper-storage-bhpan](https://github.com/StuHelper/stuhelper-storage-bhpan) — Go storage adapter for BHpan.
  - [TH0RGOODMAN/buaa-drive-local-mcp](https://github.com/TH0RGOODMAN/buaa-drive-local-mcp) — Windows MCP/CLI over the official client's synced folder.

If one of these projects helped you find an API detail, thank you — issues and corrections with protocol notes are welcome.

## Roadmap / next goals

- **Live remote changes** — FileProvider working-set notifications so edits made elsewhere appear in Finder without reopening or refreshing a folder.
- **QuickLook previews and thumbnails** — `fetchThumbnails` / QuickLook support so cloud-only photos and PDFs preview without downloading the whole file.
- **Multi-account** — more than one BUAA account in the same Mac session.
- **Other AnyShare 7 schools** — make the server configurable, test against other university instances, and document what differs.
- **Richer conflict handling** — keep the never-overwrite guarantee, and make conflict copies easier to find and resolve.
- **Polish** — more translations, accessibility passes, and automated UI coverage; notarized builds if a Developer ID is ever available (the download will stay free and open source either way).
- **CLI parity** — keep the terminal surface in step with every new Finder feature.

## Contributing

bhpan-for-mac is a small, friendly project and contributions are very welcome — code, translations, bug reports, protocol notes, docs, or just trying it on your account and telling us what felt awkward.

Good first contributions:

- **Translations:** the UI is 简体中文 + English; help adding or improving strings is welcome.
- **Bug reports:** tell us macOS version, what you expected, what happened, and whether it reproduces in the CLI or Finder.
- **Protocol notes for other AnyShare schools:** add a note or a test fixture if you can verify another instance.
- **Finder UX:** action labels, onboarding clarity, empty states, keyboard flow.
- **Tests:** extend the Swift Testing suites around OAuth, efast API parsing, the sync planner and conflict copies, metadata index, share links and activity tracking.

Before opening a PR, read [CONTRIBUTING.md](CONTRIBUTING.md), run `./scripts/verify.sh`, and keep the module boundaries intact (`BHPanCore` stays Foundation/Security-only; only `BHPanApp` imports AppKit/SwiftUI; only `BHPanFileProvider` imports FileProvider). If you have a big idea, start an issue first so we can shape it together.

**Never commit credentials, `session.json`, or personal library names.** State files and `tasks/` are gitignored for that reason.

## Limitations (honest)

- **Not notarized** (ad-hoc signed): first launch needs the `xattr -dr` step; the Finder extension must be switched on once in System Settings.
- **Shared links are read-only** and need the network for every listing; links that require phone verification (`verify_mobile`) are rejected. A link to a folder in your own library shows a second, read-only copy of it under 共享链接 (separate Finder items, same cloud content).
- **Concurrent edit conflicts** keep both versions: the local edit becomes a timestamped `name (conflict …).ext` copy (no merge prompt, no silent overwrite).
- **Version history** depends on the server's retention policy; `file/revisions` only lists versions the server kept (fresh test files sometimes show only the current revision until the server retains one).
- **Search** requires macOS 26+ for system Spotlight/Finder integration (`NSFileProviderSearching`); the menu-bar window and `bhpan search` work on macOS 13+. Hits come from the server index and can point outside the libraries shown in Finder, in which case download follows the server's permission rules.
- **Transfers** can be cancelled while in flight (the extension polls `cancel-requests.json` every 250 ms and aborts the URL session; FileProvider may briefly retry a cancelled fetch before giving up). Failed downloads can be retried from Settings. Notifications require the one-time macOS permission prompt.
- No multi-account.
- Only tested against BUAA's instance (`bhpan.buaa.edu.cn`). Other AnyShare 7 schools likely work by changing the server, untested.
- Finder shows the location under **Locations**; it is a FileProvider domain, so the same `EDEADLK` terminal caveat as the official client applies to in-place terminal reads of cloud-only files (open in Finder or use `bhpan download`).

## License

[MIT](LICENSE) © 2026 Anthony RM. Not affiliated with Beihang University or AISHU Technology.
