---
type: Architecture
title: From a shortcut to a result
description: Trace an editable search across the Mac host, the Rust index, and the Native Shell list.
tags: [launcher, search, native-shell, keyboard]
verified:
  - by: openwiki/0.11.0
    at: 2027-01-01T06:25:05.625Z
sources:
  - id: openwiki-source-dac761adba5ff73245b6d290
    resource: repo://apps/mac/Actions/ProcessManager.swift
  - id: openwiki-source-01129ece1d3746b090d78d18
    resource: repo://apps/mac/Host/App.swift
  - id: openwiki-source-79d9a441ed36ebf8964bcf01
    resource: repo://apps/mac/Host/CommandKeywords.swift
  - id: openwiki-source-51a0c08d333cec5e33423622
    resource: repo://apps/mac/Host/Commands.swift
  - id: openwiki-source-8931836aef46aab55352e1d2
    resource: repo://apps/mac/Host/ConfirmationPreferences.swift
  - id: openwiki-source-fa90abeb90f0033d0291d50a
    resource: repo://apps/mac/Host/Execution.swift
  - id: openwiki-source-3b51620a19f0a1b5b4a44763
    resource: repo://apps/mac/Host/Launcher.swift
  - id: openwiki-source-115581aaa4071d19df6381f4
    resource: repo://apps/mac/Host/Localization.swift
  - id: openwiki-source-24547b275fdef62e7c5d52e8
    resource: repo://apps/mac/Host/Preferences.swift
  - id: openwiki-source-8e149a209e4c77d25b2ab544
    resource: repo://apps/mac/Host/Providers.swift
  - id: openwiki-source-79cc134752d52102a0544d44
    resource: repo://apps/mac/Hotkeys/Hotkey.swift
  - id: openwiki-source-a2255a07467eb18de9569116
    resource: repo://apps/mac/Hotkeys/HotkeyManager.swift
  - id: openwiki-source-b2d2f90371ad94ed33280af6
    resource: repo://apps/mac/Hotkeys/ShortcutFilter.swift
  - id: openwiki-source-eae10225334ccdb5d7afa255
    resource: repo://apps/mac/Interface/AirScroller.swift
  - id: openwiki-source-f8e782310c1c02869fd2f497
    resource: repo://apps/mac/Interface/DisplayCadence.swift
  - id: openwiki-source-619ee850d5a78da734243379
    resource: repo://apps/mac/Interface/Footer.swift
  - id: openwiki-source-188c15faa7927a0c032a14ff
    resource: repo://apps/mac/Interface/LauncherGlass.swift
  - id: openwiki-source-6712e7b3f9c1e2d0cd7401d8
    resource: repo://apps/mac/Interface/LauncherMotion.swift
  - id: openwiki-source-c8cd399b7563bed43ba759d1
    resource: repo://apps/mac/Interface/LauncherPosition.swift
  - id: openwiki-source-99041f0b0d12d0599efc48e1
    resource: repo://apps/mac/Interface/Panel.swift
  - id: openwiki-source-cb1f2ccebcd5def1e70ea1a4
    resource: repo://apps/mac/Interface/Presentation.swift
  - id: openwiki-source-062694f6e70bc999720cd220
    resource: repo://apps/mac/Interface/ResultList.swift
  - id: openwiki-source-da93d2946b0aeffd632cbe29
    resource: repo://apps/mac/Interface/SearchCursor.swift
  - id: openwiki-source-2a3e57cbbb0a20258d35d77e
    resource: repo://apps/mac/Resources/Air.icon/icon.json
  - id: openwiki-source-4fcd447a65fc37ef4d03b500
    resource: repo://apps/mac/Resources/AirMenuTemplate.svg
  - id: openwiki-source-cc2ee959d37aec9cdb5e24b2
    resource: repo://apps/mac/Settings/ActionGroups.swift
  - id: openwiki-source-098d47a343bb6306d80233ca
    resource: repo://apps/mac/Settings/ClipboardSettings.swift
  - id: openwiki-source-a465db0e78a6188a010c3bdd
    resource: repo://apps/mac/Settings/ConfirmationSettings.swift
  - id: openwiki-source-02c86059d7e93d5be1407a91
    resource: repo://apps/mac/Settings/KeywordSettings.swift
  - id: openwiki-source-f83cec38e5df300860ec9f72
    resource: repo://apps/mac/Settings/PositionSettings.swift
  - id: openwiki-source-c62c274d4f9772eaf2b8d35f
    resource: repo://apps/mac/Settings/SettingsPage.swift
  - id: openwiki-source-04bfe8cbc26e8b4bca4a91c3
    resource: repo://apps/mac/Settings/SettingsTheme.swift
  - id: openwiki-source-5b5fb812467d3cb3d1a288a0
    resource: repo://apps/mac/Settings/SettingsView.swift
  - id: openwiki-source-11028ed507172fdfd3426157
    resource: repo://apps/mac/Settings/ShortcutRow.swift
  - id: openwiki-source-f9a3eebf66e6a4e4ce701fe9
    resource: repo://apps/mac/Settings/ShortcutSettings.swift
  - id: openwiki-source-6ea2c621089d34a78bbd0799
    resource: repo://apps/mac/Tests/ActionTests.swift
  - id: openwiki-source-2493aadc502091410642e33c
    resource: repo://apps/mac/Tests/ArtworkTests.swift
  - id: openwiki-source-112da77e18ca80b5f113021e
    resource: repo://apps/mac/Tests/CommandSwitchTests.swift
  - id: openwiki-source-55ada0936eea57145ae356be
    resource: repo://apps/mac/Tests/HotkeyTests.swift
  - id: openwiki-source-f936d5a5efc50890dbf84ef8
    resource: repo://apps/mac/Tests/KeywordTests.swift
  - id: openwiki-source-64d51a77d627f4d89abc9113
    resource: repo://apps/mac/Tests/NativeTests.swift
  - id: openwiki-source-ffde97bae0814994d04a7bde
    resource: repo://apps/mac/Tests/ResultClickTests.swift
  - id: openwiki-source-0ce9f9293bde8e2138eb12d3
    resource: repo://apps/mac/Tests/SearchEditingTests.swift
  - id: openwiki-source-4a7a549bc57f0e8bd1592616
    resource: repo://apps/mac/Tests/SearchPreferenceTests.swift
  - id: openwiki-source-d5bf92c7f70da308dbe0a033
    resource: repo://packages/air-core/src/calculator.rs
  - id: openwiki-source-febbf5bdd4a2b2b621ff657e
    resource: repo://packages/air-core/src/calculator/number.rs
  - id: openwiki-source-122645cba3c770db7f28ad43
    resource: repo://packages/air-core/src/search.rs
  - id: openwiki-source-bfae76c84b534365a67ab03e
    resource: repo://packages/air-core/src/surface.rs
  - id: openwiki-source-23775c3de52f3ab95a13cb8b
    resource: repo://README.md
  - id: openwiki-source-0906720ef476c8fe4fd7e795
    resource: repo://specs/architecture.md
