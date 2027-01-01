---
type: Workflow
title: Keep a preferred microphone connected
description: Set independent priorities for microphones, speakers, and cameras and check which device wins.
tags: [audio, microphone, camera, continuity, core-audio, preferences]
verified:
  - by: openwiki/0.11.0
    at: 2027-01-01T06:25:05.625Z
sources:
  - id: openwiki-source-16ad7bd613b78ce2e4eb9856
    resource: repo://apps/mac/Audio/AudioController.swift
  - id: openwiki-source-3badd33e572db54fcc1c8a83
    resource: repo://apps/mac/Audio/CameraRouting.swift
  - id: openwiki-source-a7e31887b2d16b0d621e993e
    resource: repo://apps/mac/Audio/CoreAudioRouting.swift
  - id: openwiki-source-260aaa016a8669f4fc08f426
    resource: repo://apps/mac/Audio/DeviceHistory.swift
  - id: openwiki-source-fbe6edabdc4624df96dc35dd
    resource: repo://apps/mac/Hotkeys/HotkeyRecorder.swift
  - id: openwiki-source-cb1f2ccebcd5def1e70ea1a4
    resource: repo://apps/mac/Interface/Presentation.swift
  - id: openwiki-source-cc2ee959d37aec9cdb5e24b2
    resource: repo://apps/mac/Settings/ActionGroups.swift
  - id: openwiki-source-18cc3b0365e726625705149f
    resource: repo://apps/mac/Settings/AudioSettings.swift
  - id: openwiki-source-a465db0e78a6188a010c3bdd
    resource: repo://apps/mac/Settings/ConfirmationSettings.swift
  - id: openwiki-source-11c50f7fc4c6644f4b1918fc
    resource: repo://apps/mac/Settings/DeviceHistorySettings.swift
  - id: openwiki-source-11028ed507172fdfd3426157
    resource: repo://apps/mac/Settings/ShortcutRow.swift
  - id: openwiki-source-f1180e536be95d117d82ff58
    resource: repo://apps/mac/Tests/AudioSelectionTests.swift
  - id: openwiki-source-4538fad8e25558f5605921af
    resource: repo://apps/mac/Tests/AudioTests.swift
  - id: openwiki-source-58ec78408baa6d7e1bb64a2b
    resource: repo://apps/mac/Tests/DeviceHistoryTests.swift
  - id: openwiki-source-0906720ef476c8fe4fd7e795
    resource: repo://specs/architecture.md
generated: { by: "codex", at: "2027-01-01T06:25:05.625Z" }
---

# Keep a preferred microphone connected

Air starts without any pins. Open **Settings → Devices**. Under **Input**,
choose **Pin** on the current microphone or **Use & Pin** on the USB
microphone. You can also type `in` in Air, select a device, and press ⌘P.
Look for **Default** next to the active device. The numbers in
**Priority order** show which device Air tries first.

To open the list directly, find **Audio Input** under **Keywords & Shortcuts**
on the Devices page. Click the keyboard icon to record a shortcut.
Select `in` to change the keyword. Shortcuts and Commands show the
same assignments under **Devices**.

To use Bluetooth headphones with the USB microphone, keep the microphone
first under **Input**. Under **Output**, pin the headphones, the display,
then the built-in speakers. If you remove the headphones, the display
takes over. Reconnect them to restore the first choice. A conferencing
app can choose its own microphone.

Air lists the current device first among unpinned devices. **Use & Pin**
changes the default immediately. Removing the current pin switches to
the next available one.

## Add a fallback

Use **Pin as Fallback** to add an input to the end of the saved order.
If the earlier pins are offline, **Use & Pin as Fallback** selects that
input immediately. In **Settings → Devices**, drag a row or use the
arrows to change the order. Air uses the first connected pin. If all pins disconnect, Air
leaves the Mac default alone. An offline pin keeps its position. You
can remove a pin even if the audio service is unavailable.

**Use & Pin First** requests a different default while a pin is active.
Air waits for the system to report the new device before it changes the
order. If the change fails, the previous order stays in effect. A change
made outside Air cannot reorder the pins.

If you select USB and immediately return to the built-in microphone,
the USB change can arrive late. Air watches for one second and corrects
each superseded choice once. This check does not create a pin.

## Manage offline devices

Air remembers devices it observes on this Mac. Expand **Unpinned offline
devices** to check the last known date. A previously saved pin can lack
a date until Air sees it again. Pin a device while it is offline to
reserve a place in the order. Use the trash button to forget a device
in the selected list.

Choose **Manage** to review unpinned offline devices across all three
lists. Select an age or **Any time** and check the names before you
clear them. Air checks eligibility again before removal. Connected
devices and pins stay in place. Auto-cleanup defaults to 180 days.
Choose 30 or 90 days to shorten the period, or **No time limit** to
turn off automatic cleanup.

When macOS reports a new calendar day, Air refreshes the input, output,
and camera lists. It checks offline history against the retention period
as each list updates.

Open **Settings → Confirmations → Devices** to choose which changes need
a second step. Forgetting one device, clearing offline history, shortening
the retention period with expired entries, and resetting the device
preferences each have a switch.

**Reset Device Preferences** clears all three orders and their history,
restores the 180-day period and leaves device selection to macOS.
Connected devices reappear. All changes stay in Air. The Bluetooth
pairings on the Mac stay intact.

## Choose a camera

Open **Camera** to set an independent order. Air uses AVFoundation to
discover cameras and Core Media I/O to change the default. A suspended
camera keeps its place until it becomes available. Apps that use their
own camera settings can ignore the default.

An iPhone can appear as a Continuity camera or microphone. Air does
not open a stream to keep the phone awake. The first connection can
take time.

## Check an unexpected switch

1. Compare the **Default** input with the first connected pin. Confirm that
   the call app uses the system default.
2. If Air reports a routing error, check for another audio manager and
   use **Refresh**. Air listens for device, default, service, and wake
   events. It checks again after connection and spaces out retries.
3. Reproduce a failure with the simulated routes in the
   [native tests](../operations/build-and-test.md). They cover delayed
   writes, lost notifications, reconnects, and competing switches.

Air saves device UIDs separately for input, output, and camera. It resolves a UID
again before a write because a hardware object number can be reused.
Return to the [keyboard guide](../quickstart.md).
