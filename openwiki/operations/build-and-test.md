---
type: Operations
title: Build and test the Mac app
description: Build a local app, test the Rust and Swift boundary, and identify what the checks cover.
tags: [macos, testing, build, signing]
verified:
  - by: openwiki/0.11.0
    at: 2027-01-01T11:34:35.412Z
sources:
  - id: openwiki-source-4d1d392666be6dfdd7a91a2e
    resource: repo://.github/workflows/release.yml
  - id: openwiki-source-3ed31107860c2f5eca5a878a
    resource: repo://apps/mac/Resources/Notices.txt
  - id: openwiki-source-6ea2c621089d34a78bbd0799
    resource: repo://apps/mac/Tests/ActionTests.swift
  - id: openwiki-source-98c200a3f169f1fce75cfbaf
    resource: repo://apps/mac/Tests/AppearanceTests.swift
  - id: openwiki-source-2493aadc502091410642e33c
    resource: repo://apps/mac/Tests/ArtworkTests.swift
  - id: openwiki-source-4538fad8e25558f5605921af
    resource: repo://apps/mac/Tests/AudioTests.swift
  - id: openwiki-source-63bd57d552ab25cab3f8a1cc
    resource: repo://apps/mac/Tests/ClipboardTests.swift
  - id: openwiki-source-112da77e18ca80b5f113021e
    resource: repo://apps/mac/Tests/CommandSwitchTests.swift
  - id: openwiki-source-f17b286e11ad8e9b1e51430a
    resource: repo://apps/mac/Tests/ConfirmationTests.swift
  - id: openwiki-source-58ec78408baa6d7e1bb64a2b
    resource: repo://apps/mac/Tests/DeviceHistoryTests.swift
  - id: openwiki-source-55ada0936eea57145ae356be
    resource: repo://apps/mac/Tests/HotkeyTests.swift
  - id: openwiki-source-f936d5a5efc50890dbf84ef8
    resource: repo://apps/mac/Tests/KeywordTests.swift
  - id: openwiki-source-d2995718781c8aa5a60ca21e
    resource: repo://apps/mac/Tests/LauncherMotionTests.swift
  - id: openwiki-source-dcaf906f3939f383da0d2143
    resource: repo://apps/mac/Tests/LocalizationTests.swift
  - id: openwiki-source-64d51a77d627f4d89abc9113
    resource: repo://apps/mac/Tests/NativeTests.swift
  - id: openwiki-source-4a4fadb997d6b4575d8316f8
    resource: repo://apps/mac/Tests/PasteTests.swift
  - id: openwiki-source-694f7c575649c10f74c013b0
    resource: repo://apps/mac/Tests/PositionTests.swift
  - id: openwiki-source-97b30b563e4a46fdd32b0982
    resource: repo://apps/mac/Tests/PreviewTests.swift
  - id: openwiki-source-756176d6f05fe5b8e638e910
    resource: repo://apps/mac/Tests/RecorderTests.swift
  - id: openwiki-source-ffde97bae0814994d04a7bde
    resource: repo://apps/mac/Tests/ResultClickTests.swift
  - id: openwiki-source-45d647e44a68193badf25e04
    resource: repo://apps/mac/Tests/SearchCursorTests.swift
  - id: openwiki-source-0ce9f9293bde8e2138eb12d3
    resource: repo://apps/mac/Tests/SearchEditingTests.swift
  - id: openwiki-source-4a7a549bc57f0e8bd1592616
    resource: repo://apps/mac/Tests/SearchPreferenceTests.swift
  - id: openwiki-source-8942323bf8a74fee992902cc
    resource: repo://apps/mac/Tests/ShortcutFilterTests.swift
  - id: openwiki-source-c8b1a2a9f2113ec43d4066da
    resource: repo://Makefile.toml
  - id: openwiki-source-add75925bd683ceccb29482b
    resource: repo://packages/air-core/Cargo.toml
  - id: openwiki-source-bfae76c84b534365a67ab03e
    resource: repo://packages/air-core/src/surface.rs
  - id: openwiki-source-23775c3de52f3ab95a13cb8b
    resource: repo://README.md
  - id: openwiki-source-83fd2ee4e1c2902bc6d3e7e5
    resource: repo://scripts/build_and_run.sh
  - id: openwiki-source-71dbdf62deec1cee138826a8
    resource: repo://scripts/sign_update.sh
generated: { by: "codex", at: "2027-01-01T11:34:35.412Z" }
---

# Build and test the Mac app

Use Xcode with a macOS 26 or later SDK and the Rust toolchain selected
by the repository. Run the commands from the repository root.

