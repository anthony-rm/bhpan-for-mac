# Evidence log

Raw probe commands and observed results backing tasks/plan.md. Re-run to confirm.

## 2026-12-22 — live probes against bhpan.buaa.edu.cn

### OAuth client registration (own client)

```
POST https://bhpan.buaa.edu.cn/oauth2/clients
{"grant_types":["authorization_code","refresh_token","implicit"],
 "response_types":["token id_token","code","token"],"scope":"offline openid all",
 "redirect_uris":["http://127.0.0.1:8765/callback"],
 "post_logout_redirect_uris":["http://127.0.0.1:8765/logout"],
 "client_name":"bhpan-for-mac-probe",
 "metadata":{"device":{"name":"bhpan-for-mac","client_type":"web","description":"bhpan-for-mac"}},
 "login_form":{"remember_password_visible":true}}
-> 201 {"client_id":"6cec0bbc-2908-46e8-87cc-...","client_secret":"JS8~e2TSZC2lJengsqDBqV7M..."}
GET /oauth2/auth?client_id=<new>&...&redirect_uri=http://127.0.0.1:8765/callback&state=probe-state-12345678
-> 200 https://bhpan.buaa.edu.cn:443/oauth2/signin?login_challenge=eb104ac83c8547aeaf2bb61afea8e92a
   HTML contains "challenge" and "csrftoken"
```

### RSA public keys on the sign-in page

Fetched `https://bhpan.buaa.edu.cn/oauth2/_next/static/chunks/pages/signin-c48cff0def79ace2ad81.js`
and found two `publicKeyFromPem("-----BEGIN PUBLIC KEY-----\n…")` literals:

- 1024-bit: `MIGfMA0GCSqGSIb3DQEBAQUAA4GNADCBiQKBgQC7JL0DcaMUHumSdhxXTxqiABBC…`
- 2048-bit: `MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEA4E+eiWRwffhRIPQYvlXU…`
  (saved to tasks/buaa-pubkey.pem — the same key as in the Next.js chunk hash
  `b901c1981d90c414bee7abda5d5c728c6b22aa81…`)

### efast API with a Bearer access token

Base: `https://bhpan.buaa.edu.cn/api/efast/v1`, header `Authorization: Bearer <access_token>`.

| Call | Result |
|---|---|
| `GET /entry-doc-lib?type=user_doc_lib&sort=doc_lib_name&direction=asc` | 200, 1 library (`安泰_73246201`) |
| `GET /entry-doc-lib?type=shared_user_doc_lib…` | 200, 38 libraries |
| `GET /entry-doc-lib?type=department_doc_lib…` | 200, 2 libraries |
| `GET /entry-doc-lib?type=custom_doc_lib…` | 200, 10 libraries |
| `POST /dir/list {"docid": <root>, "attr": false}` | `{dirs:[…], files:[…]}`; fields: docid, name, size, rev, modified (µs epoch), client_mtime (files); dirs have size −1 |
| `POST /dir/create {"docid": <root>, "name": "_bhpan_api_probe"}` | `{"docid":"gns://…"}` |
| `POST /file/osbeginupload {"docid": dir, "length": 22, "name": "probe.txt", "reqmethod": "PUT"}` | `{"authrequest":["PUT", "<bucket url>", "Authorization: AWS …", …], "docid": …, "rev": …}` |
| PUT 22 bytes to bucket url with returned headers | 200 |
| `POST /file/osendupload {"docid": …, "rev": …}` | `{"editor":"…","modified":1797947131084626,"name":"probe.txt"}` |
| `POST /file/osdownload {"docid": file, "authtype": "QUERY_STRING"}` | `{"authrequest":["GET","<bucket url>",…],"size":22,"rev":…}`; GET returned the 22 bytes |
| `POST /file/delete {"docid": file}` | 200 empty body |
| `POST /dir/delete {"docid": dir}` | 200 `{"isdirexist":false}` (probe dir with one child removed) |

### Toolchain probe

```
swiftc -typecheck -target arm64-apple-macos13.0 probe.swift   # NSStatusItem, NSMenu, NSHostingView, NSOpenPanel, SecKeyCreateEncryptedData(.rsaEncryptionPKCS1), URLSession async
exit 0
```

`import Testing` does not resolve in a bare `swiftc` typecheck; SwiftPM test targets do
(Keepers on this machine runs Swift Testing through `swift test`).

### Not verified

