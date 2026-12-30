---
type: Workflow
title: Keep a preferred microphone connected
description: Configure separate input and output priorities and diagnose a device that does not stay selected.
tags: [audio, microphone, core-audio, preferences]
verified:
  - by: openwiki/0.11.0
    at: 2026-12-30T08:34:48.126Z
sources:
  - id: openwiki-source-16ad7bd613b78ce2e4eb9856
    resource: repo://apps/mac/Audio/AudioController.swift
  - id: openwiki-source-a7e31887b2d16b0d621e993e
    resource: repo://apps/mac/Audio/CoreAudioRouting.swift
  - id: openwiki-source-cb1f2ccebcd5def1e70ea1a4
    resource: repo://apps/mac/Interface/Presentation.swift
  - id: openwiki-source-18cc3b0365e726625705149f
    resource: repo://apps/mac/Settings/AudioSettings.swift
  - id: openwiki-source-02c86059d7e93d5be1407a91
    resource: repo://apps/mac/Settings/KeywordSettings.swift
  - id: openwiki-source-11028ed507172fdfd3426157
    resource: repo://apps/mac/Settings/ShortcutRow.swift
  - id: openwiki-source-f1180e536be95d117d82ff58
    resource: repo://apps/mac/Tests/AudioSelectionTests.swift
  - id: openwiki-source-4538fad8e25558f5605921af
    resource: repo://apps/mac/Tests/AudioTests.swift
  - id: openwiki-source-0906720ef476c8fe4fd7e795
    resource: repo://specs/architecture.md
generated: { by: "codex", at: "2026-12-30T08:34:48.126Z" }
---

# Keep a preferred microphone connected

Air starts without any pins. Open **Settings → Audio**. Under **Input**,
choose **Pin** on the current microphone or **Use & Pin** on the USB
microphone. You can also type `in` in Air, select a device, and press ⌘P.
Check for **Default · Pinned** in Settings. With multiple pins, the
number shows the priority.

To open the list directly, find **Audio Input** under **Keywords & Shortcuts**
on the Audio page. Use **+** to record a shortcut. Select `in` to change
the keyword.
The global shortcut and keyword lists show the same assignments.

Leave output unpinned if headphones should take over the speakers
automatically. Air controls the Mac defaults. A conferencing app can choose its own microphone.

Air lists the current device first among unpinned devices. **Use & Pin**
changes the default immediately. **Unpin & Switch** removes the current
pin and switches to the next available one.

## Add a fallback

Use **Pin as Fallback** to add an input to the end of the saved order.
If the earlier pins are offline, **Use & Pin as Fallback** selects that
input immediately. In **Settings → Audio**, use the arrows to change the
order. Air uses the first connected pin. If all pins disconnect, Air
leaves the Mac default alone. An offline pin keeps its position. You
can remove a pin even if the audio service is unavailable.

**Use & Pin First** requests a different default while a pin is active.
Air waits for the system to report the new device before it changes the
order. If the change fails, the previous order stays in effect. A change
made outside Air cannot reorder the pins.

If you select USB and immediately return to the built-in microphone,
the USB change can arrive late. Air watches for one second and corrects
each superseded choice once. This check does not create a pin.

## Check an unexpected switch

1. Compare the **Default** input with the first connected pin. Confirm that
   the call app uses the system default.
2. If Air reports a routing error, check for another audio manager and
   use **Refresh**. Air listens for device, default, service, and wake
   events. It checks again after connection and spaces out retries.
3. Reproduce a failure with the simulated routes in the
   [native tests](../operations/build-and-test.md). They cover delayed
   writes, lost notifications, reconnects, and competing switches.

Air saves device UIDs separately for input and output. It resolves a UID
again before a write because a hardware object number can be reused.
Return to the [keyboard guide](../quickstart.md).