generated: { by: "codex", at: "2027-01-01T06:25:05.625Z" }
---

# From a shortcut to a result

A shortcut can put a command such as `define ` in the same field that accepts
an app name. The Mac host keeps the field editable. The user can replace
the prefix without leaving the panel.

## Register shortcuts

A missing shortcut map opens setup on the next manual launch. An empty
map records a decision to skip the shortcut. Launch at login stays quiet.
Air registers the chosen shortcut before it starts clipboard capture or
requests a change to the login item. After setup, the launcher takes
keyboard focus as the welcome window yields activation.

The hotkey manager reserves the new key before it releases the old one.
A failed replacement leaves the current shortcuts intact. A reset reuses
the registration if another Air action already owns ⌘Space. Otherwise,
Air must obtain that key before it can clear the other shortcuts.
Air keeps editing and result shortcuts local. For example, ⌘1 activates
the first result. ⌃A and ⌃E move to the start and end of the field.
⌥← and ⌥→ move by word. Hold Shift to select text while moving.
A conflicting saved assignment stays visible in Settings until you
change or remove it.

Use **Listen** to find an assignment by pressing its keys. Recording
temporarily routes the registered combination to the search field.
The user can also search by name or keyword. The same shortcut appears
on the related feature page.

## Choose a result

Rust supplies one English keyword per action. Preferences save changes by stable
action ID. The host checks for conflicts and submits only active keywords
with the app index. A shortcut inserts the configured keyword.
During an upgrade the host reserves each action’s first valid word before
it fills gaps in older settings.

