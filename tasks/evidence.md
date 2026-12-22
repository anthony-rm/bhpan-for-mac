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
