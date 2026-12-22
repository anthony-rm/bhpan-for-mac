# bhpan-for-mac

**A native macOS client for BUAA's bhpan (北航云盘) that syncs real files and keeps both sides of every conflict.**

The official AnyShare client mounts the cloud through a FileProvider extension that crashes on stale caches, hides a login window behind an expired token, and hands cloud-only files to CLI tools as "Resource deadlock avoided". bhpan-for-mac takes the other road: a small menu-bar app plus a `bhpan` CLI that mirror the libraries you pick into a local folder with a plain, boring sync engine — no database to rot, no black box, and no lost edits.

## What it does

- **Sign in with your BUAA account** against `bhpan.buaa.edu.cn` using the site's own OAuth2 flow (student ID + password, RSA-encrypted; or browser sign-in through 统一身份认证). Registers its own OAuth client — nothing borrowed from the desktop app.
- **Pick libraries to sync** — 我的文档库 / 共享文档库 / 部门文档库 / 自定义文档库 — into `~/北航云盘/<分类>/<文档库>/` (folder is configurable).
- **Two-way sync every 60 s** (menu-bar icon shows state; manual 立即同步; pause/continue).
- **Conflict safety by design**:
  - remote files are deleted only when the local copy was deleted and the remote revision is unchanged since the last sync;
  - local files are deleted (to the Trash) only when the remote was deleted and the local copy is unchanged;
  - if both sides changed, the local version is kept as `name (conflict YYYY-MM-DD HHmm).ext`, uploaded as a new remote file, and the remote version is written to the original name. Nothing is overwritten silently.
- **A real CLI** sharing the same login and state: `bhpan ls`, `download`, `upload`, `mkdir`, `rm`, `sync` (all libraries or `--root/--dest` for one folder), `status`, `whoami`.
- **Zero third-party dependencies** — Swift package, Foundation + Security + AppKit/SwiftUI only. macOS 13+.

## Install

Download `BHPan-<version>.zip` from Releases, unzip, then:

```bash
cp -R BHPan.app /Applications/
xattr -dr com.apple.quarantine /Applications/BHPan.app     # ad-hoc signed: clear the download quarantine
open /Applications/BHPan.app
```

The menu-bar cloud icon appears (no Dock icon). Enter your student ID and password in the login window, or click 浏览器登录. Your personal library starts syncing to `~/北航云盘`; choose more libraries under 设置….

Optional CLI:

```bash
ln -sf /Applications/BHPan.app/Contents/MacOS/bhpan /usr/local/bin/bhpan
bhpan login                 # 学号 + 密码 (or: bhpan login --browser)
bhpan ls
bhpan sync --root "我的文档库/安泰_73246201/some-folder" --dest ~/some-folder
```

## Sync model (what to expect)

| Situation | What bhpan does |
|---|---|
| New file on either side | downloaded / uploaded |
| Local edit, remote unchanged | uploaded over the remote file (same docid) |
| Remote edit, local unchanged | downloaded, local file replaced, remote mtime applied |
| Both changed | conflict copy (see above), both versions survive |
| File exists on both sides, no prior sync record | same size → adopted as in sync; different size → conflict copy |
| Local delete, remote unchanged | remote file deleted |
| Local delete, remote changed | remote version downloaded back (never delete newer remote data) |
| Remote delete, local unchanged | local file moved to Trash |
| Remote delete, local edited | local file uploaded again as a new remote file |
| Local file vs remote folder (or back) | type-mismatch conflict: both kept, local side renamed to a conflict copy |
| `.DS_Store`, `._*`, `.bhpan*` | ignored on both sides |

State lives in `~/Library/Application Support/BHPan/` (`session.json` 0600, `config.json`, `sync-state.json`).

## Build from source

```bash
./scripts/verify.sh            # module boundaries + swift build + swift test
./scripts/build_app.sh         # dist/BHPan.app + dist/BHPan-0.1.0.zip (adhoc-signed)
./scripts/build_app.sh --launch
```

Requires macOS 13+ and the Swift toolchain (Command Line Tools are enough; no Xcode project). Tests use Swift Testing (`swift test`).

## Limitations (honest)

- It is **mirror sync**, not a dataless cloud mount: everything in an enabled library is stored on disk. Large shared libraries need disk space; enable only what you need.
- Password sign-in cannot be exercised by CI; some accounts may need the browser flow (统一身份认证 / 2FA). If the server asks for a verification code, use 浏览器登录.
- Only tested against BUAA's instance (`bhpan.buaa.edu.cn`). Other AnyShare 7 schools likely work by changing the server, but that is untested.
- Not notarized: first launch needs the `xattr -dr` step above.

## License

MIT.
