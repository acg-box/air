---
type: Reference
title: Start using Air
description: Open Air, choose a direct keyboard shortcut, and locate the guide for a specific task.
tags: [quickstart, keyboard, macos]
verified:
  - by: openwiki/0.11.0
    at: 2027-01-01T06:25:05.625Z
sources:
  - id: openwiki-source-8037e2358a2c4f9b2c722a11
    resource: repo://AGENTS.md
  - id: openwiki-source-a2e4a66b67c689b4ff595fd1
    resource: repo://apps/mac/Clipboard/ClipboardHistory.swift
  - id: openwiki-source-01129ece1d3746b090d78d18
    resource: repo://apps/mac/Host/App.swift
  - id: openwiki-source-51a0c08d333cec5e33423622
    resource: repo://apps/mac/Host/Commands.swift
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
  - id: openwiki-source-fbe6edabdc4624df96dc35dd
    resource: repo://apps/mac/Hotkeys/HotkeyRecorder.swift
  - id: openwiki-source-cb1f2ccebcd5def1e70ea1a4
    resource: repo://apps/mac/Interface/Presentation.swift
  - id: openwiki-source-e038c3999dcff0604f442879
    resource: repo://apps/mac/Settings/AppearanceSettings.swift
  - id: openwiki-source-18cc3b0365e726625705149f
    resource: repo://apps/mac/Settings/AudioSettings.swift
  - id: openwiki-source-a465db0e78a6188a010c3bdd
    resource: repo://apps/mac/Settings/ConfirmationSettings.swift
  - id: openwiki-source-8f5efdf9c17c08b3f853e4a4
    resource: repo://apps/mac/Settings/DirectPaste.swift
  - id: openwiki-source-02c86059d7e93d5be1407a91
    resource: repo://apps/mac/Settings/KeywordSettings.swift
  - id: openwiki-source-d43491481d1ce065a0c892e2
    resource: repo://apps/mac/Settings/PermissionSettings.swift
  - id: openwiki-source-04bfe8cbc26e8b4bca4a91c3
    resource: repo://apps/mac/Settings/SettingsTheme.swift
  - id: openwiki-source-5b5fb812467d3cb3d1a288a0
    resource: repo://apps/mac/Settings/SettingsView.swift
  - id: openwiki-source-11028ed507172fdfd3426157
    resource: repo://apps/mac/Settings/ShortcutRow.swift
  - id: openwiki-source-f9a3eebf66e6a4e4ce701fe9
    resource: repo://apps/mac/Settings/ShortcutSettings.swift
  - id: openwiki-source-7285f07747726346ebe473e3
    resource: repo://apps/mac/Settings/ShortcutSetup.swift
  - id: openwiki-source-112da77e18ca80b5f113021e
    resource: repo://apps/mac/Tests/CommandSwitchTests.swift
  - id: openwiki-source-55ada0936eea57145ae356be
    resource: repo://apps/mac/Tests/HotkeyTests.swift
  - id: openwiki-source-f936d5a5efc50890dbf84ef8
    resource: repo://apps/mac/Tests/KeywordTests.swift
  - id: openwiki-source-4a4fadb997d6b4575d8316f8
    resource: repo://apps/mac/Tests/PasteTests.swift
  - id: openwiki-source-0ce9f9293bde8e2138eb12d3
    resource: repo://apps/mac/Tests/SearchEditingTests.swift
  - id: openwiki-source-c8b1a2a9f2113ec43d4066da
    resource: repo://Makefile.toml
  - id: openwiki-source-23775c3de52f3ab95a13cb8b
    resource: repo://README.md
generated: { by: "codex", at: "2027-01-01T06:25:05.625Z" }
---

# Start using Air

On a Mac with macOS 26 or later, [build and open the app](operations/build-and-test.md).
On first launch, confirm **⌘Space**, record a different shortcut, or
choose **Skip Shortcut**. To keep Spotlight on ⌘Space, choose another
key for Air. All additional global shortcuts start empty.

Review clipboard history, direct paste, and opening Air at login.
All three options start on. Choose **How permissions work** to see
what access each feature needs. On macOS 27.3 or later, click **Choose Apps**.
In **System & App Protection Override**, click **+**, add Air from
Applications, then choose the apps you paste into. On earlier versions,
click **Allow Direct Paste**.

After setup, copy text in another app. Choose **Always Allow** if macOS
asks. Open Air and type `clip`. Click a [history item](workflows/clipboard-history.md)
or press Return. Air copies the item first. With access to the previous
app, Air also pastes it there. After a permission prompt, choose the item
again or paste it yourself with ⌘V. To copy part of an item, select text
in the preview and click **Copy** or press ⌘C.

Type `permissions` or open **Settings → Permissions** to check access.
If macOS blocks an action, the message links to the same page.

Use your shortcut or choose **Open Air** from the menu bar icon.
Type an app name. Move the pointer to a row or press ↑ or ↓ to select
a result. Click it or press Return to open it. To locate an app or file,
press ⌘Return. You can also right-click the result or use the VoiceOver
**Show Menu** action, then choose **Show in Finder**. The **Reveal in
Finder** command must be on.

