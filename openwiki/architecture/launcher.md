---
type: Architecture
title: From a shortcut to a result
description: Trace an editable search across the Mac host, the Rust index, and the Native Shell list.
tags: [launcher, search, native-shell, keyboard]
verified:
  - by: openwiki/0.11.0
    at: 2026-12-29T20:37:18.971Z
sources:
  - id: openwiki-source-dac761adba5ff73245b6d290
    resource: repo://apps/mac/Actions/ProcessManager.swift
  - id: openwiki-source-01129ece1d3746b090d78d18
    resource: repo://apps/mac/Host/App.swift
  - id: openwiki-source-51a0c08d333cec5e33423622
    resource: repo://apps/mac/Host/Commands.swift
  - id: openwiki-source-fa90abeb90f0033d0291d50a
    resource: repo://apps/mac/Host/Execution.swift
  - id: openwiki-source-3b51620a19f0a1b5b4a44763
    resource: repo://apps/mac/Host/Launcher.swift
  - id: openwiki-source-062694f6e70bc999720cd220
    resource: repo://apps/mac/Interface/ResultList.swift
  - id: openwiki-source-64d51a77d627f4d89abc9113
    resource: repo://apps/mac/Tests/NativeTests.swift
  - id: openwiki-source-d5bf92c7f70da308dbe0a033
    resource: repo://packages/air-core/src/calculator.rs
  - id: openwiki-source-febbf5bdd4a2b2b621ff657e
    resource: repo://packages/air-core/src/calculator/number.rs
  - id: openwiki-source-122645cba3c770db7f28ad43
    resource: repo://packages/air-core/src/search.rs
  - id: openwiki-source-bfae76c84b534365a67ab03e
    resource: repo://packages/air-core/src/surface.rs
  - id: openwiki-source-0906720ef476c8fe4fd7e795
    resource: repo://specs/architecture.md
generated: { by: "codex", at: "2026-12-29T20:37:18.971Z" }
---

# From a shortcut to a result

A shortcut can put a command such as `df ` in the same field that accepts
an app name. The Mac host keeps the field editable. The user can replace
the prefix without leaving the panel.

## Choose a result

Rust checks installed names and aliases before it selects a command.
For example, an installed Find My can match its full name. A query such
as `find report` starts Finder search. The index also evaluates arithmetic.
Air learns how often and how recently you launch an app or choose an
eligible command. Air excludes destructive actions from this learning.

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

## Update the panel

AppKit owns the window, input method, and system actions. Native Shell
renders a virtual list. The host can send a selection change without
resending row text. Each replacement list gets a generation number.
A click from an earlier generation cannot activate the new occupant of
the same index.

Settings use a separate compact panel with scrollable forms. This keeps
a window manager from treating preferences as a resizable document.

## Check the effect

Air asks for confirmation before it empties the Trash or stops a process.
Esc cancels the pending action. A normal app quit lets the app handle
unsaved work. Before it sends a process signal, Air checks the process
identity again and uses the kernel audit token. Do not retry with a
numeric PID alone if the process has changed.

For provider-specific behavior, see [audio routing](../features/audio-routing.md)
and [clipboard history](../features/clipboard-history.md). To check the
host and core together, see [build and test](../operations/build-and-test.md).
