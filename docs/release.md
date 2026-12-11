# Release

How a build reaches a user. The local development loop is in [development.md](development.md);
the signing identity itself is in [signing.md](signing.md).

## Packaging a DMG locally

```sh
./Scripts/build-dmg.sh            # -> build/Valcast-<version>.dmg (version from project.yml)
./Scripts/build-dmg.sh 0.1.0      # -> build/Valcast-0.1.0.dmg
```

It builds a Release `Valcast.app` signed with `Valcast Self-Signed` (or `SIGNING_IDENTITY` if set)
and packs it with `Scripts/make-dmg.sh`, which releases use too.

## Releasing from your Mac (one command)

Once your Developer ID certificate, `Valcast Developer ID` provisioning profile, `valcast-notary`
keychain profile, and CloudKit Production schema are in place (see [signing.md](signing.md)), run:

```sh
./Scripts/release.sh 0.1.0          # stable release -> GitHub Releases + RVP97/homebrew-valcast
./Scripts/release.sh 0.1.0 beta     # beta prerelease
./Scripts/release.sh 0.1.0 --skip-publish   # build, sign, notarize & verify locally without uploading
```

`Scripts/release.sh` builds a Release arm64 `Valcast.app`, checks slices and signatures, notarizes
and staples both the DMG and app, zips and signs with the Ed25519 and ML-DSA-65 update keys in macOS
Keychain (`com.rovapin.valcast.update-signing-key` / `…-pq-key`), uploads `Valcast-<version>.dmg`,
`Valcast.dmg` (so `https://valcast.vallepinto.com/download` always resolves to the latest DMG),
`Valcast-<version>.zip`, and `Valcast-<version>.zip.sig` to GitHub Releases on `RVP97/valcast`, and
bumps `RVP97/homebrew-valcast`. A stable release also builds the universal variant the same way and
attaches `Valcast-Universal-<version>.dmg`, `.zip` and `.zip.sig` with `gh release upload` once the
release exists, mirroring the workflow's `universal` job below. `--skip-publish` builds, notarizes and
verifies both variants without uploading either.

The DMG opens as a styled install window: the Applications folder on the left, the app on the right
and an arrow between them. `make-dmg.sh` mounts a writable image, and `Scripts/dmg-layout.swift`
draws the background and writes the volume's `.DS_Store` directly, so packaging never scripts
Finder and runs the same on a headless runner. Finder picks the label colour from the pixels behind
each name, so the light pills under the labels make it draw dark text. The `.DS_Store` bookmark to
the background names the image's own volume, so the layout must happen on the mounted image, not
on the staging folder.

## Signing & Gatekeeper

CI releases are signed with the team's Developer ID, notarized and stapled, so a downloaded DMG
opens without a Gatekeeper warning. Local builds, `build-dmg.sh` included, keep signing with
`Valcast Self-Signed` and are never notarized. Full details in [signing.md](signing.md).

## How the in-app updater consumes a release

Every release publishes three assets from one build: `Valcast-<version>.dmg`, which people download
by hand and which the cask installs, `Valcast-<version>.zip`, which the in-app updater installs, and
`Valcast-<version>.zip.sig`, the zip's signature by the release key. The zip is produced with
`ditto -c -k --keepParent --sequesterRsrc`, the only zip that leaves the code signature verifiable,
which matters because the updater refuses any bundle it cannot prove is ours.

A stable release publishes three more from the `universal` job, `Valcast-Universal-<version>.dmg`,
`.zip` and `.zip.sig`, built from the same commit at the same version and bundle id but with both
slices. They are uploaded _after_ the thin set, which keeps the thin zip first in the asset list so
builds predating architecture-aware selection keep choosing it. `ReleaseFeed` hands an Intel Mac the
zip whose name contains `-Universal-`, and nothing at all when a release lacks one.

Three things a release must keep true, or the updater skips it:

- **It carries a `.zip` asset this Mac can run.** A DMG-only release is not installable and is not
  offered, and an Intel build is offered nothing rather than a thin arm64 zip.
- **The tag parses as `vMAJOR.MINOR.PATCH` or `vMAJOR.MINOR.PATCH-beta.N`,** and agrees with the
  `prerelease` flag. A tag of any other shape is treated as mis-published and skipped.
- **It is not a draft.**

**Every cask declares `auto_updates true`.** That is Homebrew's flag for an app that manages its own
version, and it is what keeps `brew update && brew upgrade` from fighting an app that updated itself:
brew never reports Valcast outdated, never re-downloads it, and never rolls a self-updated copy back.
Removing that line would reintroduce exactly those three problems. See
[features/updates.md](features/updates.md).

## Pull request review

