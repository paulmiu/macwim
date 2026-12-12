# Release checklist

## Source and Homebrew

1. Check that the generated project matches project.yml. Test from a clean clone with full Xcode. Run `./script/test.sh`, `./script/build_and_run.sh --build` and `./script/package.sh local`.
2. Inspect every ref and the release diff for personal information. Review commit authors, committers, signatures, tags, screenshots, links and file metadata. Scan the full Git history for secrets. Do not upload a developer's DerivedData, logs, settings, signing keys or local ZIP.
3. Tag the reviewed source commit with a lightweight version tag such as `v1.0.0`. Keep tags immutable. The initial formula uses the version tag because it ships in the same commit. For subsequent releases, update the formula in a separate commit and pin both the tag and exact revision. Test it in a clean tap. Verify that only intended branches and tags are on the remote.
4. The Homebrew formula builds locally. It needs Xcode, but does not depend on a prebuilt download. Use the same repository URL in the README and formula.

## Optional Developer ID release

The local ZIP has an ad hoc signature and is for local use only. A binary release uses a **Developer ID Application** certificate, a trusted timestamp, hardened runtime and Apple notarization. A certificate can identify its holder publicly. Check the name and team information in the signature before distributing it. If that would reveal private information, keep distribution source-only.

Follow [Apple's notarization instructions](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution). Keep credentials in Keychain. Use `xcrun notarytool store-credentials` interactively and export only the Keychain profile name as `MACWIM_NOTARY_PROFILE` and the certificate SHA-1 fingerprint as `MACWIM_DEVELOPER_ID` in the local shell.

Run `./script/package.sh release` from the exact source tag in a clean checkout. This explicitly submits the signed app to Apple. The script checks acceptance, staples the ticket and verifies the archived copy. It does not publish to GitHub. If a check fails, discard the output and investigate before distributing.

Check the final ZIP on a separate Mac. Confirm both license files, Gatekeeper assessment and stapling. Test Accessibility setup, launch at login, hotkeys and Space switching. Attach only the reviewed ZIP and SHA-256 file from `build/release/` to a draft release. Verify the checksum against the downloaded asset. Use CHANGELOG.md as the starting point for the release notes.
