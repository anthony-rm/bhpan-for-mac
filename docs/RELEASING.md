# Releasing

One release process for bhpan-for-mac: verify, build, zip, hash, tag, GitHub release and asset upload.

## Rules

- **SemVer `X.Y.Z`, tags `vX.Y.Z`.**
- **One version source:** `scripts/build_app.sh` has `VERSION="${VERSION:-X.Y.Z}"`, which stamps both `CFBundleShortVersionString` and `CFBundleVersion` in the app and the extension. Bump it there; the tag, release title and asset name follow it. Never type the version anywhere else.
- **Release notes are written before the tag** in `docs/releases/<version>.md` (copy `docs/releases/TEMPLATE.md`): a `# BHPan <version> — <summary>` title line with a short intro, then `## What's new in <version>`.
- **CHANGELOG.md gets a dated entry** for the same version in the release-prep commit.
- **Release from clean, pushed `main`** with no existing tag or release.
- **Never ship secrets or private state:** `session.json`, app state files, `AGENTS.md`, `docs/agents/` and `tasks/` are gitignored; verify with `git ls-files | grep -E 'AGENTS|tasks/|session\.json'` before publishing.

## Steps

1. Bump the version in `scripts/build_app.sh` to `X.Y.Z`.
2. Write `docs/releases/X.Y.Z.md` and add the dated `CHANGELOG.md` section.
3. Run `./scripts/verify.sh`, commit and push to `main`; wait for CI.
4. Preview:

   ```bash
   ./scripts/release.sh X.Y.Z --dry-run
   ```

   Verifies, builds and hashes the asset and prints the composed release notes; no tags or uploads.

5. Publish:

   ```bash
   ./scripts/release.sh X.Y.Z
   ```

   Runs verify, builds the universal app, zips and hashes it, creates and pushes the annotated tag, creates the GitHub release with the standard Download / Install / Build-from-source sections around your notes, and uploads the zip.

6. Confirm the release page and the asset checksum.

## Requirements

- macOS 13+ with the Swift toolchain (Command Line Tools are enough).
- Python 3 (system Python is fine).
- GitHub credentials in the git credential helper (osxkeychain) for the repo owner, with `repo` scope. The script reads them with `git credential fill` and never prints or stores them.

## If a run fails

- Before the tag is pushed (verify, build, dirty tree, version mismatch): fix and run again.
- After the tag is pushed but before the release exists: remove the tag (`git push origin :refs/tags/vX.Y.Z && git tag -d vX.Y.Z`) and run again.
- If the release was created but asset upload failed: upload `dist/BHPan-X.Y.Z.zip` to the release by hand, or delete the release and tag and run the script again.
