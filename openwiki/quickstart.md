---
type: Reference
title: Start using Air
description: Open Air, choose a direct keyboard shortcut, and locate the guide for a specific task.
tags: [quickstart, keyboard, macos]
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
asks. Open Air and type `clip`. Click a [history item](features/clipboard-history.md)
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
**Show Menu** action, then choose **Show in Finder**.

Try `15% of 80` to calculate a percentage, `60 mph to km/h` to convert a
speed, or `df apple` to look up a word. For a calculation, press Tab to
continue or Return to copy the displayed value.

Use ⌘A, ⌘X, ⌘C, or ⌘V to edit text. Press ⌃A or ⌃E to jump to the
start or end of the field. Use ⌥← and ⌥→ to move by word. Hold Shift to
select text as you move. Press ⌘Z to undo a change.

## Go directly to a task

| Task | Type in Air | Guide |
| --- | --- | --- |
| Choose the system microphone | `in` | [Set the input priority](features/audio-routing.md) |
| Choose the system speakers | `out` | [Keep output independent](features/audio-routing.md) |
| Save and find earlier copies | `clip` | [Manage local history](features/clipboard-history.md) |
| Look up a word | `df apple` | [Choose a result](architecture/launcher.md) |
| Quit a process | `axe` | [Check the effect](architecture/launcher.md) |

Press ⌘, or choose **Settings** from the Air menu bar icon. Press ⌘Q
to quit Air when the launcher or settings window has focus.

In **Shortcuts**, click **+** to record a shortcut for an action.
Click an assigned shortcut to change it. Click **×** to clear it.
Air keeps editing keys available. If you try to assign a key such as ⌃A,
your current shortcut stays active.
Use ⌘F to search for an action. Choose **Listen** and press a shortcut
to find its current assignment.
If a key is unavailable, release it in the other app or choose a
different key.

In **Keywords**, set one English keyword for each action. For example,
the default for Dictionary is `define`. Type `df` to find it. The letters
match in order. Add a space and a word to look it up. If you change
the keyword to `lookup`, the shortcut inserts `lookup` instead.

In **General → Language**, follow macOS or select one of eight languages.
Air updates immediately. The same command keywords still work.

Use **General** to set startup, the menu bar icon, and the Dock icon.
Expand **Menu bar tools** to choose the commands in the menu.
If you hide both icons, open Air from Applications. The launcher starts
at the center of the display that contains the pointer. Choose **Custom**
under **Launcher position** to drag the preview or use the sliders.

Open **Search** to show five to nine results at a time. Air shows seven
by default. Turn off **Select on hover** if you use the keyboard and want
the selected row to stay in place when you move the pointer. You can also
pause learning or reset the saved ranking.

## Change the appearance

Type `glass` and press Return. In **Appearance**, use **Auto** for
the Mac accent and adaptive background, or select one of 12 themes.
Choose **Regular** or **Clear** and adjust **Window tint**. Use
**Reset Glass** to restore Auto, Regular, and 35% tint. This keeps the
current light, dark, or system mode.

## Work on Air

Read [the search and dispatch path](architecture/launcher.md) before
changing command behavior. Use [build and test](operations/build-and-test.md)
to choose a focused check. The full `cargo make check` task runs the type
check, lints, formatting, and tests in order. It can change tracked files.
