# Release Air for macOS

Routine branch pushes and pull requests use local checks. Only a new
annotated stable tag can start a release. The release workflow runs its own
dependency checks before it builds the app. GitHub serializes releases to keep two
publishers from changing the latest version at the same time.

## Prepare the release

Use the canonical `acg-box/air` repository. Keep the Apple organization
secrets available to Air. The signing step uses
`ACG_MACOS_DEVELOPER_ID_APPLICATION_P12_BASE64` and
`ACG_MACOS_DEVELOPER_ID_APPLICATION_P12_PASSWORD`. The notarization step
uses `ACG_MACOS_NOTARY_API_KEY_ID`, `ACG_MACOS_NOTARY_API_ISSUER_ID` and
`ACG_MACOS_NOTARY_API_PRIVATE_KEY_P8`. Keep these credentials out of
the publisher. The GitHub `release` environment allows only tags that
match `v[0-9]*.[0-9]*.[0-9]*`. The source check enforces the exact
version format. Publication is automatic after the checks pass.

1. Update the version in `Cargo.toml`, the `air-core` entry in
   `Cargo.lock`, and `CFBundleShortVersionString` in
   `apps/mac/Resources/Info.plist`. Increase `CFBundleVersion`.
2. Run the [local checks](../README.md#development) and
   `python3 -B -m unittest discover -s scripts/release`. Review the
   changes and merge them into `main`.
3. Check out the approved commit. Use Python 3.11 or later and the
   authenticated GitHub CLI for the preflight. Set `version` to the
   approved version without a leading `v`. Use three decimal components
   without leading zeros or suffixes. The version must exceed all
   existing stable tags and public stable releases.

```sh
tag="v${version:?Set the approved version}"
git tag -a "$tag" -m "Release Air $version"
python3 -B scripts/release/release.py --preflight "$tag"
```

After preflight succeeds, push only the approved tag with
`git push origin "refs/tags/$tag"`. Never move a published tag.
The workflow checks the tag object, commit, main ancestry and versions.
It tests and builds Air before it passes credentials to the packaging
steps. The Developer ID identity must belong to team `4N949UKQ55`.

## Verify the download

The Mac runner submits a separate ZIP to Apple. After acceptance it
staples the ticket to the app and checks the extracted public archive
with Gatekeeper. The Linux publisher downloads and checks the draft
assets before publication and repeats the checks on the public files.
Only the publisher has repository write permission.

Download both files from the [release](https://github.com/acg-box/air/releases).
In an empty directory that contains the downloads, run these commands.

```sh
shasum -a 256 -c air-aarch64-apple-darwin.zip.sha256
ditto -x -k air-aarch64-apple-darwin.zip .
codesign --verify --deep --strict --verbose=2 Air.app
xcrun stapler validate Air.app
spctl --assess --type execute --verbose=4 Air.app
```

To check the two files offline against the tagged checkout, put only
those files in `dist/` and run
`python3 -B scripts/release/release.py --dry-run "$tag"`.
This checks the archive, version and checksum. Run the Mac checks above
to verify the signature and ticket.

## Recover an interrupted run

- Check the job summary for the commit, upload digest and Apple submission
  ID. Check the submission with `xcrun notarytool info` and read the log
  before a retry. If the ID is missing, reconcile the upload against
  Apple's submission history. Stop if its status is uncertain.
- On a retained signing host, `python3 -B scripts/release/notarize.py --resume`
  requires the same signed app, upload ZIP and receipt in `build/release`.
  A fresh GitHub runner has none of those files. Rerunning the full Mac
  job creates a new submission. Never publish the upload ZIP.
- If only the publisher failed, rerun that job while its validated
  artifact is available. It can reuse its own draft for the same tag.
  A public release is read-only on retry. If the source needs a fix,
  merge the correction and use a new version.
