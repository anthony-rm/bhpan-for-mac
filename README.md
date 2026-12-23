# bhpan-for-mac

**北航云盘 as a native Finder location — on demand, with cloud-only placeholders, working sync, and a CLI.**

A small menu-bar app plus a Finder FileProvider extension (like AnyShare, OneDrive, iCloud) and a `bhpan` CLI. Sign in with BUAA SSO in your browser and your cloud appears under **Locations** in Finder as **北航云盘**. Files stay in the cloud until you open them or click **Download Now**; edits upload back; new files and folders are created on the server; deletions sync. No borrowed credentials, no AnyShare client dependency.

## What it does

- **Browser sign-in by default** through the site's OAuth2 flow (北航统一身份认证); student-ID + password (RSA-encrypted) is available as a fallback. The app registers its own OAuth client.
- **Finder location** `北航云盘` (FileProvider domain `bhpan`): `我的文档库 / 共享文档库 / 部门文档库 / 自定义文档库 → library → folders → files`. Every library your account can access is shown (including all 共享文档库 libraries).
- **Dataless files**: everything starts cloud-only (Finder shows the cloud/download badge); opening a file downloads it, `Remove Download` frees the local copy. Size and dates come from the server.
- **Offline mode**: right-click a file or folder in Finder and choose **离线可用 / Keep Offline** — the whole subtree is downloaded and pinned in `pins.json`. Pinned items (and descendants of pinned folders) use FileProvider's `.downloadEagerlyAndKeepDownloaded` content policy, so macOS keeps them on this Mac even under low disk pressure and downloads remote updates eagerly; **清理已下载缓存 / Clear Downloaded Cache** and **移除本地副本** skip offline content. Choose **取消离线 / Remove Offline** to allow eviction again. Offline items appear in the menu-bar menu (click to reveal in Finder) and Settings shows the offline file count / size with Show / Remove Offline; **在 Finder 中选择离线内容…** jumps to the location to pick more.
- **Finder actions** (right-click / toolbar): **下载到本机 / Download Now** (temporary cache; file or the whole folder subtree), **移除本地副本 / Remove Download**, **离线可用 / Keep Offline** (pin + recursive download + keep downloaded), **取消离线 / Remove Offline**, **分享… / Share…** (opens a small share dialog for the selected file/folder with title, permanent/7-day/30-day/custom expiry, extraction code + random generator, preview/download/upload permissions, visit limit; shows the link with Copy / Open in Web), **添加到收藏 / Add to Favorites**, **从收藏移除 / Remove from Favorites**, **在网页中打开 / Open in Web**, **复制链接 / Copy Link**, **刷新 / Refresh** (re-enumerates the selected folder and its parent so new remote files appear without reopening), **版本历史 / Version History** (files; opens the app's revisions window with restore).
- **Uploads, edits, rename and move** from Finder: create files/folders, save changes in place (overwrite upload keeping the same docid), rename and move files/folders (item identifiers stay stable; a name collision is handed back to Finder to resolve), delete files/folders. Remote changes show up when a folder is refreshed/re-opened. If a file changed on the server since it was cached, saving from Finder never overwrites the remote edit: the local edit is uploaded as `name (conflict YYYY-MM-DD HH.mm.ss).ext` next to it. Large uploads (> 8 MB) use the server's chunked multipart API (4 MB parts, retried per part); folder uploads from Finder or `bhpan upload <folder>` recreate the tree.
- **Search**: system search (Spotlight/Finder search across accounts) through `NSFileProviderSearching` on macOS 26+ (the domain sets `supportsStringSearchRequest`; results come from the ecosearch index and are cached as provider items so they can be opened/downloaded), a menu-bar **搜索… / Search…** window (click a result to open it in the web client), and `bhpan search <keyword>` / `bhpan url <path>` from the terminal.
- **Transfer centre**: menu-bar icon switches to download/upload arrows with a transfer count tooltip, the menu lists active and failed transfers; active downloads/uploads can be cancelled from Settings (the extension polls `cancel-requests.json` and aborts the URL session; cancelled entries show as 已取消), failed downloads offer **重试 / Retry**, and long (≥ 4 MB or ≥ 3 s) or failed (non-cancelled) transfers post a macOS notification once allowed.
- **Favourites / quick locations**: items starred with **添加到收藏** appear at the top of the menu-bar menu and in Settings (click to reveal in Finder); `bhpan fav` manages them from the terminal.
- **Own share links**: Settings → **我的分享链接** lists all active server-side anonymous links (including ones created in the web client) from `GET /api/doc-share/v1/docs-shared-with-anyone` (paginated), synced into `owned-links.json`; shows each link's permissions (预览 / 下载 / 上传, or 仅查看) and edits them with title/expiry/code via `PUT /shared-link/v1/document/anonymous/{id}`; create/edit/revoke from Settings or `bhpan share list|ls|edit|rm`.
- **Version history**: Finder action **版本历史** opens the app window listing server revisions with one-click Restore; `bhpan revisions <path>` and `bhpan restore <path> <n|rev>` do the same from the terminal (subject to the server's version-retention policy).
- **Onboarding + settings, 中文 / English** (follows the system, switchable in Settings): sign in → enable the Finder location, with exact step-by-step instructions for the System Settings switch.
- **Live dashboard** (updates every second, no restart): Finder-location enabled state, drive quota (used / allocated from `/quota/user`), current downloads/uploads and the last transfers, downloaded files & bytes on disk, metadata cache size, disk free space, session expiry, version, offline list (count/size, Show, Remove Offline) and **清理已下载缓存 / Clear Downloaded Cache** (evicts non-pinned cached files).
- **Liquid Glass dashboard (macOS 26+, material/bordered fallback to 13)**: Settings is a sidebar workspace (Overview, Transfers, Sharing, Offline & Favorites, Advanced) with glass cards, a quota bar, live error/success status lines, copy confirmation for share links, inline share editing, search clearing and empty states; every window uses transparent chrome with content under the titlebar, and the menu bar opens Settings with ⌘, .
- **Optional local mirror** (off by default): two-way folder sync with conflict copies and baseline-safe deletions (the original engine; available in Settings and through `bhpan sync`).
- **Shared links** (read-only): save 外链 links (e.g. `https://bhpan.buaa.edu.cn/link/…`) in Settings — paste the URL, plus the extraction code if one is required. Saved links appear under **共享链接** at the location root and can be browsed and downloaded without the owner's login; each subscription row offers **保存到我的网盘 / Save to My Drive** (downloads the link tree and uploads it into the personal library as a uniquely named folder); `bhpan link <url>` inspects, downloads or saves from a link in the terminal.
- **CLI** sharing the login: `bhpan ls`, `download`, `upload` (files or folders), `mkdir`, `mv`, `link`, `share`, `search`, `url`, `revisions`, `restore`, `fav`, `pins`, `rm`, `sync`, `status`, `whoami`.
- **Zero third-party dependencies** — Swift package, Foundation + Security + FileProvider + AppKit/SwiftUI. macOS 13+.

## Install

Download `BHPan-<version>.zip` from Releases, unzip, then:

```bash
cp -R BHPan.app /Applications/
xattr -dr com.apple.quarantine /Applications/BHPan.app     # ad-hoc signed: clear the download quarantine
open /Applications/BHPan.app
```

1. Sign in with **通过浏览器登录** (default) or 学号 + 密码.
2. Click **Open System Settings** (it opens the right pane), find **bhpan** in the list and turn on its switch. The app notices the change by itself within a second — no restart.
3. Open Finder → sidebar **Locations → 北航云盘**.

The menu-bar cloud icon shows state (`exclamationmark.icloud` when the location is not enabled yet or an error occurred; download/upload arrows while transfers run). Its menu shows the drive usage, running transfers, favourite quick locations, plus *Open in Finder*, *Search…*, *Upload Folder…*, *Refresh Finder*, *Settings…*, *Quit*.

Optional CLI:

```bash
ln -sf /Applications/BHPan.app/Contents/MacOS/bhpan /usr/local/bin/bhpan
bhpan login                 # 学号 + 密码 (or: bhpan login --browser)
bhpan ls
bhpan sync --root "我的文档库/安泰_73246201/some-folder" --dest ~/some-folder
```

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

## Build from source

```bash
./scripts/verify.sh            # module boundaries + swift build + swift test (98 tests)
./scripts/build_app.sh         # dist/BHPan.app (+ PlugIns/BHPanFileProvider.appex) + BHPan-0.10.0.zip
./scripts/build_app.sh --launch
```

The FileProvider extension is assembled without Xcode: a SwiftPM executable target linked with `-e _NSExtensionMain`, packed as `Contents/PlugIns/BHPanFileProvider.appex`, and ad-hoc signed with sandbox + app-group + a `home-relative-path` temporary exception for `Library/Application Support/BHPan/`. The extension shell (`dist/BHPan.app/Contents/MacOS/BHPanApp --remove-domain`) removes the Finder domain.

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

MIT.