Typing `df` can find Dictionary. Use `define apple` by default. To use
`df apple`, set the keyword to `df` in **Commands**. Only the complete
active keyword routes an argument. Rust first checks for an exact app name.
For example, an installed Find My can match its full name. A query such
as `find report` starts Finder search. The index also evaluates arithmetic.
Start a loose abbreviation at a word boundary. Continuous fragments
can match inside a name. Use prefixes for generated pinyin and its
initials. App names in the current language and the original name
have equal weight.

The launcher and the **Shortcuts** and **Commands** filters use the
titles shown in Air and one keyword. A shortcut search can also
match the assigned keys. Type `pas` to find Passwords. Air does not use
the **Paste** action as a name for Clipboard History. To use `paste` in
all three places, change the Clipboard History keyword from `clip` to
`paste`. Change it back to remove that match.

Turn off a command in its row to remove its launcher results and release
its shortcut. Air keeps the assigned keyword and shortcut. Resolve any
new conflicts before you turn it back on.

Air learns how often and how recently you launch an app or choose an
eligible command. Air excludes destructive actions from this learning.
Turn off **Learn from selections** to stop updates and ignore the saved
ranking. Turn it back on to use that ranking again. **Reset Learning**
deletes it.
If a file search fails, **Try Again** keeps the query and search mode.

While the launcher is hidden, Air prepares the results for an empty
search. It reuses these rows only when the content and targets match.
A shortcut to a different tool hides the prepared suggestions. The
search field can accept input without waiting for a provider.

The host starts the selected provider. The search revision changes on each
edit. A delayed dictionary, process, or file result must still belong to
the displayed revision. When the app inventory changes, the host checks
whether the current text now selects a different provider.

For a partial expression such as `23*14+`, the calculator keeps a
single row. **Continue** and **Copy** stay in place but are disabled.
When the result is ready, **Copy** uses the short display
value. Tab keeps a fraction such as `(1/3)` when a decimal would lose
precision. Type `*3-1` after Tab to get exactly zero. Tab also groups
negative results so a power applies to the full operand.

A rounded preview has an `≈` symbol. Air copies the number without
the symbol. Tab preserves a square or cube root so its matching power
can recover the original argument. For example, enter `sqrt(2)`, press
Tab, and type `^2-2` to get zero.

Both parts of a fraction must fit in the decimal input range. If either
part is too large, Air uses checked decimal arithmetic. When possible,
Tab keeps the expression in parentheses so the next operation uses the
same arithmetic.

## Change languages

Air follows the system unless the user selects a language. The Mac host
loads that language’s strings from the app bundle. A change refreshes
the settings view, menus, and command index. Stable command IDs keep the
user’s shortcuts and ranking intact. The same keyword works in every
language.

## Edit a search

AppKit handles text input and selection. The launcher routes editing
shortcuts to the field even when another app owns the main menu. When
typing, the text changes immediately and the caret moves to its new
position. Input methods keep control of marked text.

Tab and **Continue** use one validated edit. The user can type the next
operator immediately or press ⌘Z to recover the previous expression.
Tab on an unchanged value moves the caret to the end without adding
another edit. Reduce Motion and VoiceOver turn off these transitions.

## Update the panel

AppKit owns the window, input method, and system actions. Native Shell
renders a virtual list. The host can send a selection change without
resending row text. A click anywhere on the row activates it. The host
accepts a queued click after a redraw only if the targets stayed in the
same order. A reused row ID alone does not identify a target. Apps and
files provide **Show in Finder** through a native menu and ⌘Return.

The pointer selects a row on the next display frame. When the footer
has action buttons, the pointer must stay over a row for 55 ms.
This lets you reach a button without changing its target on the way.
A key press, click, exit, or new list cancels a pending change.
Turn off **Select on hover** in Search to keep the keyboard selection.
A click still runs the action.
Thumbnails load into the existing rows. Results, text previews, setup
and settings use a four-point scroll thumb with a wider drag area.
The scroll bar follows the system visibility setting.

The selected action and its accessibility state change immediately.
One highlight slides behind the rows. You can change direction or
press Return before the slide ends. Keyboard scrolling reveals the
selection at the nearest edge of the current viewport. When a wheel
or trackpad moves the selected row out of view, the nearest fully
visible result takes its place. The preview and Return now refer to
that result. A keyboard animation cannot trigger a new selection.

