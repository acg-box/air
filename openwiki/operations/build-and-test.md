---
type: Operations
title: Build and test the Mac app
description: Build a local app, test the Rust and Swift boundary, and identify what the checks cover.
tags: [macos, testing, build, signing]
verified:
  - by: openwiki/0.11.0
    at: 2026-12-30T08:45:15.618Z
---

# Build and test the Mac app

Use Xcode with a macOS 26 or later SDK and the Rust toolchain selected
by the repository. Run the commands from the repository root.

| Goal | Command |
| --- | --- |
| Test ranking and arithmetic | `cargo test --locked --workspace` |
| Test the Mac host with its Rust library | `./script/build_and_run.sh --test` |
| Open a development build | `./script/build_and_run.sh` |
| Make an optimized local app | `./script/build_and_run.sh --release` |

## Build boundary

The script builds the locked Rust core as a static library. Swift imports
the C interface and links the library for the host architecture. The
bundle includes the compiled Icon Composer assets, menu bar template,
app license, and third-party notices. Update the notices when dependencies change.

The script runs `xcstringstool` on the interface and permission text
catalogs. The tests load their own compiled resources. They check that
each language has the same keys, that substitutions work, and that a
live language change leaves command keywords intact.

The release command produces `build/release/Air.app`. The script strips
local symbols, signs the bundle, and verifies the signature. Without
`AIR_SIGN_IDENTITY` it uses an ad hoc signature. A successful build does
not indicate Apple notarization.

## Verify a local update

For a copy that you use every day, run the tests and make the optimized
build first. Select a Developer ID Application identity in your keychain
as described in the [local update instructions](../../README.md#local-updates).
Run `./script/sign_update.sh` to sign the build. To check the staged app,
run `./script/sign_update.sh --verify build/release/Air.app`.

The check requires the Air bundle ID, a Developer ID timestamp and the
hardened runtime. When the installed copy has a developer signature,
each version must satisfy the other version’s designated requirement.
An update from an ad hoc signature starts a new identity. macOS can
request consent again. The signing script leaves the installation in
Applications unchanged.

## Choose a check

The native test executable uses a private pasteboard, simulated devices,
and temporary child processes. The tests compile the automation commands.
They do not empty the Trash or change the Mac appearance.

The setup tests simulate login registration and keyboard conflicts.
They check that a rejected shortcut leaves capture off, that the first
recording skips earlier clipboard data, and that a reset can transfer
a live shortcut from another action. The clipboard tests cover per-type
expiry, upgrades with an implicit limit, and unpinning at capacity.
They also verify that enabling a type after all types were off skips
the current pasteboard. All four pasteboard access states have tests for
the instructions and the decision to read new content.

The recorder test checks the size of an assigned key, the empty control,
and the return from Listen after focus changes. Search tests save and
restore the visible row count and the hover preference. They also check
that disabling learning preserves the ranking until a reset. The
automation test maps consent and unavailable targets to distinct states.

Appearance tests check palette selection and transparency. Artwork
tests measure the margins of the Dock layers and the menu bar template.
Offscreen editor tests check caret motion, marked text, editing
shortcuts, and undo after the last history result is gone. A simulated
shortcut driver checks that a global assignment cannot take over line
or word navigation.

The native suite checks renamed keywords, conflicts, search by recorded
combination, panel placement, and clipboard previews. The image tests
use a striped pattern to detect a stretched thumbnail. They also check
that the preview belongs to the current selection. Other tests measure
image centering, aspect ratio and size, including a rotated JPEG.

The click tests repeat a click after an identical redraw and reject it
after a reorder. A simulated target checks that both a click and Return
leave the original copy available. The suite also covers focus changes,
permission loss and replacement of the clipboard before delivery.
A preview test selects part of an item, moves focus to the footer and
checks that **Copy** preserves that selection. It runs with direct paste
off and with no destination app.

For a manual check, use a disposable profile. Keep Spotlight assigned
and choose **Skip Shortcut**. Open **Settings → Shortcuts**, assign a
free key combination, then clear it and reopen Air. Check that the
welcome window stays closed. Use **Listen** to find an assigned combination.
Change the Dictionary keyword and check the field after opening that tool.
Move the pointer over the results, then use the arrow keys. Check that
the selection and preview agree. Hide both icons, open Air from Applications,
and press ⌘, to restore the settings. Use the [clipboard guide](../features/clipboard-history.md)
and the [audio guide](../features/audio-routing.md) for provider checks.

For repository checks, use the Node and npm versions in `package.json`.
Run `npm ci` and then `cargo make check`. Review the diff because this
task can fix and format files. The separate `cargo make check-deps`
task checks for unused dependencies and evaluates Rust and npm policies.

GitHub runs Clippy, Rust tests, native tests, and the release build on a
Mac for pull requests and pushes to main. Dependency checks have their own
schedule. For the interaction contract, see [the launcher](../architecture/launcher.md).
