# Handoff — bhpan-for-mac (state at 2026-12-23 ~02:10, v0.5.0)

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