| Goal | Command |
| --- | --- |
| Test ranking and arithmetic | `cargo test --locked --workspace` |
| Test the Mac host with its Rust library | `./scripts/build_and_run.sh --test` |
| Open a development build | `./scripts/build_and_run.sh` |
| Make an optimized local app | `./scripts/build_and_run.sh --release` |

## Build boundary

The script builds the locked Rust core as a static library. Swift imports
the C interface and links the library for the host architecture. The
bundle includes the compiled Icon Composer assets, menu bar template,
app license, and third-party notices. When dependencies change, compare
`apps/mac/Resources/Notices.txt` with the Apple silicon build graph.

```sh
cargo tree --locked --target aarch64-apple-darwin -e normal,build --prefix none | sort -u
```

Check repeated package names in the font and data sections. For Native Shell,
use the commit from the crate archive's `.cargo_vcs_info.json` in the
Apache license link.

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
Run `./scripts/sign_update.sh` to sign the build. To check the staged app,
run `./scripts/sign_update.sh --verify build/release/Air.app`.

The check requires the Air bundle ID, a Developer ID timestamp and the
hardened runtime. When the installed copy has a developer signature,
each version must satisfy the other version’s designated requirement.
An update from an ad hoc signature starts a new identity. macOS can
request consent again. The signing script leaves the installation in
Applications unchanged.

## Choose a check

The native test executable uses a private pasteboard, simulated devices,
and temporary child processes. The tests compile the automation commands.
They replace the system action with a test handler to check both
Trash confirmation settings. They do not empty the Trash or change
the Mac appearance. The launcher tests check prepared rows and reject
clicks from a previous opening.

The tests start a disposable child process and search for its PID with
`quit`. They verify that switching to `kill` keeps the child alive.
The tests use Return with a prompt and a click without a prompt. Both
paths must end the child with SIGKILL. A simulated app row tests normal
and forced exit prompts and rejects a queued click after the action changes.
Separate tests reload each switch, retain an existing Trash choice,
and restore all prompts. Lock and sleep tests use a simulated handler.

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

Appearance tests check both light and dark palettes for the launcher
and Settings, increased contrast, and glass opacity. They check that
Auto icons adapt to both modes and that each sidebar page occurs
once. The shortcut filter test checks group order and coverage of
all default commands. Artwork
tests measure the margins of the Dock layers and the menu bar template.
Offscreen editor tests check caret motion, marked text, editing
shortcuts, and undo after the last history result is gone. A simulated
shortcut driver checks that a global assignment cannot take over line
or word navigation.

The calculator checks cover Tab, the **Continue** button, immediate
typing, and undo after the field loses focus. A repeated Tab on the
same value must leave the result generation intact. The resize test
keeps one full result row while the window shrinks. Native Shell tests
check the animation commands for changed labels and verify that a
disabled or replaced result cannot run an old action.

The display tests check frame-rate requests and the reuse of the
window display link. The list tests cover rapid changes, mouse
movement, keyboard input after a manual scroll, and reduced motion.
They do not measure the frame rate of a physical display.

Search tests exercise each limit from 7 to 20. They cover the
Passwords prefix in three languages and frequent clipboard use.
They check the launcher and both settings filters before and after
assigning `paste` to Clipboard History and restoring `clip`. In each
interface language, the settings filters must find the translated
command title and ignore the translated **Paste** action.

The command tests check hidden synonyms, disabled commands and shortcut
conflicts. They change Dictionary from `define` to `df` and check which
prefix accepts an argument. Simulated device tests remove and restore
headphones, a display, and a phone. The microphone priority stays
independent of the output and camera orders.
The history tests pin a device while it is offline, restart the
controller, and check the result after reconnection. They also check
expiry, renaming, reset, and changes to the list during confirmation.

The day-change test advances a simulated clock across New Year's midnight.
A background thread sends the notification to a private notification
center. Check that all three device lists update and that an expired
offline entry disappears. The test leaves the Mac clock unchanged.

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
In **Commands**, replace `define` with `df` and try `df apple`. Disable
Dictionary and check that the same query no longer starts a lookup.
Move the pointer over the results, then use the arrow keys. Check that
the selection and preview agree. Scroll the selection out of view and
check that Return acts on the newly highlighted item. Verify that the
menu contains only **Open Air**, **Settings**, and **Quit Air**.
Hide both icons, open Air from Applications, and press ⌘, to restore the
settings. Use the [clipboard guide](../workflows/clipboard-history.md)
and the [audio guide](../workflows/audio-routing.md) for provider checks.

Run `cargo make check` locally. Review the diff because this
task can fix and format files. The separate `cargo make check-deps`
task checks for unused dependencies and evaluates the Rust dependency policy.

Run routine checks locally. Branch pushes and pull requests do not
start a Mac build. The tag workflow runs the dependency audit before it builds a new release.
For the interaction contract, see [the launcher](../architecture/launcher.md).
