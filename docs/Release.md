# Packaging Rewind

Use macOS 15 or newer with Swift 6, Git and the Apple command-line tools. Start in the checkout. Run `./test.sh`, stage the intended public files, inspect the diff and run `./script/check-public.sh`. Regenerate the four Aurora GIFs with `./script/demo.sh` after building the app. Each uses native views from synthetic projects. Rendering needs an active macOS desktop.

## Local preview

Run `./script/release.sh` to build both architectures, verify signatures and create the app ZIP, DMG and SHA256SUMS in `dist/Release`. Use `--package-only` to reuse a verified universal build. The default uses local ad-hoc signing. A downloaded preview may be blocked by macOS. Build from reviewed source if necessary. Run `./script/portable.sh "/path/to/writable/destination"` separately for a local portable copy. Changing the portable flag requires re-signing.

## Developer ID distribution

On a trusted Mac with a valid Developer ID Application identity, a configured notarytool keychain profile and the corresponding Apple tooling, set `REWIND_SIGN_ID` to the identity and `REWIND_NOTARY_PROFILE` to the profile name. Launch the release script directly from your normal terminal. The script signs a staged copy with the hardened runtime, submits a ZIP for notarization, staples the app, then signs, submits and staples the DMG. Supplying the profile submits artifacts to Apple. Keep credentials outside the checkout. Validate each ticket, assess the app with `spctl --assess --type execute --verbose` and test the downloaded build on a fresh Mac before release.

## GitHub and Homebrew

The tag workflow compares the Git tag to the app version and prepares a **draft** for v1.2.0 and a **draft prerelease** for v1.2.0-rc.1 or v1.2.0-beta.1 with a source ZIP, universal binary ZIP, DMG, Cask and checksums. It has no signing credentials. For Developer ID distribution replace preview assets with reviewed signed artifacts and regenerate the Cask and checksums from the final DMG.

Run `./script/cask.sh owner/repository > dist/Release/rewind-ai.rb` with the actual repository slug. Check the generated URL and checksum against the hosted version tag. Publish the reviewed formula to your own tap only after verifying a real download and installation. No tap is assumed.

Before making the draft public, enable private vulnerability reporting and Discussions in the hosted repository, verify release permissions, inspect ZIP contents and test the guide in both languages. Never include portable vaults, tests with real paths, local hooks or account identifiers.

## Optional website

Open docs/index.html locally to review the bilingual site. Playback is explicit. The four GIFs use synthetic native app views. For a public repository enable GitHub Actions as the Pages source and run the Publish Rewind website workflow manually. The workflow injects the repository link into a separate staging directory. The in-app version checker uses the latest stable release endpoint and will skip draft releases and prereleases.

## Optional signed updates

Default builds contain no Sparkle framework. For a separate standard build, set REWIND_APPCAST to the final HTTPS feed URL and REWIND_UPDATE_KEY to the base64 EdDSA public key. Use REWIND_REPOSITORY for the repository slug. The build script verifies the pinned Sparkle download. Portable builds keep the updater disabled. Keep signing secrets outside Git, app bundles and logs.

Use Sparkle's [publishing guide](https://sparkle-project.org/documentation/) and the matching generate_appcast tool from the pinned distribution. Sign and notarize the app first. Generate an appcast for the final signed archives, mark beta entries with the beta channel, then verify the signatures, feed URLs and release notes. Test stable and beta selection, an interrupted download, an incorrect signature and an actual upgrade on separate machines before enabling a public feed. An ad-hoc link test does not validate delivery.

## Upgrade and rollback

Keep a separate full backup with all recorders closed. On first recorder access to an older vault with recognized history files, the 1.2 writer copies the indexes, objects, settings, sample and recovery data under `.Upgrades/Before-1.2.0-…` in that vault. It checks the copied SQLite databases before marking the writer version. Allow enough space for the copy. A failed check stops startup. This copy excludes live queues, trial and recovered output folders. It survives later redactions.

For rollback, quit all versions, copy the chosen backup folder to an independent writable location, then launch the matching old build with REWIND_HOME set to the restored directory. Verify projects, settings and hooks before recording. The 1.2 recorder rejects a newer writer marker. Older builds cannot enforce that guard. Never open the only live vault in an older build.

## Recovery and release checklist

1. Back up the closed vault. Upgrade an isolated copy, verify the original rows and record a fresh edit. Retain the old app and original vault for rollback.
2. Export a .rewind directory, move the source and vault out of reach, restore into a new directory and compare recovered content. Check that a damaged archive is rejected.
3. Exercise permission prompts on removable media, sleep and remount, long sessions, a physical Intel Mac and a clean macOS 15 install. Run ./script/soak.sh 259200 for the 72-hour check while the host stays awake.
4. Run ./script/demo.sh and ./script/tour.sh --reuse. Review all screenshots for sensitive details. Verify that the published site links to the actual release and that its demo works offline.
5. The tag workflow deliberately stages unnotarized files as a draft. Replace them with audited distribution artifacts and verify the final checksums before making a stable release.

## Preflight

Immediately after release.sh, run `./script/preflight.sh --preview` with the original two-entry manifest. It compares both packages, checks the version, binary slices and signatures, and unmounts the image. Run `./script/preflight.sh --public` before adding source or Cask entries to a distribution manifest. It requires Developer ID, stapled tickets and Gatekeeper acceptance. The draft workflow uses preview mode. The generated Cask installs the command as `rewind-ai`. Confirm the name is available in your tap.

`./script/test-update.sh` obtains the pinned SDK if needed. It builds an isolated copy and verifies a test archive with an ephemeral key, then checks rejection of a modified archive. This test does not publish updates or exercise live delivery.

[Releases](https://github.com/SC123667/rewind-macos/releases) · [Interactive demo](https://sc123667.github.io/rewind-macos/)