- Password sign-in end-to-end (needs the user's account + password).
- Browser sign-in completion through BUAA SSO (needs a browser session with credentials).

## 2026-12-22 — build + live verification of bhpan-for-mac

### Unit tests

```
$ ./scripts/verify.sh
module boundaries: ok
Build complete! (0,30 s)
Build complete! (0,28 s)
✔ Test run with 60 tests in 0 suites passed after 0.179 seconds.
```

### CLI live round trip (session copied from the running AnyShare login; BHPAN_HOME scratch dir)

```
$ bhpan status                     # account 安泰_73246201, server https://bhpan.buaa.edu.cn, token expiry shown
$ bhpan ls                         # 我的文档库/安泰_73246201 + 共享文档库/… + 部门/自定义
$ bhpan mkdir "我的文档库/安泰_73246201" _bhpan_cli_test
gns://9192ACB08EA14F8D85D5206548096B49/170C5D7011ED4DF587A3EFCF946F5D81
$ bhpan upload local/probe.txt "我的文档库/安泰_73246201/_bhpan_cli_test"
已上传 probe.txt (24 B) gns://…/65D229332BD44C64BBD65EB04E218673
$ bhpan upload local/second.txt "我的文档库/安泰_73246201/_bhpan_cli_test"
已上传 second.txt (12 B) gns://…/F9E5D04EC35443A28D914752F0FD988D
$ bhpan ls "…/_bhpan_cli_test" --json
probe.txt rev 8220E8FEA91146BAADAA3F932461BC56 size 24; second.txt rev 51B27E71F9FA40E2A6A9D9DF2F36F21A size 12
$ bhpan download "…/probe.txt" dl-probe.txt
已下载 dl-probe.txt (24 B)   # cmp: content matches
$ bhpan sync --root "…/_bhpan_cli_test" --dest sync-local
下载 2 · 上传 0 · 删除远端 0 · 删除本地 0 · 冲突 0
$ bhpan sync --root … --dest …     # again
下载 0 · 上传 0 · 删除远端 0 · 删除本地 0 · 冲突 0
# local edit probe.txt
$ bhpan sync …
下载 0 · 上传 1 · …   # remote rev becomes 05ECEC74F403412EA4265BDBF2E94DDE (21 B)
# local new file local-only.txt
$ bhpan sync …        # 上传 1, remote lists local-only.txt
# rm local second.txt
$ bhpan sync …        # 删除远端 1, remote no longer lists second.txt
# local edit + remote replace same name (delete remote + upload new)
$ bhpan sync …        # 下载 1 · 上传 1 · 冲突 1
local: probe (conflict 2026-12-22 2203).txt = "local conflict edit 2"; probe.txt = "remote conflict edit 2"
remote: probe (conflict 2026-12-22 2203).txt 22 B; probe.txt 23 B
$ bhpan sync …        # 0 ops (stable)
# remote delete probe.txt
$ bhpan sync …        # 删除本地 1
$ bhpan rm "…/_bhpan_cli_test"   # cleanup; test dir gone from remote
```

One transient failure observed: one download timed out ("The request timed out."); the
retry of the same sync downloaded the file. The engine leaves the item for the next
cycle without corrupting state.

### OAuth plumbing live probe

```
POST /oauth2/clients (client_name bhpan-for-mac-probe, redirect http://127.0.0.1:8765/callback)
-> 201 {client_id, client_secret}
GET /oauth2/auth?... -> 200 signin page; challenge + csrftoken present
signin chunk pages/signin-*.js -> two publicKeyFromPem literals (1024-bit MIGf…, 2048-bit MIIBIjANBgkqh…)
```

### App smoke test

```
$ BHPAN_HOME=<empty> dist/BHPan.app/Contents/MacOS/BHPanApp
System Events: window "登录 bhpan" 420x268        # logged-out -> login window
$ BHPAN_HOME=<test home with session, no matching enabled library> …/BHPanApp
process alive after 4 s, zero windows, no crash  # logged-in menu-bar state
```

### Official AnyShare client token refresh (side observation)

At 22:11:50 CST the AnyShare sync host refreshed its own token: `as_token.expires_at`
moved from 22:11:50 to 23:11:58 with a rotated refresh token. Auto-refresh confirmed.

## 2026-12-22 (late) — FileProvider extension feasibility + v2 live verification

### Feasibility spike (ad-hoc appex without Xcode)

A minimal hand-built FileProvider extension (`ProbeItem`, one `hello.txt`) proved the
following on this machine (macOS 26A434 build, CLT only, ad-hoc signatures):

- Extension binary must enter through `_NSExtensionMain` (linker `-e`), not a Swift
  `main`. A Swift main launched, logged "Ready for handshake from host", then exited
  with `libxpc` assertion `0x87` and the domain was marked disabled after crashes.
- Extension must be sandboxed (`com.apple.security.app-sandbox`) and entitled to an
  app group matching `NSExtensionFileProviderDocumentGroup`; otherwise pkd rejects it
  ("plug-ins must be sandboxed" / "doesn't have a group container for document
  group"). Container is created by containermanagerd (`group.com.anthonyrm.*`).
- Sign inside-out (appex with entitlements, then app **without** `--deep`).
- Every `NSFileProviderItem` needs a non-empty `filename` (root: the domain display
  name), otherwise: `[CRIT] Provider returned invalid item … missing filename`.
- **New domains are created `user-disabled` by default** (`Domains.plist` in
  `~/Library/Application Support/FileProvider/<ext-id>/` has `Enabled = false`;
  `fileproviderctl dump` shows `⏹ user-disabled`). Every FileProvider call until
  the user switches it on in System Settings → Login Items & Extensions →
  File Providers returns `NSFileProviderErrorDomain -2011 domainDisabled`.
  For the automated test the flag was flipped in that plist and `fileproviderd`
  restarted; the app itself surfaces the toggle + opens the settings pane.
- Sandbox detail: inside the appex `FileManager` reports the container as home, so
  `~/Library/Application Support/BHPan` resolved wrongly and reads were denied
  (`deny(1) file-read-data …/session.json`). Fix: resolve the real home with
  `getpwuid(getuid()).pw_dir` and add
  `com.apple.security.temporary-exception.files.home-relative-path.read-write` =
  `/Library/Application Support/BHPan/` to the extension entitlements.
- `nsurl` reads of dataless FileProvider files from a plain terminal still return
  `EDEADLK` (same as AnyShare); `NSFileCoordinator` reads in an app and Finder
  materialize them.

### v2 live verification (dist/BHPan.app 0.2.0, session copied from the signed-in AnyShare)

- `BHPAN_HOME`-isolated build launch shows the onboarding (欢迎 → 浏览器登录 → 文档库
  → 启用 Finder); screenshots checked in zh + en; window title bhpan.
- App on launch with a valid session: added domain `bhpan` → `~/Library/CloudStorage/bhpan-北航云盘`,
  Domains.plist `DisplayName=北航云盘, Enabled=False` (expected user-disabled state,
  status icon `exclamationmark.icloud`).
- With the domain enabled for the test and token valid:
  - root enumerated: `我的文档库 / 共享文档库 / 部门文档库 / 自定义文档库` (5 entries incl. `.Trash`);
  - `我的文档库` → `安泰_73246201`; library root → 4 entries; folder
    `Computer Science Group Project Submission` → 11 zips (all from live API);
    `metadata.json` written (6.8 KB after 3 enumerations);
  - read `Megalobreaker.zip` via `NSFileCoordinator`: materialized 19,806,031 bytes
    (dataless → downloaded through `fetchContents` → `osdownload`).
- `fileproviderctl evaluate` on a folder lists both custom actions with rule result
  YES: `com.anthonyrm.bhpan.action.download`, `com.anthonyrm.bhpan.action.evict`;
  item userInfo exposes `canDownload = 1`, `canEvict = 1`.
- Overwrite upload (used by modifyItem): `osbeginupload` with `docid = existing file
  docid`, `name` omitted, `reqmethod = PUT` → new rev `FC5F42…`, same docid, content
  `version two!`, size 13; test folder deleted afterwards. Create → upload → list →
  download → delete round trip clean.
- Cleanup: test domain removed via `dist/BHPan.app/Contents/MacOS/BHPanApp --remove-domain`;
  test session/config/metadata/log deleted; probe apps/domains/containers removed.
  Two orphan placeholder dirs (`FPProbe-FPProbe`, `FPProbe3-FPProbe2`) remain in
  `~/Library/CloudStorage` — permission-protected by FileProvider after their
  domains were removed; harmless, gone after reboot/re-login.

### Not verified (v2)

- Password and browser SSO completion with the user's credentials (browser login
  UI verified, flow code unchanged from v1; server callback not exercised).
- Custom-action invocation by clicking in Finder (registration + activation rules
  verified with `fileproviderctl evaluate`; handler uses `requestDownload` / `evictItem`).
- Rename/move (intentionally unsupported, returns an error).


## 2026-12-22 (v0.3) — usability fixes + live info

- Onboarding step 3 now shows numbered instructions (Open System Settings → find bhpan →
  turn switch on → return; state updates by itself). Screenshot verified (zh):
  `1. 点击下方「打开系统设置」。 2. 在「通用 → 登录项与扩展」的列表里找到 bhpan，打开它旁边的开关… 3. 回到这个窗口：状态会自动变为已启用，无需重启应用。`
  The button target URL `x-apple.systempreferences:com.apple.LoginItems-Settings.extension`
  was verified to open System Settings → Général → Ouverture with the list entry
  `bhpan — Fournisseur de fichiers`.
- Location state is polled every second (`FinderLocation.isEnabled()` reads the
  Domains.plist flag), so enabling in System Settings flips the row/menu status without
  restarting the app.
- Quit menu item fixed: it previously used `NSApplication.terminate(_:)` with the
  AppDelegate as target (AppDelegate does not implement it → item disabled). Now
  `#selector(quitApp)` → `NSApp.terminate(nil)` with target self.
- `/api/efast/v1/quota/user` probe (read-only, user session): `{"allocated":214748364800,
  "used":10728072395}` → 200 GB / 9.99 GB. `BHPanClient.quota()` decodes it.
- Settings dashboard verified by screenshot: account + quota bar
  (`云盘已用 10.73 GB / 200.00 GB (5.0%)` style — custom formatter so decimals do not
  follow the French system locale in a Chinese UI), Finder status, Transfers (empty
  state), Storage rows (downloaded files/bytes, indexed entries, metadata cache, disk
  free, session expiry, version 0.3.0).
- Transfer ledger: extension records begin/end of `fetchContents` downloads and
  `create/modify` uploads in `activity.json` (flock + 15-min stale pruning); app polls
  it every second. Unit-tested (active→recent, persistence, pruning, cap, quota
  decoding, cache analyzer path resolution + allocated-byte accounting).
- `scripts/verify.sh`: 72 tests in 2 suites pass. `scripts/build_app.sh` → 0.3.0.

## 2026-12-22 (v0.3.1) — enablement detection

- Reported: app still shows "Enable in System Settings" after the System Settings switch is on.
  The plist flag can lag / disagree with the live switch, so enablement is now ALSO probed
  behaviourally: `FinderLocation.probeEnabled()` asks FileProvider to list the domain root
  under `~/Library/CloudStorage` (NSFileCoordinator + contentsOfDirectory) — success = enabled,
  `NSFileProviderErrorDomain -2011` = disabled, anything else = inconclusive → plist fallback.
  Polled every 3 s; `refreshDomainStatus()` also triggers an async probe.
- `BHPanShared.domainEnabled(domainIdentifier:plistURL:)` extracted + unit tested (xml/binary/missing).
- 73 tests in 3 suites pass; dist/BHPan-0.3.1.zip built (not launched — GUI test instances
  disturbed the user; do UI checks only with the user's consent or headless).

## 2026-12-23 (v0.3.2) — probe verified headless, probe made authoritative

- Headless hook added: `BHPanApp --probe-domain` (no UI, exits immediately) prints
  `plist=<bool> probe=<bool|nil>` using the production `FinderLocation.probeEnabledBlocking()`
  (same code path as `probeEnabled()`). Live result with the domain enabled:
  `plist=true probe=true` in 0.4 s. A bare (unentitled) CLI binary cannot call
  `getUserVisibleURL` ("Couldn’t communicate with a helper application", 4097) — the probe
  only works inside the app bundle, which is what the app uses.
- Bug found while auditing the probe: if `getUserVisibleURL` itself fails with -2011
  (`domainDisabled`), the old code returned nil and fell back to the (possibly stale) plist.
  Now the URL error is checked for `domainDisabled` and yields `false`.
- Bug found in the 1 s monitor: non-probe ticks re-read the plist and overwrote a
  conclusive `true` probe with a stale `Enabled=false`. Now the probe result
  (`probedEnabled`) is authoritative once conclusive; the plist is only consulted while
  the probe is nil (`BHPanShared.resolvedEnabled(probe:plist:)`, unit tested:
  probe beats disagreeing plist both ways, nil falls back).
- 74 tests in 3 suites pass; dist/BHPan-0.3.2.zip built.
- Not live-verified: the disabled direction (-2011 → false) and the UI flipping without
  restart when the System Settings switch is toggled (needs the running app + user's consent).

## 2026-12-23 (v0.4.0) — rename / move

### API probes (live, BUAA; probes cleaned up via dir/delete)

- Rename: `POST /api/efast/v1/file/rename {"docid", "name", "ondup"}` works for files AND
  directories. `ondup: 1` → 403 `403002039 存在同类型的同名文件名。` on collision;
  `ondup: 2` → auto-rename `name (2).ext`; omitting `ondup` also auto-renames. We send
  `ondup: 1` and let Finder resolve collisions. Response `{name}` or empty.
- Move files: `POST /file/move {"docid", "destparent", "ondup": 1}` → 200 `{docid: <new>}`.
  Move folders: `POST /dir/move {"docid", "destparent", "ondup": 1}` → 200
  `{docid: <new>, isdirexist: false}` (same collision code 403002039 with ondup=1;
  `/file/move` on a directory fails 403002015 / 404002006). `ondup: 2` auto-renames.
- **docids are path-based**: rename keeps the docid; a move changes the prefix
  (`gns://lib/probe/OBJ` → `gns://lib/probe/dirB/OBJ`) while the trailing object leaf
  stays. Descendant docids of a moved folder change prefix too (verified: nested dir and
  its file listed under the new prefix, and rename via the new docid works). The old
  docid returns 404002006 after the move.
- `bhpan mv` live round trip (debug CLI, session refreshed via the coordinated store):
  create `_bhpan_mv_probe/{dirA,dirB}` + upload file → rename file → move file into dirB
  → move+rename dirA into dirB/dirA2 → collision attempt prints
  `错误: 存在同类型的同名文件名。` → recursive delete cleanup. (Added
  `APIError.errorDescription` so server messages survive the `Error` catch.)
- Implementation: `RemoteAPI.rename/move`; `FinderItemRecord.docid` + stable identifier
  from the docid leaf (`gns:<leaf>`), so Finder keeps the item identity across moves;
  legacy cache entries (id = full docid, no `docid`) decode with `docid = id` and stay
  addressable by leaf lookup; folder move rewrites cached descendant docids;
  `modifyItem` returns no still-pending fields on success and maps 403002039 to
  `NSFileProviderError.filenameCollision`.
- 76 tests in 3 suites pass; `dist/BHPan-0.4.0.zip` built.
- Not live-verified: rename/move driven from Finder (needs the running app + user's
  consent); CLI/API path, unit logic and cache migration are verified.

## 2026-12-23 (v0.5.0) — shared links (subscriptions)

### API probes (live, BUAA; all probe links deleted and probe folders removed)

- Link URL `https://bhpan.buaa.edu.cn/link/<ID>`. Public metadata (no auth):
  `GET /api/shared-link/v1/links/<ID>` → `{id, title, expires_at, password_required,
  verify_mobile, type, item:{belongs_to,type}}`; bogus/revoked → 400 `400007001`.
  `expires_at` "1970-01-01T08:00:00+08:00" = never.
- Open link: `GET /link/<ID>` → 302 with `Set-Cookie: link_token:<ID>=ory_at_…` (Bearer
  token, ~1 h anchor) to `/anyshare/link/<ID>?...&password_required=false&item_type=…`.
  With `Authorization: Bearer <token>`: `GET /entry-item` returns the shared entries (for
  the sample link: one folder "…\Computer Science Group Project Submission", docid
  `gns://9192…/911B6B7E…`); `POST /dir/list {docid}` lists it and nested subfolders;
  `POST /file/osdownload` returns a working signed URL (downloaded 187 MB Ore_miner.zip,
  PK zip).
- Password-protected link: `GET /link/<ID>` → 200 HTML form (`<form action="/link"
  method="POST">`, hidden inputs `id, type, password_required, verify_mobile, title,
  expires_at, item_type, belongs_to, …` + `password`). `POST /link` form-encoded with all
  hidden fields + password → 302 + `link_token:<ID>` (and `linkConfig`); wrong code → 201
  HTML, no cookie. Bearer access then works. `verify_mobile` links (SMS) not supported —
  detected via metadata and rejected.
- Created test links via owner API `POST /api/shared-link/v1/document/anonymous {item:
  {id, type, allow:[display,preview,download]}, title, expires_at, password, verify_mobile,
  limited_times}` (201 `{id}`); deleted with `DELETE /shared-link/v1/document/anonymous/
  <id>` (204). Links disappear when their target folder is deleted (400007001 afterwards).
- URLSession notes: ephemeral config gives an isolated readable `httpCookieStorage`;
  `data(for:delegate:)` with a `willPerformHTTPRedirection` delegate returning nil stops
  the 302 and exposes the `Set-Cookie` cookies. URLSession stores the `link_token` cookie.
- `bhpan link` live: sample link prints title + 11 zips; single-file download also tested
  with a temp link (2400 bytes, byte-identical); bogus id → `链接不存在
  或已失效`; temp password link: no code → `该链接需要提取码`, wrong → `提取码不正确`,
  right → lists entries.
- Implementation: `ShareLinks.swift` (ShareLink, ShareLinkInfo, ShareLinkError,
  ShareLinkStore links.json 0600, ShareLinkClient actor with token cache + 401 refresh +
  form parsing/encoding + entry/listDir/osdownload), `linksFile` in BHPanPaths,
  namespaced ids `link:<link-id>:<leaf>` / `link-sub:<id>` / virtual `links`,
  `FinderItemRecord.readOnly`, extension routing (root `共享链接` only when ≥1 link,
  subscription folder flattens a single shared folder, read-only capabilities, write
  guards, root change enumeration via cache), AppModel + Settings section, CLI `link`.
- 82 tests in 4 suites pass; dist/BHPan-0.5.0.zip built.
- Follow-up fix: the app is an accessory (no main menu), so ⌘C/⌘X/⌘V/⌘A/⌘Z never
  reached SwiftUI text fields; `AppDelegate.makeMainMenu()` now installs a minimal
  app + Edit menu at launch. `BHPanApp --probe-menu` prints
  `Edit Undo[z] Redo[z] Cut[x] Copy[c] Paste[v] Select All[a]`.
- Not live-verified: Finder enumeration/download of 共享链接 and the Settings UI (needs
  the running app + user's consent).
- Follow-up diagnosis (user: link added, no 共享链接 folder in Finder): the extension's
  `currentSyncAnchor` returned a constant `"1"` while `enumerateChanges` returned
  `"1:<epoch>"`, so FileProvider's daemon never saw the anchor advance after
  `signalEnumerator` and never asked for changes; root items stayed cached from before.
  Fix: `currentSyncAnchor` now returns the time-based anchor (`BHPanEnumerator.anchorNow()`)
  and `changes(of:)` diffs fresh children against the cached ones (only changed/deleted
  ids reported). Also confirmed from daemon logs: `signalEnumerator` while the container
  has no active enumerator is queued ("not launching it"), so the fix relies on the
  anchor mismatch to trigger change enumeration when the location is opened. Extension
  debug logging now covers enumerate errors; `BHPanApp --probe-root` headless hook prints
  the visible root entries. 82 tests green, zip rebuilt.
  - Second diagnosis (still missing): the daemon logs `signalled for item at … without
  active enumerators, not launching it` for `.rootContainer` — a root signal is dropped
  when Finder isn't holding an extension-backed enumerator for root (root is served from
  the FPFS snapshot). Signalling `.workingSet` does create an active enumerator and calls
  our `enumerateChanges(workingSet)` (confirmed in fp-debug.log). Fix: `children(of:
  workingSet)` now also returns the `links` root record when ≥1 subscription exists; a
  matching `didDeleteItems(["links"])` is sent from `changes(workingSet)` when the last
  link is removed (tracked via the cached record). That propagates `共享链接` into the
  root FPFS snapshot.
  - Verified end-to-end headlessly with signed-app hooks (`--probe-list <path>`:
  NSFileCoordinator list / Data read): root shows `共享链接` → `本科毕设` → 8 entries;
  deeper folders (`开题答辩`, `组会纪要`) enumerate files; reading
  `组会纪要/1218纪要.docx` through FileProvider materialised 15,485 bytes (PK/docx)
  and logged the download in `activity.json`. `--probe-signal` signals root+workingSet
  and `--probe-root` lists the visible root. Extension debug logging: bounded 500 KB,
  errors only.

## v0.6.0 — ten UX features (2026-12-23)

- **Own share links**: Core `OwnedShareLink`/`OwnedLinkStore` (`owned-links.json` 0600),
  `BHPanClient.itemShareLinks/createShareLink/revokeShareLink` (root API
  `/api/shared-link/v1/...`); Settings 「我的分享链接」 (path/title/expiry/code, copy,
  revoke); CLI `bhpan share [path|ls|rm]`. Live-verified: created a link to a temp
  folder, `share ls` listed it, `share rm` revoked it, server list empty; local record
  removed.
- **Save link to my drive**: Core `ShareLinkImporter` (anon list/download → signed-in
  upload, unique folder name, recreates subfolders). Settings subscription row button;
  CLI `bhpan link <url> --save <remote path>`. Live-verified on a nested temp folder:
  `imported: [('sub', -1), ('top.txt', 8)]`, sub `[('inner.txt', 10)]`, cleanup 200.
- **Search**: `BHPanClient.search` (`POST /api/ecosearch/v1/file-search`, fields are
  heterogeneous: `title`/`doc_type` are arrays — parsed with JSONSerialization), menu-bar
  Search window (opens result web URL), CLI `bhpan search [--json] [--rows]`. Live:
  `bhpan search Project --rows 3` printed 3 indexed hits; JSON includes webURL.
- **Conflict detection**: Core `RemoteAPI.uploadResolvingConflict` compares parent
  listing rev with cached rev; on mismatch uploads `name (conflict YYYY-MM-DD HH.mm.ss).ext`
  instead of overwriting. Extension modify uses it. Unit-tested both branches with
  FakeRemoteAPI (2 new tests). Live Finder write verification blocked headlessly: the
  daemon did not hold an active enumerator after extension restart, so a fresh remote
  temp folder never reached FPFS (probe-list returned Code 260); logic covered by tests.
- **Version history**: `BHPanClient.revisions/restoreRevision` (`file/revisions`,
  `file/restorerevision`); CLI `bhpan revisions`, `bhpan restore`. Live: revisions listed
  latest rev; restore succeeded earlier (probe_features2: restored 028B…, new rev
  C71E…). Note: fresh test files often return only the current revision (server
  retention/timing); documented as limitation.
- **Pins + clear cache**: `PinStore` (`pins.json`), Finder actions pin/unpin (+ subtree
  download), Settings pins list + 「清理已下载缓存」 evicting non-pinned non-link cached
  files; CLI `bhpan pins [rm]`. Pins survive cleanup via docid prefix matching (tested).
- **Transfer centre**: `TransferRecord.itemIdentifier` (optional, backward compatible),
  extension records identifier for fetch/upload; app posts macOS notifications for long
  (≥3 s or ≥4 MB) or failed transfers (permission requested lazily), retry button for
  failed downloads in Settings, menu-bar icon switches to download/upload arrows with
  count tooltip. In-flight cancellation is not possible through FileProvider; documented.
- **Favourites**: `FavoriteStore` (`favorites.json`), Finder actions add/remove, menu-bar
  quick list (top of menu, click reveals in Finder via `getUserVisibleURL` fallback web),
  Settings section, CLI `bhpan fav [add|rm|ls]`. CLI add/ls/rm live-verified.
- **Web/copy custom actions**: `WebURL` (portal `/anyshare/<lang>/dir/<docid>` dirs,
  `?sel=` files; share-link items use `/link/<id>`), extension actions openWeb/copyLink
  enqueue `ActionRequest` into `action-queue.json`; app drains each second with
  `NSWorkspace`/`NSPasteboard` (extension stays AppKit-free per verify.sh). CLI
  `bhpan url [--open]`; `fileproviderctl evaluate` parsed all 8 action rules (new ones
  evaluated NO on cached old item metadata; they activate once Finder re-enumerates the
  folder and refreshes `userInfo`).
- **Chunked + folder uploads**: `BHPanClient.uploadChunked` for >8 MB
  (`osinitmultiupload` → 4 MB `osuploadpart` signed PUTs with ETag, retries →
  `oscompleteupload` multipart XML + JSON authrequest → `osendupload`); CLI `upload`
  handles directories (`BHPanClient.uploadDirectory`), menu-bar 「上传文件夹…」 (personal
  library). Live-verified 9 MB+ random file: remote size match and SHA-256 roundtrip
  match; folder upload recreated nested tree; import/link tests exercised nested uploads.
- Infra: `BHPanApp --probe-write <path> <text>` (coordinated write, used for conflict
  attempt), `--probe-signal [itemId]` optional container signal. 90 tests in 5 suites
  pass; `scripts/build_app.sh` VERSION 0.6.0; 8 FileProvider actions plist-validated.

## v0.6.1 — transfer cancel + refresh visibility (2026-12-23)

- Transfer cancellation: `CancelRequestStore` (`cancel-requests.json` 0600, flock) and
  `TransferRecord.cancelled` / `ActivityStore.end(cancelled:)`; `CancellableOperation`
  polls `isCancelled` every 250 ms and normalises URLSession cancellation to
  `CancellationError`. `BHPanClient.uploadCancellable/downloadCancellable` (chunked upload
  checks between/inside parts) and `ShareLinkClient.downloadCancellable`; extension
  `fetch`/`fetchLinkContent`/`create`/`modify` abort with `NSUserCancelledError`,
  mark the activity record `ok=false, cancelled=true`, clear the request, remove the
  temp file.
- Live-verified end-to-end: started a FileProvider read of the existing 170 MB dataless
  `73246201-安泰-传感器.zip` via `--probe-list`, wrote an app-style cancel request for
  the active transfer id → probe exited in 0.15 s with
  `coord error: The operation was cancelled.`, recent record has `cancelled=True`,
  `cancel-requests.json` cleared to `{"ids":[]}`, `fileproviderctl evaluate` still
  `isDownloaded = 0`. The daemon retried the cancelled fetch twice (new transfer ids),
  both cancelled, then stopped — documented as a limitation.
- Settings activity list: Cancel / 取消中… on active rows, cancelled recents in orange
  with 已取消, Retry hidden for cancelled, notifications skip cancelled transfers.
- Refresh: `FPAction.refresh` (`com.anthonyrm.bhpan.action.refresh`, `userInfo.canRefresh`)
  resolves the item's folder/parent and signals folder + parent + workingSet (+ root for
  categories); menu-bar Refresh Finder / 刷新 now also signals enabled libraries,
  categories and 共享链接; link import and folder upload signal the personal library.
- 94 tests in 5 suites (added CancelRequestStore, cancelled activity, CancellableOperation,
  conflict-decision and legacy decode checks); Info.plist now has 9 actions
  (plutil-validated).

## v0.7.0 — system search + link editing (2026-12-23)

- Link editing: server probe confirmed `PUT /api/shared-link/v1/document/anonymous/{id}`
  with `{item:{allow}, title, expires_at, password, verify_mobile:false, limited_times:-1}`
  returns 204; listing returns `title`, `expires_at`, `password`, `accessed_times`,
  `limited_times`. `BHPanClient.updateShareLink`, `OwnedShareLink.accessedTimes/limitedTimes`,
  Settings inline edit (title/expiry/code) + access counts (`refreshOwnLinks`), CLI
  `bhpan share edit <id|url> [--title] [--expires YYYY-MM-DD|never] [--password|--clear-password]`
  and visit column in `bhpan share`.
- Live-verified CLI edit round trip on a temp folder: create → `share edit` title/expiry/
  password → server listing `('cli edited','2030-01-01T23:59:59+08:00','4321',0)` →
  `--clear-password --expires never` → `('cli edited','1970-01-01T08:00:00+08:00','',0)` →
  revoke; local `owned-links.json` empty; temp folder removed.
- System search: extension conforms `NSFileProviderSearching` (@available macOS 26) with
  `BHPanSearchEnumerator` → `searchRecords` (ecosearch hits cached in metadata index with
  stable ids and parent fallback so `item(for:)`/`fetchContents` work); `FinderLocation.domain`
  sets `supportsStringSearchRequest`; `addIfNeeded()` updates an existing domain in place
  via `addDomain` (file-exists error ignored). `--probe-search` live-verified against the
  user's real domain: `addIfNeeded added=false`, `domain supportsStringSearchRequest=true`
  (no domain reset, Finder enablement preserved). Swift API names discovered:
  observer `didEnumerate(_:)`, finish via `finishEnumerating(upTo:)`/`finishEnumeratingWithError`.
  Full Spotlight/Finder UI query not headlessly verifiable (needs the system search UI).
- 94 tests in 5 suites (owned-link access count persistence added); build 0.7.0.

## v0.7.1 — version history window from Finder (2026-12-23)

- New Finder action `com.anthonyrm.bhpan.action.versions` (ACTION_VERSIONS 版本历史 /
  Version History), activation via `userInfo.canVersions` (files only, non-link, non-empty
  docid). `performAction` checks the same guard and enqueues `ActionRequest(kind: .versions,
  payload: itemIdentifier)` in `action-queue.json`.
- App: `AppModel.drainPendingActions` routes `.versions` to `onVersionsRequested`;
  `AppDelegate.showVersions` opens a resizable window with `VersionsView`/`RevisionsModel`
  (resolves the record from `metadata.json`, lists `BHPanClient.revisions`, Restore calls
  `restoreRevision` then reloads + signals the item; progress/error message inline).
- Info.plist now has 10 actions, plutil-validated; 94 tests in 5 suites; build 0.7.1.
  UI window itself not opened headlessly (user consent rule); API path already live-verified
  via CLI restore earlier.

## v0.7.2 — 共享文档库 was empty by default (2026-12-23)

- Root cause: `config.enabledLibraryIds` defaulted to the personal library only, and the
  extension's `libraries(in:)` filtered every category by that list, so 共享文档库 /
  部门文档库 / 自定义文档库 enumerated as [] despite the API returning 38 / 2 / 10
  libraries (`shared_user_doc_lib`, `department_doc_lib`, `custom_doc_lib`).
- Fix: new `AppConfig.libraryFilterExplicit` (default false, decoded from old files as
  false) = "show every library"; the extension ignores `enabledLibraryIds` until the user
  actually toggles a library in Settings/onboarding (`setLibrary` snapshots all ids into
  an explicit filter and sets the flag). `refreshLibraries()` reflects the effective set;
  mirror sync still targets personal libraries unless the filter is explicit.
- Live-verified after rebuilding and signalling `cat:shared_user_doc_lib`:
  `--probe-list 共享文档库` → 38 libraries (0_MAC版…, Adrien Sirieys_79043, 吴子墉_20241067, …),
  `自定义文档库` → 10, `部门文档库` → 2; entering `0_MAC版M1芯片安装包及说明` → 3 entries.
- 95 tests in 5 suites (added AppConfig explicit-filter round trip and legacy default
  false check); build 0.7.2.

## v0.7.3 — removed the Libraries picker (2026-12-23)

- Removed the Settings → 文档库 checkbox list and the onboarding "which libraries"
  step (sign-in now goes straight to the Finder-enable step). `AppConfig` dropped
  `enabledLibraryIds` and `libraryFilterExplicit` (old config keys are ignored on decode);
  the extension always enumerates every library, and `--probe-list` re-verified
  共享文档库 38 / 自定义 10 / 部门 2 after rebuilding.
- Mirror sync (`runSyncCycle` / `bhpan sync`) and `bhpan status` no longer depend on a
  library filter: sync targets the personal library by default (CLI `--root/--dest`
  still overrides). 94 tests in 5 suites; build 0.7.3.

## v0.7.4 — server timestamps (2026-12-23)

- Root cause: `NSFileProviderItem.creationDate` was not implemented, so Finder showed the
  local enrollment date as "Date Created"; library folders (我的文档库/共享文档库/…) were
  synthesized with `modified: 0` / no date despite `/entry-doc-lib` returning
  `created_at`/`modified_at` ISO strings.
- Fix: `DirEntry.created` parsed from efast `create_time` (micros), `Library.created/
  modified` from `created_at`/`modified_at`, `FinderItemRecord.created` persisted with
  legacy cache default 0, `BHPanItem.creationDate` returns `record.createdDate` (search
  results too), and `itemVersion.metadataVersion` now includes modified/created so Finder
  refreshes date changes. Share-link entries carry `created` when the link listing
  provides `create_time`.
- Live-verified: after signalling `cat:shared_user_doc_lib`, metadata cache library records
  now have real timestamps (张洋_07354 created 1567762803 / modified 1797855020, etc.); the
  API sample confirmed dirs/files `create_time` micros and libraries ISO dates. Modified
  date for existing file was already exact (`stat` m=Oct 20 22:12:34 2026). 95 tests in
  5 suites; build 0.7.4. Note: Finder's "Date Added" is local enrollment time by design;
  file-level created dates propagate on the next folder enumeration (refresh/reopen).

## v0.7.5 — app/FileProvider location icon (2026-12-23)

- Added a generated 1024 px icon (blue gradient rounded square + white cloud) built by
  `scripts/make_icon.swift` into `Resources/AppIcon.icns` (iconset via sips/iconutil).
  `build_app.sh` copies it into `BHPan.app/Contents/Resources` and the appex Resources and
  adds `CFBundleIconFile=AppIcon` to both Info.plists. Finder's Locations/sidebar entry
  for a FileProvider domain uses the containing app's bundle icon (NSFileProviderDomain
  has no icon API in the SDK); verification: icns present in both bundles, plists report
  `CFBundleIconFile`, strict codesign passes, 95 tests in 5 suites. Visual Finder refresh
  not checked headlessly; restarting the app / Finder picks it up.

## v0.7.6 — BUAA emblem app icon (2026-12-23)

- Replaced the cloud glyph icon with the official Beihang University circular emblem
  (blue-on-transparent 1024 px, Resources/BUAALogo.png) on a white disc over a blue
  rounded-square tile; generated via `swift scripts/make_icon.swift <out.png>
  Resources/BUAALogo.png` + sips/iconutil into Resources/AppIcon.icns (666K).
  Visual check: centered, unclipped; fine calligraphy unreadable at 16 px but the
  blue tile / white disc / emblem silhouette remains recognisable.
- App + appex rebuilt with CFBundleIconFile=AppIcon; 95 tests in 5 suites. Finder icon
  cache: relaunch/restart Finder to see the new emblem.

## v0.7.7 — BUAA emblem as Finder sidebar symbol (2026-12-23)

- Root cause: Finder sidebar/Locations icon for a FileProvider domain is NOT the host
  app icon; it comes from `CFBundleIcons > CFBundlePrimaryIcon > CFBundleSymbolName` in
  the **File Provider extension** Info.plist (Apple: "Setting the Finder Sidebar Icon").
  We had no such key, hence the generic folder glyph.
- Built a custom SF Symbol `custom.bhpan` from `Resources/BUAALogo.svg` (vector official
  emblem): `scripts/make_symbol_template.py` converts its 60 paths (M/c/l/m/z) into a
  Template v.7.0 SVG (three weight columns + guides); `scripts/make_symbol_car.m` drives
  macOS's CoreThemeDefinition asset-catalog engine directly (no Xcode/actool) to produce
  `Resources/BHPanSymbol.car`; `scripts/make_symbol.sh` wraps both. Appex Info.plist now
  has `CFBundleIcons.CFBundlePrimaryIcon.CFBundleSymbolName = custom.bhpan`, and
  `Assets.car` is copied into the appex Resources.
- Verified: engine validation accepted the template; `Bundle(path: appex).image(forResource:
  "custom.bhpan")` returns a 15×14 template image; rendered preview shows the circular
  emblem (double ring, Chinese/English lettering, 1952). 95 tests in 5 suites; build 0.7.7.
  Finder sidebar may cache icons: restart Finder (Option-click → Relaunch) or re-enable
  the extension to refresh.

## v0.7.8 — bolder emblem outer ring for sidebar symbol (2026-12-23)

- The emblem's outer ring in the vector source is only ~2.3 units thick on a 558
  viewBox (≈0.06 px at Finder's ~14 px symbol size), practically invisible.
  `make_symbol_template.py` now shrinks the inner contour of path 0 (the outer ring)
  around the emblem centre by `OUTER_RING_SHRINK = 0.86`, making the border ~42 units
  (~7.5% of diameter, ≈1 px at 14 px display) while leaving the emblem diameter and
  inner ring untouched. Regenerated BHPanSymbol.car; 32 px render verified to show a
  continuous, clearly visible dark outer ring. 95 tests in 5 suites; build 0.7.8.

## v0.7.9 — simple 北航 wordmark icon (2026-12-23)

- Dropped the official BUAA emblem art and generated scripts from the repo (no claim of
  official branding). App icon is now a blue gradient rounded square with bold white 北航
  (PingFang SC Semibold, CoreText-centered, scripts/make_icon.swift). Finder sidebar
  symbol `custom.bhpan` is the same 北航 wordmark outlined with CoreText into a Template
  v.7.0 SVG (scripts/make_wordmark_template.swift), compiled through the same
  CoreThemeDefinition car tool (scripts/make_symbol.sh). Removed make_symbol_template.py,
  Resources/BUAALogo.{png,svg}. Preview `dist/icon-preview.png` (app icon + 16–64 px
  symbol sizes) opened for the user. 95 tests in 5 suites; build 0.7.9.

## v0.10.0 — Liquid Glass UI/UX redesign (2026-12-23)

- Added `NativeControls.swift` (guard-wrapped `.glass`/`.glassEffect` controls with
  material/bordered fallback so older SDKs/CI still compile) and `Theme.swift`
  (blue gradient backdrop, icon tiles, page headers, quota bar, stat tiles, status/empty/
  loading views). All windows use hidden transparent titlebar + full-size content +
  background drag (`AppDelegate.makeWindow`).
- Settings rewritten as a sidebar dashboard (`SettingsSection`: overview, transfers,
  sharing, offline, advanced): account quota bar, Finder status, storage tiles, transfer
  rows, sharing panels (`SharingPanels.swift`), offline/favorites lists, mirror/language/
  about cards. Onboarding got progress dots, hero card, numbered steps, error/success
  status lines, Back from login; Share/Search/Versions restyled with centered state cards,
  copy confirmation, clear button, icons and return-key submits. Menu bar items got SF
  Symbols, Settings ⌘,.
- Fixed pre-existing double-escaped notification title interpolations in
  `AppModel.postTransferNotification` (previously literal `\(noun)`).
- Headless check: `BHPAN_HOME=<tmp> .build/debug/BHPanApp --probe-ui` evaluated all
  screens (settings 5 tabs, onboarding 4 states, search 2, share 3, versions 2) without
  ordering a window: exit 0, 10–34 subviews each. `./scripts/verify.sh` 98 tests green;
  `./scripts/build_app.sh` built 0.10.0 (arm64+x86_64). Live visual check not performed
  (needs user consent; `--probe-ui` is the standalone check).

## v0.9.3 — show and edit permissions on shared links (2026-12-23)

- `OwnedShareLink` stores `allow` parsed from the server list (`link_configs.allow`),
  with `allowsPreview/allowsDownload/allowsUpload` helpers (upload = `create` + `modify`);
  Settings share table now has a 权限 / Permissions column (预览 · 下载 · 上传 or 仅查看)
  and the inline editor has Preview/Download/Upload toggles for folders; Save sends them
  via `updateShareLink` (`item.allow`) and updates the local record.
- Live verified: temp file share created with preview+download → PUT changed allow to
  download only → own list reflected `["display","download"]` → link deleted and file
  removed. 98 tests; build 0.9.3.

## v0.9.2 — native app labels in share dialog (2026-12-23)

- Share dialog labels now reuse the native app wording: 到期 / Expires, 提取码（可选） /
  Code (optional), 权限 / Permissions, 访问次数 / Visits, 限制访问次数 / Limit visits,
  and 创建 / Create. 98 tests; build 0.9.2.

## v0.9.1 — upload permission for folder shares (2026-12-23)

- The web share form's Upload permission maps to allow entries `create` + `modify`
  (plus `display`), not `upload` (API rejects `upload` with 400 invalid item perms).
  Added `allowUpload` to `ShareModel`, a 上传 / Upload toggle shown for folders, at least
  one access option required; verified API accepts `["display","preview","download","create","modify"]`
  on a temporary folder share (201, delete 204, probe folder cleaned up). 98 tests; build 0.9.1.

## v0.9.0 — share directly from Finder (2026-12-23)

- New Finder custom action **分享… / Share…** (`com.anthonyrm.bhpan.action.share`,
  `canShare` for files/folders/libraries) enqueues `ActionRequest(.share)` with the item
  identifier; the app opens a small SwiftUI window (`ShareView`/`ShareModel`) with the web
  dialog's options: title (defaults to item name, ≤256 chars), expiry (永久 / 7 天 / 30 天 /
  自定义 date), extraction code + 随机 generator, preview/download permissions, optional
  visit limit. `BHPanClient.createShareLink` now accepts `allow` and `limitedTimes`.
  On success the link is saved to `owned-links.json`, AppModel refreshes its list, and the
  window shows the URL with Copy Link / Open in Web / Done.
- Live API probe with a temporary file/7-day expiry/code/restricted-allow/visit limit
  returned 201, `/links/<id>` showed password_required=true and verify_mobile=false,
  DELETE returned 204; probe file and link cleaned up. 98 tests; build 0.9.0.

## v0.8.2 — share-link revoke feedback + web-style list (2026-12-23)

- Revoke fixes: confirmation alert before deleting, per-row progress, success message
  «已取消分享» and red error text when the API rejects; DELETE 404 is treated as already
  revoked and still removes the local row. Live API round-trip verified via CLI with a
  temporary shared file (create → list → revoke → delete file; cleanup clean).
- 我的分享链接 redesigned to match the web share manager: card with column headers
  (名称 / 标题 / 有效期 / 访问 / actions), folder/file icons, path subtitle, title column,
  lock + 提取码 marker, permanent/expiry/expired status, visit count, icon actions
  (copy, edit, revoke); creation form and inline editor in matching cards; row count
  beside the heading. 97 tests; build 0.8.2.

## v0.8.1 — list all server-side share links (2026-12-23)

- 「我的分享链接」 only showed local `owned-links.json` entries, so links created elsewhere
  (e.g. in the web client) were invisible. Added `BHPanClient.listOwnShareLinks()` —
  paginated `GET /api/doc-share/v1/docs-shared-with-anyone?offset=&limit=100` (found in
  the web client bundle: `entries[].doc.{id,path,type}` + `link_configs[]`) — parsed into
  `OwnedShareLink` (new optional `path`), synced into `owned-links.json` on app bootstrap
  and when Settings opens; Settings has a Refresh button and tooltip showing target path.
- CLI `bhpan share list` prints all active server-side links; live verified against the
  real account (4 links listed). 97 tests in 5 suites; build 0.8.1.

## v0.8.0 — offline mode: persistent downloads and offline picker (2026-12-23)

- `OfflinePolicy` (Core) matches direct file pins and pinned-folder descendants by docid
  prefix. `FinderItemRecord` now stores `offline`/`pinned` (decoded default false), and
  the extension applies current pins in `children(of:)`/`record(for:)` so
  `itemVersion` changes when pin state changes and `enumerateChanges` reports the update.
- `BHPanItem.contentPolicy` returns `.downloadEagerlyAndKeepDownloaded` for offline
  records (OS keeps content on disk and downloads remote updates eagerly) and
  `.downloadLazily` otherwise. Finder actions: pin/unpin signal the item's container(s);
  `canPin`/`canUnpin` are now mutually exclusive via separate ActivationRules
  (`Remove Offline` requires `canUnpin`); `canEvict` is false and evict skips pinned
  content; cache cleanup already skips pinned descendants.
- Menu-bar app: Offline section lists pins (click reveals in Finder), Settings shows
  offline file count / bytes with Show / Remove Offline and a button to open the Finder
  location to choose offline items. App bootstrap/refresh signals pinned containers so
  pre-existing pins get the new content policy. Labels: 离线可用 / 取消离线.
- 96 tests in 5 suites; build 0.8.0. Sidebar note: Finder's **Cloud Storage** checkbox
  (Finder → Settings → Sidebar → Locations) controls all FileProvider locations;
  `defaults write com.apple.finder showcloudservices -bool true` + `killall Finder`
  restored it after the manual removal investigation.

## v0.7.10 — margins around 北航 wordmark (2026-12-23)

- App icon font 370 → 315 px (PingFang SC Semibold) for comfortable side margins.
- Sidebar symbol template scales the wordmark to 0.82 × cap height with sideBearing 12
  and vertical centering; previewed in dist/icon-preview.png. 95 tests; build 0.7.10.
