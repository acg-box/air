---
type: Architecture
title: From a shortcut to a result
description: Trace an editable search across the Mac host, the Rust index, and the Native Shell list.
tags: [launcher, search, native-shell, keyboard]
verified:
  - by: openwiki/0.11.0
    at: 2026-12-30T08:45:15.618Z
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
action ID. The host checks for duplicate keywords and submits the whole
table with the current app index. A shortcut inserts the configured keyword.
During an upgrade the host reserves each action’s first valid word before
it fills gaps in older settings.

Typing `df` ranks `define` by letters in order. Adding a space can enter
the tool when one abbreviation is strongest. A custom keyword keeps its
argument even if the phrase matches a search label. Rust first checks for
an exact app name.
For example, an installed Find My can match its full name. A query such
as `find report` starts Finder search. The index also evaluates arithmetic.
Air learns how often and how recently you launch an app or choose an
eligible command. Air excludes destructive actions from this learning.
Turn off **Learn from selections** to stop updates and ignore the saved
ranking. Turn it back on to use that ranking again. **Reset Learning**
deletes it.
If a file search fails, **Try Again** keeps the query and search mode.

The host starts the selected provider. The search revision changes on each
edit. A delayed dictionary, process, or file result must still belong to
the displayed revision. When the app inventory changes, the host checks
whether the current text now selects a different provider.

For a partial expression such as `23*14+`, the calculator keeps a
single row until the next operand arrives. Copy uses the short display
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
shortcuts to the field even when another app owns the main menu. Only
the caret moves between frames. Text changes immediately. Composition,
VoiceOver, and Reduce Motion use the standard caret.

## Update the panel

AppKit owns the window, input method, and system actions. Native Shell
renders a virtual list. The host can send a selection change without
resending row text. A click anywhere on the row activates it. The host
accepts a queued click after a redraw only if the targets stayed in the
same order. A reused row ID alone does not identify a target. Apps and
files provide **Show in Finder** through a native menu and ⌘Return.

By default, the pointer selects a result after 55 ms and updates its
preview. A key press, click, exit, or new list cancels a pending change.
Turn off **Select on hover** in Search to keep the keyboard selection.
A click still runs the action.
Thumbnails load into the existing rows. Results, text previews, setup
and settings use a four-point scroll thumb with a wider drag area.
The scroll bar follows the system visibility setting.

The panel opens in the center of the visible area on the display under
the pointer. Custom positions use percentages of the available travel.
The default panel fits seven 36-point rows in 560 by 305 points.
**Visible results** sets a limit of five to nine rows. Before Air learns
any choices, it can fill nine rows with Finder, Safari, System Settings,
Terminal and five tools. Longer searches can scroll. App and command
searches omit the footer and its separator. Contextual actions, warnings
and confirmations can add 31 points below the list without moving the
search field. Each action and its key form one button.

A single contour clips the glass and the tint. Auto uses the system
accent. The host passes the active theme colors to the list. Increase Contrast uses system colors instead. App
icons use the Mac appearance in every theme.

The Dock and menu bar can be hidden independently. Opening Air from
Applications brings up the launcher even if both icons are hidden.
In General, expand **Menu bar tools** to select the commands to show.
After setup, Open Air, Settings, and Quit Air stay in the menu.
Air centers the hummingbird across its three glass layers. The Dock
source leaves 224 units on all sides of a 1024-unit square. The
18-point menu bar template leaves one point on each side. macOS
sets its color.

Settings has eight pages in a resizable window. The sidebar stays in
place when you scroll. The pages share a section layout. A single-line
row needs 32 points and can grow to fit a longer translation.
Open settings from an audio or clipboard search to see that tool’s page.
Type `glass` for Appearance, `ranking` for Search, or `permissions` to
check access.

## Check the effect

Opening the launcher cancels a pending paste. The panel can take
keyboard input while the previous app still has focus. Checking that
app alone would leave a delayed paste active after you start a new search.

Air asks for confirmation before it empties the Trash or stops a process.
Esc cancels the pending action. A normal app quit lets the app handle
unsaved work. Before it sends a process signal, Air checks the process
identity again and uses the kernel audit token. Do not retry with a
numeric PID alone if the process has changed.

For provider-specific behavior, see [audio routing](../features/audio-routing.md)
and [clipboard history](../features/clipboard-history.md). To check the
host and core together, see [build and test](../operations/build-and-test.md).
