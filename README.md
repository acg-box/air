# Air

[![Mac checks](https://github.com/acg-box/air/actions/workflows/check.yml/badge.svg)](https://github.com/acg-box/air/actions/workflows/check.yml)

Air is a keyboard launcher for macOS 26 and later. Open an app, paste an
earlier copy, or keep your USB microphone active when headphones connect.
Each shortcut opens the same search field with the command ready to edit.

## Build and open Air

Use a Mac with Xcode 26 or later, the macOS SDK, and stable Rust.

```sh
git clone https://github.com/acg-box/air.git
cd air
./script/build_and_run.sh --release
open build/release/Air.app
```

This makes a locally signed app for the host architecture. For daily use,
move Air to Applications before you grant permissions or enable **Open at
login**. A local build has no Apple notarization.

## Start from the keyboard

| Open | Default shortcut | Example |
| --- | --- | --- |
| Air | ⌥ Space | Type an app name, initials, or a calculation. |
| Clipboard history | ⌃ ⌥ V | Type part of the text or the source app. |
| Audio input | ⌃ ⌥ I | Select a microphone and press ⌘P to pin it. |
| Audio output | ⌃ ⌥ O | Select a speaker and press Return. |
| Dictionary | ⌃ ⌥ D | Type a word to see a local definition. |
| Process list | ⌃ ⌥ K | Type a process name or PID. |

Press ↑ or ↓ to move, Return to act, and Esc to cancel. Use ⌘1 through
⌘9 for a numbered result. Press ⌘R to refresh. Press ⌘, for settings.
You can also right-click the paper plane in the menu bar.

In **Settings → Shortcuts**, assign keys to individual actions. If a
shortcut is in use, release it in the other app or choose another key.
Air leaves other apps’ settings alone.

## Commands

| Type | Result |
| --- | --- |
| `200 + 10%`, `15% of 80`, `255 to hex`, `60 mph to km/h` | Press Return to copy the displayed result. The `≈` symbol marks a rounded preview. Press Tab to continue with the full value. |
| `clip invoice` | Preview saved items. Use ⌥↑ or ⌥↓ to scroll, ⌘P to pin, ⌘C to copy, or ⌘⌫ to delete. |
| `df apple`, `sp langauge` | Read a definition or copy a spelling suggestion. Return opens a definition in Dictionary. |
| `in`, `out`, `audio` | Search input devices, output devices, or both. |
| `toggle`, `dark`, `light` | Change the macOS appearance. **Settings → General** controls the appearance of Air separately. |
| `quit Safari` | Request a normal exit from a running app. |
| `axe 1234`, `kill helper` | Include your background processes. Use Return for Quit or ⌥ Return for Force Quit. Check the name and PID before you confirm. |
| `lock`, `sleep`, `displaysleep` | Lock the session, put the Mac to sleep, or turn off the displays. |
| `emptytrash` | Review the request. Confirmation permanently deletes the items in the Trash. |
| `open report`, `~/Downloads/`, `find report` | Open a file or reveal it in Finder. A leading space starts file search. ⌘ Return reveals an app or file. |
| `ts`, `ts 1700000000`, `ip` | Copy a date, a Unix timestamp, or a local IPv4 address. |
| `example.org`, `g swift` | Open a site or search Google in the default browser. Air sends no query to a search service as you type. |

## Keep a microphone active

Press ⌃ ⌥ I, select the microphone, and press ⌘P. Air uses the first
connected pin while it runs. Connect headphones and the output can still
change. To control output too, pin a speaker separately.

Air shows the current device first among unpinned devices. **Use & Pin**
changes the default immediately. Press ⌘P on another device to add it as
a fallback. Use **Settings → Audio** to order pins. If all pins are
offline, macOS chooses the device. Air restores a pin when it reconnects.
Selecting another device while a pin is active moves that device to the
top of the list. Press ⌘P again to unpin it. These choices control
system defaults. A call app can choose a device of its own.

## Clipboard and permissions

- Press ⌃ ⌥ V and choose **Turn On Clipboard History** to save new text,
  images, and file references. Recording starts off. Air skips the
  existing clipboard when recording starts or resumes.
- Return pastes into the previous app when Air has Accessibility access.
  Otherwise Air copies the item. Press ⌘V to paste it. If macOS blocks
  recording, check **Privacy & Security → Paste from Other Apps**.
- Search for a phrase to see the matching passage in the preview.
  The highlight leaves the text unselected. Select part of a preview
  and press ⌘C to copy only that part.
- Press ⌘Z to undo recent deletions in reverse order. Air can hold up
  to 20 deleted items or 32 MiB in memory. Each expires after eight seconds.
  Editing the query or closing the panel ends undo for that search.
- Air skips marked private or temporary items. Apps can copy sensitive
  content without a marker. Exclude those apps in **Settings → Clipboard**
  or pause recording from the menu bar before copying a secret.
- History stays in `~/Library/Application Support/Air/Clipboard` in a
  local SQLite database without separate encryption. The defaults are
  5,000 items and 30 days. You can select up to 50,000 items. Air also
  limits stored content and search data to 256 MiB. Pinned items survive
  automatic cleanup. Turning recording off keeps saved items. Use
  **Clear History** to remove them.
- macOS can request Automation access for Finder to empty the Trash or
  for System Events to change the appearance. Lock Screen uses a private
  macOS function. If it is unavailable, press ⌃ ⌘ Q.

## Development

Rust handles search, calculation, and the [Native Shell](https://nsh.dev/)
result list. AppKit and SwiftUI provide the Liquid Glass panel, settings,
and system integration. See [architecture](specs/architecture.md) for the
boundaries and [third-party notices](apps/mac/Resources/Notices.txt) for
the bundled dependencies.

```sh
cargo test --locked --workspace
./script/build_and_run.sh --test
./script/build_and_run.sh
```

Use the Node and npm versions in `package.json` for repository tools.
Run `npm ci` before `cargo make check`. This additional check uses
cargo-nextest, vstyle, Taplo, and nightly rustfmt. It can format and fix
source files. Use `cargo make check-deps` for dependency checks.

Air uses the [GNU General Public License v3.0](LICENSE).
