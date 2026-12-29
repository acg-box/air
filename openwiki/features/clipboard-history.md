---
type: Workflow
title: Manage local clipboard history
description: Understand what Air saves, how to find an earlier copy, and when a paste needs your help.
tags: [clipboard, privacy, sqlite, accessibility]
verified:
  - by: openwiki/0.11.0
    at: 2026-12-29T20:19:29.848Z
sources:
  - id: openwiki-source-5bb4a4428f86fe9ef3422757
    resource: repo://apps/mac/Clipboard/ClipboardContent.swift
  - id: openwiki-source-a2e4a66b67c689b4ff595fd1
    resource: repo://apps/mac/Clipboard/ClipboardHistory.swift
  - id: openwiki-source-c335d7c3b4865bbed20fcd30
    resource: repo://apps/mac/Clipboard/ClipboardStore.swift
  - id: openwiki-source-fa90abeb90f0033d0291d50a
    resource: repo://apps/mac/Host/Execution.swift
  - id: openwiki-source-3b51620a19f0a1b5b4a44763
    resource: repo://apps/mac/Host/Launcher.swift
  - id: openwiki-source-99041f0b0d12d0599efc48e1
    resource: repo://apps/mac/Interface/Panel.swift
  - id: openwiki-source-cb1f2ccebcd5def1e70ea1a4
    resource: repo://apps/mac/Interface/Presentation.swift
  - id: openwiki-source-63bd57d552ab25cab3f8a1cc
    resource: repo://apps/mac/Tests/ClipboardTests.swift
  - id: openwiki-source-64d51a77d627f4d89abc9113
    resource: repo://apps/mac/Tests/NativeTests.swift
  - id: openwiki-source-23775c3de52f3ab95a13cb8b
    resource: repo://README.md
generated: { by: "codex", at: "2026-12-29T20:19:29.848Z" }
---

# Manage local clipboard history

Press ⌃ ⌥ V and choose **Turn On Clipboard History**. Copy some text in
another app. Open history again and type part of the text or the source
app name. The first start and each resume skip the existing clipboard.

## Decide what to keep

Air can store text, images, and references to files. It checks the copy
for private or temporary markers and skips known password apps and
excluded sources. A secret in plain text can have no marker. Pause
recording or exclude the source app before you copy sensitive data.

History stays in a local SQLite database under
`~/Library/Application Support/Air/Clipboard`. Air restricts file
permissions and excludes the folder from backups. The database has no
separate encryption. Disabling recording keeps earlier copies. Use
**Clear History** to remove them.

## Find an item

Search ignores case, diacritics, and character width. Each term must
match. The list shows pinned items first, then recent copies. For large
histories a separate read-only connection can abandon an old query.
A write interrupts an active scan. Air retries a search that still
applies and discards any results from an older revision.

The list shows a short excerpt. When you stop on a long text entry, Air
loads its full text in the background. The preview scrolls to the match
and highlights the phrase when possible. The highlight does not select
text. Use ⌥↑ or ⌥↓ to scroll the preview. Select part of a preview and
press ⌘C to copy only that part. The selection stays when the same item
loads in full. A new item has its own scroll position and selection.

Use ⌘P to pin or unpin an entry. The default limits are 5,000 items and
30 days. The store also accounts for the space used by content and search
data. It removes old unpinned items first. If pins fill the limit, unpin
some entries to make space.

Use ⌘⌫ to delete one entry. The row disappears immediately, even during
a long search. The footer counts the entries you can still recover.
Press ⌘Z to restore recent deletions in reverse order. Air keeps up to 20 deleted
items or 32 MiB in memory. Each item expires after eight seconds. Editing
the query, closing the panel, or clearing history ends this recovery.

## Paste into the original app

Return restores the item to the clipboard. Direct paste requires
Accessibility permission and the intended foreground app. Air checks
that the clipboard has not changed before it sends the paste keystroke.
If Air only copies the item, switch to the target and press ⌘V.

For the search path, see [the launcher](../architecture/launcher.md).
Use a private pasteboard for [integration tests](../operations/build-and-test.md).
