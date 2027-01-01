<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/air-dark.png">
  <img width="96" height="96" src="docs/assets/air.png" alt="Air app icon">
</picture>

# Air

Air is a keyboard launcher for macOS 26 and later. Open an app, paste an
earlier copy, or keep your USB microphone active when headphones connect.
Each shortcut opens the same search field with the command ready to edit.

[![License](https://img.shields.io/badge/License-GPLv3%20or%20later-blue.svg)](LICENSE)
[![macOS](https://img.shields.io/badge/macOS-26%2B-555.svg)](specs/architecture.md)

[Quick start](#quick-start) · [Use Air](#use-air) · [Development](#development)

</div>

## Quick Start

<a id="build-and-open-air"></a>

Use a Mac with Xcode 26 or later, the macOS SDK, and stable Rust.

```sh
git clone https://github.com/acg-box/air.git
cd air
./scripts/build_and_run.sh --release
open build/release/Air.app
```

The build uses an ad hoc signature by default. For daily use, sign the
tested build with a Developer ID Application identity before you install
it. Keep the bundle ID, signing team and installation path the same
for each update. macOS can ask for consent again after an identity change.
See [Local updates](#local-updates).

Move Air to Applications before you grant permissions or enable **Open at
login**. A local build has no Apple notarization.
To restart an installed copy without taking keyboard focus, use
`open -g /Applications/Air.app --args --background`.

### Set up Air

1. Open Air. The only suggested global shortcut is **⌘Space**. To keep
   Spotlight on that key, record a different shortcut. To use ⌘Space for
   Air, first turn off **Show Spotlight search** in **System Settings →
   Keyboard → Keyboard Shortcuts → Spotlight**. Also release the shortcut
   in other launchers.
2. Review **Save clipboard history**, **Paste directly**, and **Open at
   login**. All three start on for new users. To enable direct paste on
   macOS 27.3 or later, click **Choose Apps**. In **System & App Protection
   Override**, click **+** and add Air from Applications. Select
   [**Choose Apps**](https://support.apple.com/en-us/149699) and allow
   only the apps you paste into. On earlier versions, click **Allow Direct
   Paste** and follow the system prompt.
3. Select **How permissions work** to review access before continuing.
   Choose **Continue** or **Skip Shortcut**. Click the Air icon in the
   menu bar for **Open Air**, **Settings**, and **Quit Air**.

Type an app name, initials, or a command. Move the pointer to a result or
use ↑ or ↓ to select it. Click the row or press Return to act. Press Esc
to cancel.
Use ⌘1 through ⌘9 for a numbered result. Press ⌘R to refresh, ⌘, to open
Settings, ⌘W to close the window, or ⌘Q to quit Air. To locate an app or file,
press ⌘Return or choose **Show in Finder** from the result's context
menu. Right-click the result or use the VoiceOver **Show Menu** action.

## Use Air

### Set shortcuts and keywords

In **Settings → Shortcuts**, press ⌘F to search by action, keyword, or
key name. Choose **Listen** and press a combination to find its action.
Filter the list by **Assigned** or **Unassigned**. Click the keyboard
icon to add a shortcut. Click a shortcut to change it. Press Delete to
clear it or Esc to cancel. Air keeps the old shortcut if the new one
is unavailable.

Use **Settings → Commands** to edit a keyword, assign a shortcut, or
turn off a command in the same row. Select **Disabled** to see commands
you turned off. Air hides these commands from the launcher and releases
their keywords and shortcuts. It keeps your assignments. If another
command now uses one, resolve the conflict before you turn the command
back on. Clipboard recording and device priorities have separate controls.

Open **Settings → Confirmations** to choose when Air asks before it
acts. All switches start on. **Turn All On** restores these prompts.
You can also click the shield beside a command in Commands or Shortcuts.

- **Quit Normally** applies to Return in `quit`. **Force Quit** applies
  to `kill` and to ⌥ Return in `quit`. If you turn off **Force Quit**
  confirmation, one click or Return in `kill` immediately ends the
  selected process. You can lose unsaved changes.
- **Empty Trash** applies to results and the global shortcut. If you turn
  it off, Air immediately asks Finder to delete the items permanently.
- For lock and sleep commands, the switches apply to partial matches and
  custom keywords. An exact command title, an unchanged default keyword,
  or a global shortcut runs the action directly.
- Set separate prompts for history cleanup, device removal, and resets.
  When you clear the clipboard, always choose whether to include pinned
  items. Air cannot suppress macOS permission requests.

Each command has one keyword. Click the word, enter a new one, and press
Return. Press Esc to cancel or click the reset arrow to restore the default.
Start with an English letter. You can also use digits, hyphens, and
underscores. The limit is 32 characters. The calculator also accepts `=`.
Clipboard, Devices, Search, and Appearance show the same command controls.

For example, Dictionary uses `define apple` by default. You can find the
command with a partial match such as `df`. To look up a word directly
with `df apple`, replace `define` with `df`. Only the configured keyword
starts a lookup. An exact app name such as `Find My` takes priority.

In **Settings → General → Language**, choose **Follow System** or select
English, Simplified Chinese, Traditional Chinese, Japanese, Korean, Spanish,
French, or German. Changes take effect immediately. Keywords, shortcuts,
and copied content stay the same.

In **Settings → General**, choose whether Air opens at login and whether
it appears in the Dock and menu bar. If you hide both icons, use
the shortcut or open Air from Applications.

Open **Settings → Search** to choose **7 to 20 visible results**.
The default is 7. Air fits the list to the available screen height.
Use ⌘1 through ⌘9 for the first nine results. Use the arrow keys,
Page Up, Page Down, or the mouse to reach other results.

The highlight follows the arrow keys and the pointer. Air adapts
its motion to the current display. You can press Return during the slide.
Turn off **Select on hover** to keep the keyboard selection when the
pointer crosses the list. Clicks still work. If you scroll the selected
item out of view, the selection moves to the nearest visible result.

Type `pas` for Passwords or `clip` for Clipboard History. Air uses your
choices to rank close matches. To use `paste` for Clipboard History,
replace `clip` in **Settings → Commands**.
Turn off **Learn from selections** to pause learning and ignore previous
choices. **Reset Learning** deletes those choices.

### Edit a search

Use ⌘A, ⌘X, ⌘C, and ⌘V to select all, cut, copy, and paste. With no text
selected, ⌘C copies the result if it supports copying. Use ⌃A or ⌃E to
move to the start or end of the field. Use ⌥← or ⌥→ to move by word.
Hold Shift to select text as you move. Use ⌃K to delete to the end of
the field or ⌥Delete to delete the previous word. Air keeps these keys
available when you record global shortcuts. Use ⌘Z to undo and ⇧⌘Z to redo.
In clipboard history, ⌘Z first restores an item you just deleted.

Press Tab to complete an app name, command, or file path. In the
calculator, press Tab or click **Continue** to put the result in the
search field. You can type the next operator immediately. For example,
type `21*2`, press Tab, then type `+1` to get `43`.

### Change the launcher

Air opens in the center of the display that contains the pointer.
To change this, go to **Settings → General → Launcher position**.
Choose **Upper Center** or **Custom**. Drag the preview or adjust the
two sliders. The search field stays in place as the list gets shorter.
Air follows the macOS **Reduce Motion** setting.

Type `Appearance Settings` or go to **Settings → Appearance**. Select **System**,
**Light**, or **Dark** for Air. Choose a theme by name or click a swatch.
The preview and Settings change as soon as you select a theme.
The glass controls affect the launcher. Settings keeps a solid reading
surface and uses system colors when you increase contrast.

- Select **System** to follow the light or dark mode of your Mac.
  With **Auto**, the search and settings icons use neutral shades that
  adapt to this mode. The selection and text cursor use the Mac accent.
  The glass reflects what is behind the launcher. Air does not sample
  wallpaper colors.
- The 12 preset themes each have a light and a dark palette. The
  commands under **macOS Appearance Commands** change the mode of
  your Mac.
- **Regular** softens details behind the text. **Clear** shows more of
  the background. Increase **Window tint** if text is hard to read.
  The default is **Regular** at 35%. The slider changes the opacity of
  the background only.
- **Reset Glass** restores Auto, Regular, and 35%. It keeps the current
  mode. App icons follow macOS in every theme.

### Commands

The examples use the default keywords.

| Type | Result |
| --- | --- |
| `200 + 10%`, `15% of 80`, `255 to hex`, `60 mph to km/h` | Press Return to copy the displayed result. The `≈` symbol marks a rounded preview. Press Tab to continue with the full value. |
| `clip invoice` | Preview saved items. Use ⌥↑ or ⌥↓ to scroll, ⌘P to pin, ⌘C to copy, or ⌘⌫ to delete. |
| `define apple`, `spell langauge` | Read a definition or copy a spelling suggestion. Return opens a definition in Dictionary. |
| `in`, `out`, `audio` | Search input devices, output devices, or both. |
| `toggle`, `dark`, `light` | Change the macOS appearance. Use `Appearance Settings` to change Air separately. |
| `quit Safari` | Press Return to request a normal app exit. Use ⌥ Return to force quit. |
| `kill 1234`, `kill helper` | Find an app or background process by name or PID. Check the PID. Click or press Return to force termination. |
| `lock`, `sleep`, `displaysleep` | Lock the session, put the Mac to sleep, or turn off the displays. |
| `empty` | Empty the Trash. Air asks for confirmation by default. |
| `open report`, `~/Downloads/`, `find report` | Open a file or reveal it in Finder. A leading space starts file search. |
| `timestamp`, `timestamp 1700000000`, `ip` | Copy a date, a Unix timestamp, or a local IPv4 address. |
| `example.org`, `google swift` | Open a site or search Google in the default browser. Air sends no query to a search service as you type. |

If only background processes match an app search, Air offers to search
for the same text in **Kill Process**. Return switches the search. Check
the selected process before you press Return again. Air only lists
eligible processes owned by your user account.

### Set device priorities

Type `Device Settings` or open **Settings → Devices**. Select **Input**,
**Output**, or **Camera**. Pin devices in the order you want. To change
the order, drag a row or use its arrows. Air selects the first available
device on each list. Offline devices keep their positions. If no device
on a list is available, macOS chooses the default. All lists start empty.

For example, pin a USB microphone for input. For output, pin Bluetooth
headphones, a display, and the built-in speakers in that order. If you
disconnect the headphones, sound goes to the display. The microphone
stays on USB. When the headphones reconnect, only the output changes.

You can also type `in` or `out` and press ⌘P to pin or unpin a device.
The first pin becomes the default. Additional pins are fallbacks.
**Use & Pin First** moves a device to the top after the switch succeeds.

Air uses the devices macOS makes available, including compatible iPhones.
It does not start an audio or video stream to keep a phone connected.
The first use can take time. Apps that select their own microphone,
speaker, or camera can ignore the system default.

#### Manage device history

Air remembers devices it sees on this Mac, starting with this update.
Existing pins stay in order. Air cannot show the last connection date
for a device it has not seen yet.

- In **Settings → Devices**, select **Input**, **Output**, or **Camera**.
  Expand **Unpinned offline devices** to see the last known dates. Pin a device
  to reserve its place in the list before it reconnects. Use the trash
  button to forget an unpinned device in that list.
- Choose **Manage** to review entries by name across all three lists.
  Clear entries older than 30, 90, or 180 days, or choose **Any time**.
  Air keeps connected and pinned devices. Automatic cleanup uses
  180 days by default. Choose a different period or **No time limit**.
- **Reset Device Preferences** clears all three priority lists and their
  history and restores the 180-day period. Connected devices appear
  again. macOS chooses the defaults until you pin another device.

These actions affect only Air. They keep your Bluetooth pairings intact.

### Clipboard and permissions

Type `permissions` in Air or open **Settings → Permissions**. The page
shows how to grant clipboard access, how direct paste works, and which
system commands use Automation. If a command needs permission, use the
link on the message. After approval, repeat the action. Air does not
replay a request that could change data.

- Type `clip` to find copies by content or source app. Recording starts
  after setup. Air skips the current clipboard on start and resume.
- Select an image to see a larger preview. Copying restores the original
  image. The buttons show which action each key performs. Successful
  copies of whole items and pastes close the launcher quietly.
- In **Settings → Clipboard**, control each type separately. New profiles
  keep text for 30 days and images and file links for 7 days. Choose
  1, 7, 30, 90, or 365 days, or **No time limit**. Existing history
  keeps its previous retention period.
- File links point to original local files. Moving or deleting a file can
  break the link. Air skips selections with hidden paths, common temporary
  paths, or known credential filenames. It does not read the files.
- Click a history item or press Return. Air copies the original item
  to the clipboard. With **Paste directly** on, Air also pastes it into
  the previous app. You can paste the same item again with ⌘V. Use ⌘C
  for a copy only. If you select text, ⌘C copies only that selection.
- On the first paste, allow Air to control the destination app. With
  access to selected apps, Air uses the standard **Paste** menu command.
  If you need to grant access or the app has no standard command, the
  copy stays on the clipboard. Return to the correct field before you
  press ⌘V. Change access in **Air Settings → Clipboard**.
- After setup, copy something in another app. If macOS asks, choose
  **Always Allow**. If you selected **Ask** or **Always Deny**, change
  Air to **Always Allow** in **System Settings → Privacy & Security →
  Paste from Other Apps**. Air waits for this change before it saves
  new copies.
- Search for a phrase to see the matching passage in the preview.
  The highlight leaves the text unselected. Select part of a preview
  and press ⌘C or click **Copy** to copy only that part and stay in Air.
- Press ⌘Z to undo recent deletions in reverse order. Air can hold up
  to 20 deleted items or 32 MiB in memory. Each expires after eight seconds.
  Editing the query or closing the panel ends undo for that search.
- Air skips marked private or temporary items. Apps can copy sensitive
  content without a marker. Exclude those apps in **Settings → Clipboard**
  or click **Pause** there before copying a secret.
- History stays in `~/Library/Application Support/Air/Clipboard` in a
  local SQLite database without separate encryption. The default limit is
  5,000 items. You can select up to 50,000 items. Air also
  limits stored content and search data to 256 MiB. Pinned items survive
  automatic cleanup. Unpinning starts a new retention period. When
  recording is off, saved items remain until they expire. Use
  **Clear History** to remove them sooner.
- macOS can request Automation access for Finder to empty the Trash or
  for System Events to change the appearance. Lock Screen uses a private
  macOS function. If it is unavailable, press ⌃ ⌘ Q.

## Development

See the [OpenWiki quickstart](openwiki/quickstart.md) for project guidance.

Rust handles search, calculation, and the [Native Shell](https://nsh.dev/)
result list. AppKit and SwiftUI provide the Liquid Glass panel, settings,
and system integration. See [architecture](specs/architecture.md) for the
boundaries and [third-party notices](apps/mac/Resources/Notices.txt) for
the bundled dependencies.

```sh
cargo test --locked --workspace
./scripts/build_and_run.sh --test
./scripts/build_and_run.sh
```

Run `cargo make check` for local checks. This command uses
cargo-nextest, vstyle, Taplo, and nightly rustfmt. It can format and fix
source files. Use `cargo make check-deps` for dependency checks.

### Local updates

Run the tests and build with `./scripts/build_and_run.sh --release`.
Set `AIR_SIGN_IDENTITY` to the fingerprint of a Developer ID Application
certificate in your keychain. If you use a separate signing keychain, set
`AIR_SIGN_KEYCHAIN` to its path. Run the following commands before you
replace the installed copy.

```sh
./scripts/sign_update.sh
./scripts/sign_update.sh --verify build/release/Air.app
```

The script checks the signature, bundle ID, timestamp, and hardened
runtime. For an existing signed installation it also checks the
[designated requirements](https://developer.apple.com/documentation/xcode/creating-distribution-signed-code-for-the-mac/)
in both directions. The first update from an ad hoc build starts a new
identity. The script does not install or publish Air.

### Releases

The [release workflow](.github/workflows/release.yml) runs only on
version tags. It packages a signed and notarized `Air.app` for Apple
Silicon. The [release guide](specs/release.md) covers tag validation,
publication and download verification.

## Acknowledgements

[Native Shell](https://nsh.dev/) renders the result list. See the [bundled notices](apps/mac/Resources/Notices.txt) for other contributors and licenses.

## Support Me

If you find this project helpful and would like to support its development, you can buy me a coffee!

Your support is greatly appreciated and motivates me to keep improving this project.

- **Fiat**
    - [Ko-fi](https://ko-fi.com/hack_ink)
    - [Afdian](https://afdian.com/a/hack_ink)
- **Crypto**
    - **Bitcoin**
        - `bc1pedlrf67ss52md29qqkzr2avma6ghyrt4jx9ecp9457qsl75x247sqcp43c`
    - **Ethereum**
        - `0x3e25247CfF03F99a7D83b28F207112234feE73a6`
    - **Polkadot**
        - `156HGo9setPcU2qhFMVWLkcmtCEGySLwNqa3DaEiYSWtte4Y`

Thank you for your support!

---

<div align="right">

### License

<sup>Licensed under [GPL-3.0-or-later](LICENSE).</sup>

</div>
