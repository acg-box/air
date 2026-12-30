---
type: Workflow
title: Manage local clipboard history
description: Understand what Air saves, how to find an earlier copy, and when a paste needs your help.
tags: [clipboard, privacy, sqlite, accessibility]
verified:
  - by: openwiki/0.11.0
    at: 2026-12-30T08:45:15.618Z
---

# Manage local clipboard history

Keep **Save clipboard history** on during setup. Copy some text in
another app. Open Air, type `clip` and add part of the text or the source
app name. Starting or resuming recording skips the current clipboard.

## Decide what to keep

Open **Settings → Clipboard**. Set a switch and a retention period
for each type. Assistive input can use the default action on each
recording switch, the direct paste switch, and the setup switches.

Choose **How permissions work** during setup. Air shows the settings for
the switches you selected. Later, open **Settings → Permissions** to check
the current state. On the first copy after setup, choose **Always Allow**
if macOS asks. Air appears in **Paste from Other Apps** after that request.
If the policy is **Ask** or **Always Deny**, Air skips new items. Choose
**Permissions** in the results. In **Paste from Other Apps**, set Air to
**Always Allow**, then make a new copy.

An empty history suggests only the types you chose. For example,
if you keep only images, Air suggests copying an image in another app.
If you turn off every type, Air explains that it will save no new
copies. Turn one type back on to capture future copies. To suspend
all recording without changing the selected types, choose **Pause**.
Use **Resume** at the top of Clipboard settings to start again.

New profiles keep text for 30 days, images for 7 days,
and file links for 7 days. Existing histories keep their old limit,
including the previous 30-day default. **No time limit** removes age
expiry for that type. Count and storage limits still apply.

Air saves local file links. It skips the entire selection if a link
points to a remote host, a hidden path, a common temporary location,
or a recognized credential filename. Moving a file can break its link.
The filter checks the URL and the pasteboard metadata without reading
the file. It cannot identify every sensitive file.

Air checks the copy for private and temporary markers. It skips known
password apps and excluded sources. A secret in plain text can have no
marker. Pause recording or exclude the source app before you copy
sensitive data.

History stays in a local SQLite database under
`~/Library/Application Support/Air/Clipboard`. Air restricts file
permissions and excludes the folder from backups. The database has no
separate encryption. Expiry runs at startup and hourly, including while
recording is off. Use **Clear History** to remove items sooner.

## Find an item

In **Settings → Clipboard**, you can change the shortcut and keyword
for this search. Use the arrow keys to select a row. By default, the
selection also follows the pointer. You can turn off **Select on hover**
in **Settings → Search**.
The list uses small thumbnails. The selected image has a separate
preview of up to 768 pixels. Air centers it below the source and time,
keeps its proportions, and respects image rotation. A small image
stays at its own size. Copy restores the original image.

Use the image label from the selected language. For example, in Simplified
Chinese, `clip 图像 1536` and `clip Image 1536` find the same saved image
by its dimensions. A language change leaves the original content intact.

Search ignores case, diacritics, and character width. Each term must
match. The list shows pinned items first, then recent copies. For large
histories a separate read-only connection can abandon an old query.
A write interrupts an active scan. Air retries a search that still
applies and discards any results from an older revision.

The list shows a short excerpt. When you stop on a long text entry, Air
loads its full text in the background. The preview scrolls to the match
and highlights the phrase when possible. The highlight does not select
text. Use ⌥↑ or ⌥↓ to scroll the preview. Select part of a preview and
press ⌘C or click **Copy**. Air copies only the selection and keeps the
panel open, even with direct paste off. The selection stays when the same
item loads in full. A new item has its own scroll position and selection.

Use ⌘P to pin or unpin an entry. Pinning prevents expiry. Unpinning
starts a new retention period. The default item limit is 5,000.
Air also limits content and search data to 256 MiB. It removes old
unpinned items first. If pins alone exceed a reduced item limit, Air
keeps the selected item pinned. Increase **Maximum items** to free space.

If text is selected in the search field, ⌘⌫ deletes that text. With
no text selected, ⌘⌫ deletes one history entry. The row disappears
immediately, even during a long search. After the last match disappears,
another press leaves the query intact.

The footer counts entries you can still recover. Press ⌘Z to restore
recent deletions in reverse order before you undo a query edit. Air keeps
up to 20 deleted items or 32 MiB in memory. Each item expires after eight
seconds. Editing the query, closing the panel, or clearing history ends
this recovery.

## Paste into the original app

Click a history row, press Return, or use the numbered shortcut on
a row. Air first copies the original item, then pastes it into the
previous app if **Paste directly** is on. This setting starts on.
The item stays on the clipboard. To copy it without pasting, use
⌘C with no text selected.

**Allow Paste…** means Air needs access to the destination app.
Choose the item to request access. Air keeps the copy and does not
repeat the paste after permission changes. Choose the item again
or use ⌘V in the intended field.

In setup or **Settings → Clipboard**, select **Choose Apps** on macOS
27.3 or later. In **System & App Protection Override**, click **+**.
Add Air from Applications. Select **Choose Apps** and allow the apps
you paste into. On earlier versions, click **Allow Direct Paste** and
follow the system prompt.

If Air cannot paste because the app needs permission, use
**Settings → Permissions** in the message. The copy stays available for ⌘V.

With **Selected apps** access, Air checks the target app and uses its
standard **Paste** menu command. A custom command can use ⌘V, so Air
checks the menu action and its owner. **Ready** means Air can post
a paste keystroke using your current keyboard layout.

Air checks that the previous app has focus and the clipboard still holds
the restored item. Opening the launcher again cancels a pending paste.
If the app lacks the standard command or you skipped permission,
return to the intended field before you press ⌘V.

When **Paste** appears next to ↩, Return sends the item to the other app.
With direct paste off, Return copies the whole item. Both actions close
the launcher quietly on success. If a requested paste cannot start, Air
can suggest ⌘V. When the other app takes too long to answer a paste
request, check its window before you paste again.

For the search path, see [the launcher](../architecture/launcher.md).
Use a private pasteboard for [integration tests](../operations/build-and-test.md).