There is no CI workflow and no automated reviewer, so the whole bar in
[testing.md](testing.md#definition-of-done) is run locally before a PR is opened.

## Releasing

`.github/workflows/release.yml` builds and publishes a DMG from GitHub Actions, no local machine
needed. Run it from the **Actions** tab (`Release` → **Run workflow**) and pick:

- **channel**: `beta` or `stable`. Each builds a distinct app (`Valcast Beta.app` / `Valcast.app`)
  with its own bundle id, alongside the local `Valcast Dev.app`. Beta gets an auto-incrementing
  `-beta.N` suffix (`N` = the Actions run number) so re-running never collides; stable ships the
  version as-is.
- **version**: base semver, e.g. `0.2.0`.

Its first step is `Scripts/check-migrations.sh`: a migration that a stable release already shipped
stops the run until it is deleted ([migrations.md](migrations.md)). The check reads tags and history,
so the checkout fetches every commit without blobs.

It builds on an `xcode-27` runner with the newest released Xcode 27 and publishes a GitHub Release
tagged `v<full-version>` with a versioned DMG and zip asset, marked prerelease for beta. On success
it also announces the release on Discord. A stable run also dispatches the Website workflow, because
the site reads the latest version and the [changelog](https://valcast.vallepinto.com/changelog/) from GitHub at
build time.

`xcode-27` can run out of capacity, and GitHub then fails the job after about 15 minutes without
starting it; the `macos-26` image tops out at Xcode 26, and releases are built and tested against the
Xcode 27 SDK, so the workflow stays on `xcode-27`. The Release Retry workflow (free, on Linux) re-runs
a release whose job never started, up to three times, and leaves one that ran and failed alone. When
that is not enough, release from a Mac with `Scripts/release.sh`: it publishes the same assets, bumps
the cask and rebuilds the website, with no runner registered, so nothing outside can reach the Mac. A
run that starts later fails at `gh release create`, because the tag already exists, so it cannot
replace the published assets or bump the cask.

A stable run then fans out to a second job, `universal`, which rebuilds the same commit with
`ARCHS="arm64 x86_64"` and attaches `Valcast-Universal-<version>.dmg`, `.zip` and `.zip.sig` to the
release the first job created with `gh release upload`, never `--clobber`, so it cannot replace the
thin assets. No cask installs it; Homebrew users get the arm64 DMG. macOS 26 is the last release that
boots on Intel, and those Macs need both slices. Both jobs, and both builds in `Scripts/release.sh`,
pin `ARCHS` explicitly and run `Scripts/check-archs.sh`, which asserts the exact slice set, and a
`minos` equal to `LSMinimumSystemVersion`, on _every_ Mach-O in the bundle (the app,
`ClipboardTextHelper`, `FileIndexHelper`, `KeepAwakeHelper` and `Valcast Dictation`): trusting
`ARCHS_STANDARD` is what shipped a thin arm64 build to Intel users once already, and it also keeps
the Apple silicon download from silently gaining a slice it never needs. A thin helper inside a
universal app is the quiet form of the same bug: the app boots on Intel and only clipboard OCR or
dictation stops working.

Both jobs run in the `release` environment, which holds the signing and notary secrets and deploys
from `main` only ([signing.md](signing.md#2-the-release-secrets)). After `verify-signature.sh`,
`Scripts/package-release.sh` packs and signs the DMG, submits it once with `notarytool --wait`, and
staples the ticket to the DMG and to the app before zipping it, so the updater's zip is stapled too.
Any status but `Accepted` prints Apple's log and stops the run before anything is published.
`Scripts/sign-update.swift` then signs the zip, and fails the run if the built app trusts a different
update key. `Scripts/check-update-path.sh` runs just before notarizing, and fails the run unless the
last release on the channel would install this build ([signing.md](signing.md#update-trust)).

Before building, the job installs the channel's profile from `Config/Profiles/` and runs
`Scripts/check-cloudkit-schema.sh`, which stops the run unless the channel's container has every
field of `Config/CloudKit/schema.ckdb` in Production. A Developer ID build reaches only Production,
where a missing field fails every save. `cktool` can't write Production, so a schema change ships in
two steps before the release: `./Scripts/deploy-cloudkit-schema.sh iCloud.<bundle id>` imports it
into Development, then **Deploy Schema Changes** in the CloudKit Console takes it to Production
([icloud-sync.md](features/icloud-sync.md#cloudkit)).

Channel builds override `VALCAST_BUNDLE_IDENTIFIER`, not the target-wide `PRODUCT_BUNDLE_IDENTIFIER`.
The Dictation helper derives its own identifier with a `.dictation` suffix; signature verification
checks that its bundle and signing identifiers agree and remain distinct from the main app.

### Release notes

`Scripts/release-notes.sh` composes the release body, and CI runs it just before `gh release create`.
It is safe to run by hand against any tag; it only reads:

```sh
CHANNEL=beta TAG=v0.9.13-beta.61 ./Scripts/release-notes.sh /tmp/body.md /tmp/discord.md
```

The changelog itself comes from GitHub's own release-notes API, which lists every merged PR with its
author and number, so contributors are credited without anyone maintaining a `CHANGELOG.md`, and
without Conventional Commits. **Nothing is ever committed to this repo**: the tag is created
server-side by `gh release create`, and no release, bot or version-bump commit exists.

Two details the script exists for:

- **The previous tag is picked per channel.** Beta and stable tags interleave on `main` (the same
  commit can carry both), so "the previous release" is only ever right within one channel. A stable
  release therefore spans every beta since the last stable.
- **The body is split by `<!-- valcast:install -->`.** Everything above it is the changelog;
  everything below is the install text, which only a download page needs. The website's changelog
  cuts at that marker in `website/src/lib/changelog.ts`. Full PR URLs are shortened to `#304`, which
  still autolinks on the web.

The Discord announcement carries the same changelog, truncated to fit Discord's component limit, and
pings `@everyone`.

### Homebrew casks

Valcast ships from the [`RVP97/homebrew-valcast`](https://github.com/RVP97/homebrew-valcast) tap:

```sh
brew install --cask rvp97/valcast/valcast
brew install --cask rvp97/valcast/valcast@beta
```

Both `Scripts/release.sh` and `.github/workflows/release.yml` automatically update the matching cask's
`version` and `sha256` and push to `RVP97/homebrew-valcast`. In CI, that step requires a
`HOMEBREW_TAP_TOKEN` secret (a fine-grained PAT with **Contents: read/write** on
`RVP97/homebrew-valcast`); without it, the workflow logs a warning and still publishes the GitHub
Release. The `sed` is anchored to `^  version` / `^  sha256`, so each cask's two-space indent on
those lines is load-bearing.