Try `15% of 80` to calculate a percentage, `60 mph to km/h` to convert a
speed, or `define apple` to look up a word. Press Return to copy a result.
To continue a calculation, press Tab or click **Continue**. For example,
type `21*2`, press Tab, then type `+1` immediately. The answer is `43`.

Use ⌘A, ⌘X, ⌘C, or ⌘V to edit text. Press ⌃A or ⌃E to jump to the
start or end of the field. Use ⌥← and ⌥→ to move by word. Hold Shift to
select text as you move. Press ⌘Z to undo a change.

## Go directly to a task

| Task | Type in Air | Guide |
| --- | --- | --- |
| Choose the system microphone | `in` | [Set the input priority](workflows/audio-routing.md) |
| Choose the system speakers | `out` | [Keep output independent](workflows/audio-routing.md) |
| Set camera priorities | `Device Settings` | [Choose a camera](workflows/audio-routing.md) |
| Review or forget offline devices | `Device Settings` | [Manage device history](workflows/audio-routing.md#manage-offline-devices) |
| Save and find earlier copies | `clip` | [Manage local history](workflows/clipboard-history.md) |
| Look up a word | `define apple` | [Choose a result](architecture/launcher.md) |
| Quit an app normally | `quit Safari` | [Check the effect](architecture/launcher.md#check-the-effect) |
| Force a process to stop | `kill` | [Check the PID](architecture/launcher.md#check-the-effect) |
| Change action prompts | `Confirmations` | [Choose which actions ask first](architecture/launcher.md#check-the-effect) |
| Empty the Trash | `empty` | [Change confirmation](architecture/launcher.md#check-the-effect) |

Press ⌘, or choose **Settings** from the Air menu bar icon. Press ⌘Q
to quit Air when the launcher or settings window has focus.

Use `quit` and Return to ask an app to exit normally. If only background
processes match, Return changes the search to `kill`. Check the name and
PID. In `kill`, click a result or press Return to force the process to stop.
Unsaved changes can be lost.

Open **Confirmations** or click the shield beside a command. **Force Quit**
controls both `kill` and ⌥ Return in `quit`. **Quit Normally** controls
Return in `quit`. Both prompts start on. Use **Turn All On** to restore
all prompts.

Press ⌘, to open Settings. Under **Launcher**, start with General,
Search, or Appearance. Under **Actions**, choose Shortcuts or Commands.
Find Clipboard and Devices under **Tools**. Permissions and
Confirmations are under **Privacy & Security**.

In **Shortcuts**, click the keyboard icon to record a shortcut.
Click an assigned shortcut to change it. Click **×** to clear it.
Air keeps editing keys available. If you try to assign a key such as ⌃A,
your current shortcut stays active.
Use ⌘F to search for an action. Choose **Listen** and press a shortcut
to find its current assignment.
If a key is unavailable, release it in the other app or choose a
different key.

In **Commands**, set a keyword, assign a shortcut, or turn off an action
in its row. **Disabled** lists the commands you turned off. Air keeps
their assignments but releases their shortcuts.

Dictionary uses `define` by default. Typing `df` can find the command.
For a direct lookup with `df apple`, replace `define` with `df`. Your
shortcut now inserts `df`.

In **General → Language**, follow macOS or select one of eight languages.
Air updates immediately. The same command keywords still work.

Use **General** to set startup, the menu bar icon, and the Dock icon.
The menu bar offers **Open Air**, **Settings**, and **Quit Air**.
Use **Settings → Clipboard** to pause or resume recording.
If you hide both icons, open Air from Applications. The launcher starts
at the center of the display that contains the pointer. Choose **Custom**
under **Launcher position** to drag the preview or use the sliders.

Type `pas` for Passwords and `clip` for Clipboard History. To use
`paste`, change the Clipboard History keyword in **Commands**. The new
keyword works in the launcher and in the **Shortcuts** and **Commands**
search fields. Changing it back to `clip` removes `paste` from all three.

Open **Search** to show 7 to 20 results at a time. The default is 7.
Air fits the list to the screen. You can press Return while the
highlight moves. Turn off **Select on hover** if you want
the selected row to stay in place when you move the pointer.
Scrolling it out of view selects the nearest visible result.
You can also pause learning or reset the saved ranking.

## Change the appearance

Type `Appearance Settings` and press Return. Choose **System** to
follow the light or dark mode of macOS. **Auto** uses neutral icons
that adapt to the mode. The cursor and selection use the Mac accent.
The glass reflects the background. You can also select one of
12 themes.
Settings follows the same palette. Glass and tint affect the launcher.
Choose **Regular** or **Clear** and adjust **Window tint**. Use
**Reset Glass** to restore Auto, Regular, and 35% tint. This keeps the
current light, dark, or system mode.

## Work on Air

Read [the search and dispatch path](architecture/launcher.md) before
changing command behavior. Use [build and test](operations/build-and-test.md)
to choose a focused check. The full `cargo make check` task runs
lints, formatting, and tests in order. It can change tracked files.

## Keep the guide current

When a decision changes, record its rationale on the page that owns it.
After implementation, check the behavior against the source and tests.
Use [the repository instructions](../AGENTS.md#project-knowledge) to update
affected pages through OpenWiki before delivery. Codex checks for missed
updates on Sundays.
