# bhpan-for-mac

**北航云盘 as a native Finder location — on demand, with cloud-only placeholders, working sync, and a CLI.**

A small menu-bar app plus a Finder FileProvider extension (like AnyShare, OneDrive, iCloud) and a `bhpan` CLI. Sign in with BUAA SSO in your browser, pick the libraries you want, and your cloud appears under **Locations** in Finder as **北航云盘**. Files stay in the cloud until you open them or click **Download Now**; edits upload back; new files and folders are created on the server; deletions sync. No borrowed credentials, no AnyShare client dependency.

## What it does

- **Browser sign-in by default** through the site's OAuth2 flow (北航统一身份认证); student-ID + password (RSA-encrypted) is available as a fallback. The app registers its own OAuth client.
- **Finder location** `北航云盘` (FileProvider domain `bhpan`): `我的文档库 / 共享文档库 / 部门文档库 / 自定义文档库 → library → folders → files`.
- **Dataless files**: everything starts cloud-only (Finder shows the cloud/download badge); opening a file downloads it, `Remove Download` frees the local copy. Size and dates come from the server.
- **Finder actions** (right-click / toolbar): **下载到本机 / Download Now** (file or the whole folder subtree) and **移除本地副本 / Remove Download**.
- **Uploads, edits, rename and move** from Finder: create files/folders, save changes in place (overwrite upload keeping the same docid), rename and move files/folders (item identifiers stay stable; a name collision is handed back to Finder to resolve), delete files/folders. Remote changes show up when a folder is refreshed/re-opened.
- **Onboarding + settings, 中文 / English** (follows the system, switchable in Settings): sign in → choose libraries → enable the Finder location, with exact step-by-step instructions for the System Settings switch.
- **Live dashboard** (updates every second, no restart): Finder-location enabled state, drive quota (used / allocated from `/quota/user`), current downloads/uploads and the last transfers, downloaded files & bytes on disk, metadata cache size, disk free space, session expiry, version.
- **Optional local mirror** (off by default): two-way folder sync with conflict copies and baseline-safe deletions (the original engine; available in Settings and through `bhpan sync`).
- **Shared links** (read-only): save 外链 links (e.g. `https://bhpan.buaa.edu.cn/link/…`) in Settings — paste the URL, plus the extraction code if one is required. Saved links appear under **共享链接** at the location root and can be browsed and downloaded without the owner's login; `bhpan link <url>` inspects or downloads from a link in the terminal.
- **CLI** sharing the login: `bhpan ls`, `download`, `upload`, `mkdir`, `mv`, `link`, `rm`, `sync`, `status`, `whoami`.
- **Zero third-party dependencies** — Swift package, Foundation + Security + FileProvider + AppKit/SwiftUI. macOS 13+.

## Install

Download `BHPan-<version>.zip` from Releases, unzip, then:

```bash
cp -R BHPan.app /Applications/
xattr -dr com.apple.quarantine /Applications/BHPan.app     # ad-hoc signed: clear the download quarantine
open /Applications/BHPan.app
```

1. Sign in with **通过浏览器登录** (default) or 学号 + 密码.
2. Pick libraries to show in Finder.
3. Click **Open System Settings** (it opens the right pane), find **bhpan** in the list and turn on its switch. The app notices the change by itself within a second — no restart.
4. Open Finder → sidebar **Locations → 北航云盘**.

The menu-bar cloud icon shows state (`exclamationmark.icloud` when the location is not enabled yet or an error occurred). Its menu shows the drive usage and running transfers, plus *Open in Finder*, *Refresh Finder*, *Settings…*, *Quit*.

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
| Save an edited file | Uploaded over the same docid (new revision); item version follows the new rev |
| Create file / folder | Upload / `dir/create`; appears on the server immediately |
| Delete | `file/delete` / `dir/delete` on the server |
| **下载到本机** on a folder | Enumerates the subtree (online if needed) and requests downloads for every file |
| **移除本地副本** | Evicts downloaded content for the item(s) |
| Rename / move | `file/rename`; `file/move` for files, `dir/move` for folders; Finder keeps the item identity; a name clash comes back to Finder to resolve |
| Shared links (共享链接) | Read-only: subscription list from Settings (`links.json`); anonymous link token (revisit `/link/<id>`, or submit the extraction-code form) used as Bearer; `entry-item` + `dir/list` + `osdownload`; tokens refreshed on expiry/401; link items get namespaced ids (`link:<link-id>:<object>`) so a link to your own folder never collides with the library view |
| Library toggle in Settings | Signals the extension; the Finder view updates on refresh |

State lives in `~/Library/Application Support/BHPan/` (`session.json` 0600, `config.json`, `metadata.json`, `activity.json` transfer ledger, `links.json` saved share links, `fp-debug.log`, plus `sync-state.json` for the mirror). The signed app and extension share the login; token refreshes are serialised across processes (`session.lock`) so a refresh in the extension never breaks the app or vice versa.

Mirror sync (optional, off by default) keeps the original conflict-copy behaviour: both-changed keeps a `name (conflict …).ext` copy, deletions require a baseline match, local deletions go to the Trash.

## Build from source

```bash
./scripts/verify.sh            # module boundaries + swift build + swift test (82 tests)
./scripts/build_app.sh         # dist/BHPan.app (+ PlugIns/BHPanFileProvider.appex) + BHPan-0.5.0.zip
./scripts/build_app.sh --launch
```

The FileProvider extension is assembled without Xcode: a SwiftPM executable target linked with `-e _NSExtensionMain`, packed as `Contents/PlugIns/BHPanFileProvider.appex`, and ad-hoc signed with sandbox + app-group + a `home-relative-path` temporary exception for `Library/Application Support/BHPan/`. The extension shell (`dist/BHPan.app/Contents/MacOS/BHPanApp --remove-domain`) removes the Finder domain.

## Limitations (honest)

- **Not notarized** (ad-hoc signed): first launch needs the `xattr -dr` step; the Finder extension must be switched on once in System Settings.
- **Shared links are read-only** and need the network for every listing; links that require phone verification (`verify_mobile`) are rejected. A link to a folder in your own library shows a second, read-only copy of it under 共享链接 (separate Finder items, same cloud content).
- **Concurrent edit conflicts** are not detected in the extension: saving over a file uploads a new revision regardless of the base revision (the mirror mode has full conflict copies, the FileProvider path does not yet).
- No search, no sharing links management UI (create/revoke), no multi-account.
- Only tested against BUAA's instance (`bhpan.buaa.edu.cn`). Other AnyShare 7 schools likely work by changing the server, untested.
- Finder shows the location under **Locations**; it is a FileProvider domain, so the same `EDEADLK` terminal caveat as the official client applies to in-place terminal reads of cloud-only files (open in Finder or use `bhpan download`).

## License

MIT.
