# NFMRupdates
Updates for the main NFM Rewired mod, does not contain code.

## Releases & CI

This repo holds no game code. Its GitHub Actions workflow
(`.github/workflows/release.yml`) builds the game on every push, and on a
version tag publishes the release here (this is what players download, and
what the game's update check looks at). Every job checks out the private
game repo, [Dozer505/DozerNFMmod](https://github.com/Dozer505/DozerNFMmod),
into `game/` with a PAT secret.

### Required secret (one-time setup)

Add a repository secret named **`NFM_SOURCE_TOKEN`**:

1. GitHub → Settings → Developer settings → Fine-grained tokens → Generate:
   - Owner: Dozer505
   - Repository access: **Only select repositories → DozerNFMmod**
   - Permissions → Repository permissions → **Contents: Read-only**
     (Metadata: Read-only is granted automatically)
   - Expiration: your choice (no expiry is simplest for a personal repo)
2. This repo → Settings → Secrets and variables → Actions → New repository
   secret: name `NFM_SOURCE_TOKEN`, value = the token.

No other secret is needed: publishing to this repo uses the workflow's
built-in `GITHUB_TOKEN`. (If you already have a PAT with Contents: write
here *and* read access to the game repo, storing it as `NFMR_UPDATES_TOKEN`
instead also works — the workflow accepts either secret.)

Without the secret, builds fail fast at the `check-source-token` job.

### Cutting a release

1. In the game repo: optionally write `release-notes/v1.2.3.md`, then
   `git tag v1.2.3 && git push origin v1.2.3`
2. In this repo: `git tag v1.2.3 && git push origin v1.2.3`

Step 2 clones the game at the same tag, builds Windows (jpackage +
installer), Linux (bundled-JRE zip), macOS (native) and Java editions, and
publishes the GitHub Release here with all zips attached.

A hyphen tag (`v1.0.0-test1`) publishes a **pre-release** here instead —
test builds never reach players (the update check follows
`/releases/latest`, which excludes pre-releases).

For one-off builds, use Actions → *Build and release* → Run workflow with
the `game_ref` input (branch/tag/SHA in the game repo).

### Local test with act (WSL Ubuntu, Docker required)

The game checkout needs the PAT, which act can't easily supply for a
private repo. Test from a copy with `game/` pre-seeded from a local clone
and the game-checkout step removed:

```bash
cp -a NFMRupdates ~/nfmrupdates-test
rsync -a --exclude target --exclude dist --exclude .tmp-ci \
  /mnt/w/projects/DozerNFMmod/ ~/nfmrupdates-test/game/
# in ~/nfmrupdates-test/.github/workflows/release.yml, delete the
# "actions/checkout" step that clones the game repo (path: game)
cd ~/nfmrupdates-test
~/bin/act push -j build-java -P ubuntu-latest=ghcr.io/catthehacker/ubuntu:act-latest
~/bin/act push -j build-windows -n   # dry-run only; act can't run non-Linux runners
```

### NativeBass on Apple Silicon

The game repo's `lib/dlls/mac/libNativeBass.jnilib` (2012) contains only
ppc/i386/x86_64 slices, so BASS audio cannot load in arm64 builds. The
BASS core and plugin libraries in the game repo have been updated to
current universal (x86_64 + arm64) builds from un4seen; the remaining
piece is the JNI wrapper, rebuilt from upstream NativeBass 1.1.1 (matching
the game jar's version):

1. Actions → *Build NativeBass macOS library* → Run workflow (or run
   `tools/build-nativebass-mac.sh` on any Mac).
2. Download the `libNativeBass-universal` artifact.
3. Replace `lib/dlls/mac/libNativeBass.jnilib` in the **game repo** and
   commit it there.

Still x86_64-only (no current macOS builds exist upstream): the
`bass_aac/ac3/alac/fx/mpc/spx` plugins and `libjinput-osx.jnilib`
(gamepads). On Apple Silicon those fail to load gracefully (formats
unavailable, no gamepads); everything else audio-related works natively.