Air requests the maximum refresh rate of the current display for
interactive motion. macOS controls the actual frame rate. Reduce
Motion and VoiceOver disable these slides.


Calculator answers use fixed-width digits. Only changed labels move.
The host sets the list to the target row count before the bottom edge
of the window moves. A new edit can reverse the resize. If a different
panel position would move the rows under the pointer, the window goes
straight to its new position.

The panel opens in the center of the visible area on the display under
the pointer. Custom positions use percentages of the available travel.
In **Settings → General**, choose a preview. Drag the search bar in
**Custom** or adjust its two position sliders.
The default panel fits seven 36-point rows in 560 by 305 points.
Set **Visible results** to 7 through 20. Air fits the list to the screen.
On a new profile, running apps, tools and settings fill any empty places.
Use ⌘1 through ⌘9 for the first nine results. You can scroll through
longer lists. App and command searches omit the footer and its separator.
Contextual actions, warnings and confirmations can add 31 points below
the list without moving the search field. Each action and its key form
one button.

A single contour clips the glass and the tint. Air applies the tint
before it shows the panel. The search icon, previews and footer can
fade independently so the top edge stays at the selected opacity.

**System** follows the light or dark mode of macOS. In **Auto**, the
search and settings icons use neutral label colors that adapt to the
current mode. The selection background and text cursor use the Mac
accent. The glass shows the background without sampling the wallpaper.
Increase Contrast uses system colors. App icons retain their Mac
appearance in every theme.

The Dock and menu bar can be hidden independently. Opening Air from
Applications brings up the launcher even if both icons are hidden.
After setup, the menu bar offers **Open Air**, **Settings** and
**Quit Air**. Use the launcher or global shortcuts to open tools.
To pause or resume recording, open **Settings → Clipboard**.
Air centers the hummingbird across its three glass layers. The Dock
source leaves 224 units on all sides of a 1024-unit square. The
18-point menu bar template leaves one point on each side. macOS
sets its color.

The nine settings pages share a resizable window. Air starts at
840 × 628 points and remembers the frame. The sidebar stays in place
when you scroll. The title bar holds the mode switch on Appearance
and the list selector on Devices.

The sidebar groups the pages under Launcher, Actions, Tools, and
Privacy & Security. Shortcuts and Commands use the same order for
actions. This order does not change which shortcut wins a conflict.

The launcher and Settings use the same theme. The sidebar selection,
switches, search field, and previews use the active palette. The
settings background stays opaque even when the launcher glass is clear.

The pages share section margins and text styles. Section headings
use a heavier weight than labels. Values and controls use the same
size as their labels. Supporting text uses a smaller style. The
keyword column uses the saved keywords and available space to set
its width. Long labels can wrap when you narrow the window.

Open settings from an audio or clipboard search to see that tool’s page.
Type `Appearance Settings`, `Search Settings`, `Device Settings`, or
`Permissions` to open those pages directly. Type `Confirmations` to
change when Air asks before it acts.

## Check the effect

Opening the launcher cancels a pending paste. The panel can take
keyboard input while the previous app still has focus. Checking that
app alone would leave a delayed paste active after you start a new search.

Open **Settings → Confirmations** or click the shield beside a command.
Air asks by default before it empties the Trash. Turn off **Empty Trash**
to send the request directly to Finder from a search or global shortcut.
Finder deletes the items permanently. For lock and sleep commands,
confirmation applies only to partial matches and custom keywords.

Use `quit` to find regular apps. Return requests a normal exit through
AppKit. The app can still ask to save changes. If only background
processes match, Return switches to the process search with the same
term. This step cannot stop a process.

Use `kill` to find an app or background process by name or PID. Air checks
the display name and the executable name. Click a result or press Return
to force termination. The result stores the intended action. Air discards
a pending click if the action changes for the same process.

**Quit Normally** controls the normal exit prompt. **Force Quit** controls
the prompt for `kill` and for ⌥ Return in `quit`. Both prompts start on.
Press Esc to cancel. A forced exit can discard unsaved work. Air checks
the process identity again and uses a kernel audit token to send SIGKILL.

For provider-specific behavior, see [audio routing](../workflows/audio-routing.md)
and [clipboard history](../workflows/clipboard-history.md). To check the
host and core together, see [build and test](../operations/build-and-test.md).
