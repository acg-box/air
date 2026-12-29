---
type: Reference
title: Start using Air
description: Open Air, choose a direct keyboard shortcut, and locate the guide for a specific task.
tags: [quickstart, keyboard, macos]
verified:
  - by: openwiki/0.11.0
    at: 2026-12-29T20:37:18.971Z
sources:
  - id: openwiki-source-01129ece1d3746b090d78d18
    resource: repo://apps/mac/Host/App.swift
  - id: openwiki-source-fa90abeb90f0033d0291d50a
    resource: repo://apps/mac/Host/Execution.swift
  - id: openwiki-source-24547b275fdef62e7c5d52e8
    resource: repo://apps/mac/Host/Preferences.swift
  - id: openwiki-source-c8b1a2a9f2113ec43d4066da
    resource: repo://Makefile.toml
  - id: openwiki-source-23775c3de52f3ab95a13cb8b
    resource: repo://README.md
generated: { by: "codex", at: "2026-12-29T20:37:18.971Z" }
---

# Start using Air

On a Mac with macOS 26 or later, [build and open the app](operations/build-and-test.md).
Press ⌥ Space and type an app name. Press Return to open it. You can
also type `15% of 80` to see a result, `60 mph to km/h` to convert a
speed, or `df apple` to look up a word. For a calculation, press Tab to
continue or Return to copy the displayed value.

## Go directly to a task

| Task | Default shortcut | Guide |
| --- | --- | --- |
| Choose the system microphone | ⌃ ⌥ I | [Set the input priority](features/audio-routing.md) |
| Choose the system speakers | ⌃ ⌥ O | [Keep output independent](features/audio-routing.md) |
| Save and find earlier copies | ⌃ ⌥ V | [Enable local history](features/clipboard-history.md) |
| Look up a word | ⌃ ⌥ D | [Choose a result](architecture/launcher.md) |
| Quit a process | ⌃ ⌥ K | [Check the effect](architecture/launcher.md) |

If a shortcut is unavailable, right-click the paper plane in the menu
bar and open **Settings → Shortcuts**. Assign a different key or release
the shortcut in the other app. Use ⌘, to open settings from the panel.

## Work on Air

Read [the search and dispatch path](architecture/launcher.md) before
changing command behavior. Use [build and test](operations/build-and-test.md)
to choose a focused check. The full `cargo make check` task runs the type
check, lints, formatting, and tests in order. It can change tracked files.
