# Air on macOS

## Open the target in one step

Keep one search field in one panel. A global shortcut and a keyword can
start the same search. Keep the keyword editable. Do not require a category
menu. Keep confirmations next to the affected resource. Do not run a
destructive action on the keystroke that opens its confirmation.

Use the built-in commands first. A plug-in runtime would add distribution
and permission boundaries without improving these tasks.

Use stable command IDs for shortcuts and ranking. Give each action one
English keyword. Rust supplies the defaults. Save only changed values.
When migrating older lists, reserve the first valid English keyword per
action before filling any gaps. If another active command already uses
`kill`, keep its assignment. Give Kill Process the first available
keyword in the sequence `kill2`, `kill3`, and so on. Reject duplicates
before saving. Replace the search index and keyword table together.

Rank exact names, word prefixes, initials, and ordered letter matches.
Give the localized and original names of an app the same prefix weight.
Start a loose abbreviation at a word boundary. Accept a continuous
substring anywhere in the name. Match generated pinyin spellings and
their initials by prefix only. Otherwise a few scattered letters can
suggest an app with no visible connection to the query.
Let frequency change the order of close matches. Apply the default priority
to direct matches. Search the displayed launcher and Settings titles in
English and the current language, plus the configured keyword. Exclude
hidden synonyms from all three search fields. For example, `pas` can
find Passwords. Clipboard History only uses `paste` if the user assigns it.

Use fuzzy matches to rank results. Require the exact active keyword to
route an argument. Dictionary starts with `define`. Only an explicit
change to `df` routes `df apple` to Dictionary. Give an exact installed
app name priority. Ask by default before a partial match or custom
keyword interrupts the session. Keep a separate switch for each of
Lock Screen, Sleep Mac, and Sleep Displays. Preserve the direct path
for exact titles, unchanged default keywords, and global shortcuts.

Ask before emptying the Trash by default. Use one preference for
search results and the global shortcut. If the user turns it off,
send the request directly to Finder. Keep the command enable switch
and process termination confirmations independent of this preference.

Use the same confirmation preferences in the launcher, the Confirmations
page, and each command's shield. Base the choice on the operation.
Use separate choices for normal and forced exits. In `quit`, list regular
apps. Return asks the app to quit. Option-Return requests a forced exit.
In `kill`, include eligible background processes. Match the app name,
executable name, or PID. Bind forced termination to the result so a
click, Return, and a numbered shortcut all use the same action. Reject
queued clicks if the action changes for the same process.

A normal app quit can offer to save changes. An unresponsive process
can ignore SIGTERM. Use SIGKILL with an audit token for forced exits.
Recheck the owner, start time, and command before acting. If an app
search only matches background processes, offer to change the search
using the active process keyword. This action only changes the field.
Hide this option when Kill Process is disabled.

Start all prompts on and retain the previous Empty Trash preference.
Allow users to restore all prompts in one step. An opt-out skips only
the extra prompt. Keep required choices such as the scope of clipboard
cleanup and keep system permission requests.

Store disabled command IDs separately. Only active commands own a keyword
or global shortcut. Retain assignments across restarts and check for
conflicts before reactivation. Rebuild the active index and invalidate
pending results and confirmations when a command changes. Apply the same
switches to fallback results, file and calculator syntax, and contextual
actions. Keep clipboard recording and device priorities independent of
the commands that show them.

## Change the interface language

Use the same `interfaceLanguage` preference and language identifiers as
rsnap. Remove the override to follow macOS. Compile Xcode string catalogs
into language bundles for the app and the integration tests. Resolve the
selected bundle once per change. Refresh AppKit menus, SwiftUI settings,
and the command index together. Keep the English command names searchable
in every language. Do not translate shortcuts, keywords, copied content,
or device names. Let macOS choose the language of system dialogs.

## Choose the first shortcut

Suggest ⌘Space for Open Air. Leave every other global shortcut empty.
Ask the user before registration because Spotlight or another launcher
can already use the key. Offer a different key or access from the menu
bar. Do not change system shortcuts or another app’s settings.

Keep the first choice in the existing shortcut map. An empty map means
that the user chose the menu bar. A missing map means setup is pending.
Keep existing assignments, including cleared shortcuts. A failed attempt
must leave the old binding or the pending setup intact. Login must not
interrupt the user with setup. Show it on the next manual open.

Use the same shortcut assignments on each feature page and in the
searchable list. While Listen is active, divert registered combinations
to the search field. Keep standard editing, window, and result shortcuts
local, including line and word movement with and without Shift.
A global registration can intercept an action before the panel
receives it. Flag conflicting saved shortcuts and keep their values.
Treat the Dock and menu bar as independent choices. Opening the app
from Applications must work with both icons hidden and no global shortcut.

Offer clipboard history, direct paste, and launch at login by default.
Wait for the first choice before starting capture or changing the login
item. Use the main app service to register for login. Show the service
status, including any pending macOS approval. Read the status again when
the user returns from System Settings. Keep a later opt-out across launches.

## Separate search from system access

Use Rust for query interpretation, ranking, calculations, and the
[Native Shell](https://nsh.dev/docs/rust/) result list. Embed the Rust
surface in an AppKit panel. Use a single macOS text editor to preserve
input methods and standard editing commands. Use the system glass material
for the panel and system controls for preferences. Use an Icon Composer
document to let macOS render the Dock icon for each appearance.

Use the same hummingbird in the Dock and menu bar. Its raised wing and
forked tail suggest speed. Center the three glass layers as one mark
with 224 units of padding on each side of the 1024-unit canvas. Adjust
the beak and tail for the 18-point menu bar template. Leave one point
on each side and let macOS set the color.

Keep the native field editor in charge of text, selection, and marked
text. The nonactivating panel must handle editing shortcuts even when
another app owns the main menu. Move only the visible caret between
positions. Keep input immediate and use the standard caret during input
composition, with Reduce Motion, or with VoiceOver. Clear the undo stack
when the panel closes to keep old queries out of a new search.

Use one validated field edit for Tab and the corresponding button.
Keep the editor, selection, and undo history. Do not replace marked
text. A second Tab on the same value moves the caret to the end without
adding an edit. Keep an explicit retry available for a failed search.

Apply the result and its action before the animation starts. Use
fixed-width digits for answers and move only the labels that changed.
Keep the calculator buttons in place and disable them between operands.
Animate the live field without storing a copy of the previous text.
Skip these transitions with Reduce Motion or VoiceOver.

Keep AppKit objects, permissions, and device handles in the Mac host.
Send the list only the text and image references it needs for display.
Recheck the selected item before acting on a response from the view.
Record launches and appearance changes only after they succeed. Keep
usage counts on the Mac. Do not store queries in the ranking model.
With learning off, ignore saved counts and do not record new ones.
Keep saved counts until the user resets them. Apply the empty query limit
in the Mac host. If there are too few learned and default results, add
running apps, then tools and settings, without duplicates. Do not add
direct system actions as fallbacks. A search can return more results
to scroll.

Prepare the empty search in the hidden panel so that the field and
suggestions can appear together. Clear old results on dismissal before
preparing the next list. Never wait for rows before accepting input.
Reuse the prepared rows only when their content and targets still
match. Keep them hidden if a shortcut opens another tool.

Keep a partial expression in the calculator while the user types.
Show and copy a short decimal result. Keep a reduced fraction across
operations and Tab when the quotient has no exact decimal representation.
For example, Tab continues `1/3` as `(1/3)`, so multiplication by three
gives exactly one. Group negative results too, so a power applies to the
full result. Keep the numerator and denominator within the decimal
input range. Use checked decimal arithmetic if the fraction exceeds this
limit. When possible, keep that expression in parentheses on Tab to
preserve the calculation. Limit the length and depth of typed and
generated expressions to bound the work for each keystroke.

Keep a square or cube root with its argument until a matching power
can cancel it. Use `≈` for a rounded preview and `=` for a result that
fits the display. Keep the symbol separate from the text that Air copies.

Use **Air** for the product name in the interface. Use the same text
styles in setup, settings, and their sheets. Set the page title in
semibold Title 2. Use Body for navigation, row labels, values, and
controls. Use semibold Body for section headings and monospaced Body
for editable keywords. Reserve Callout for supporting text. Keep values
as legible as their labels. Wrap long labels or move actions to the
next line before reducing the space for the device name. Start with an
840 × 628 point window and remember the frame after a resize. Allow a
680 × 440 point window on small displays. Size the keyword column from
the saved values and available width so it stays still during a search.

Group the glass sidebar by task. Put Launcher first, then Actions,
Tools, and Privacy & Security. Give each group a heading so users can
scan the sidebar even at the minimum window height. Use the same action
order in Shortcuts and Commands. Keep this display order independent
of shortcut registration so navigation changes cannot affect conflicts.
Put frequent controls first and cleanup or reset actions last.

Use shared margins,
subtle section backgrounds, and aligned control columns. Use the active
launcher palette for Settings, its controls, and its previews. Keep the
settings canvas opaque so launcher tint cannot reduce legibility. Use
the system accent in Auto and system colors for increased contrast. Show the launcher position on miniature displays.
Let users drag the custom preview or use the sliders for precise changes.
Allow compact rows to grow for help text and long labels. Fit each
shortcut control to its keys. Keep one native recorder mounted until
capture ends. Show the keyword, shortcut, and switch on one row in
Commands and on the related feature pages. Use one search field style
and align each permission status and button with its description.
Keep only Open Air, Settings, and Quit Air in the menu bar after setup.
The launcher and shortcuts provide direct access to the tools. Keep
Pause and Resume next to the recording controls in Clipboard settings.

## Preserve the app identity and explain permissions

Keep the bundle identifier `box.acg.air` and use a stable Developer ID
Application signature for installed updates. Compare the designated
requirements of the new and installed apps in both directions. macOS
uses that identity when it evaluates prior consent. An ad hoc build is
suitable for isolated tests. Its identity changes with the binary.

Show permission guidance during setup and in Settings. Use the current
setup choices until the user saves them. Check clipboard policy without
reading content. Check Apple Events access without requesting consent or
starting Finder or System Events. An unavailable target has unknown
access. Let the first requested action trigger the system prompt. Offer
the Permissions page for recovery and recheck when Air becomes active.

For clipboard history, macOS lists Air in Paste from Other Apps only
after the first request. Explain that request for a new installation.
If the policy is Ask or Always Deny, stop polling for content and show
how to set Always Allow. Check the policy before reading new content.

## Keep the launcher legible

By default, fit seven regular results in a panel 560 points wide and
305 points high. Let users choose 7 to 20 rows. Use fewer if necessary
to fit the visible screen. Keep number shortcuts on the first nine.
Native Shell provides the 36-point row height to AppKit. Align the search
icon and text with the result icons and titles. Clip the material and the
tint to one continuous contour. Keep the labels opaque as the user
changes the background opacity. Show the tint at its configured opacity
from the first frame. Fading the entire canvas briefly exposes the glass
along the top edge. Limit fades to individual controls and previews.

Center the initial panel in the visible area on the pointer's display.
For custom positions, save percentages of the available travel in each
direction. This keeps the whole panel on screens of different sizes.
Reserve space for pending results when a command starts a lengthy scan.

Omit the footer and its separator during app and command search. Reserve
31 more points for specific actions, status, warnings, or confirmation.
Keep the search field in place when the height changes. Provide **Show
in Finder** through ⌘Return and the native context menu for apps and
files. Check the generation and the result type before acting on a menu
selection so that a later query cannot change the target.

Set the result viewport to the final row count before the bottom edge
of the panel moves. Start a new resize at the current height. Stop at
the target or when the panel closes. If a resize would move a row under
the pointer, place the panel immediately and fade in the new preview.

Move one highlight behind the results. Change the selected action and
its accessibility state immediately. On a second move, start at the
current position. Use the scroll view's live offset as the keyboard
crosses an edge. Let manual scrolling move the highlight with its row.
When that row leaves the viewport, select the nearest fully visible
result. This keeps the preview and Return action on a visible item.
Do not change the selection as a result of a keyboard animation.
When a key interrupts a manual scroll, use the actual viewport. Reveal
an offscreen selection at the nearest edge and move its background
with the row. Skip the glide for distances greater than two pages.
If the old selection is offscreen when the pointer picks a new row,
start the highlight half a row from its destination.

For interactive motion, request the maximum refresh rate of the screen
that contains the window. Let macOS adjust the rate. Stop the panel
display link when the resize ends or the panel closes. Skip slides with
Reduce Motion or VoiceOver. Keep the settings buttons in place as their
highlight moves.

Keep each action and its shortcut in one button. Coalesce pointer moves
until the next display frame. With footer actions, wait for the pointer
to stay on a row for 55 ms so it can cross rows on the way to a button.
Cancel the click if the target changes while the button is down.
Cancel pending selection on key presses, clicks, exit, or a list change.
Refresh thumbnails in place to preserve input.
When hover selection is off, ignore pointer movement but keep clicks.
Use the full row for clicks, including the space around its highlight.
Accept a queued click across a redraw only if the ordered targets are
unchanged. Keep the original query when a file search fails so a click
can retry it without changing the action.

Use a four-point rounded scroll thumb on a transparent track in results,
text previews, setup, and settings. Keep a wider drag target. Follow the
system visibility preference. Leave the edge of a short list clickable.

Use system Liquid Glass for Auto so the background can affect the material
without screen capture. Give the search and settings symbols neutral
label colors so the focus indicator stands out. Use the Mac accent for
the selection background and text cursor.
Use the same light or dark palette in the preview, the AppKit controls,
and the Native Shell rows. Keep the original app icons from NSWorkspace.
Use an opaque background for Reduce Transparency and system label colors
for Increase Contrast.

The presets pair background and accent colors from the following
projects. Adjust foreground colors for contrast on glass.

- [Tokyo Night](https://github.com/folke/tokyonight.nvim), [Catppuccin](https://catppuccin.com/palette/), and [Dracula](https://draculatheme.com/spec)
- [Everforest](https://github.com/sainnhe/everforest), [GitHub](https://github.com/primer/github-vscode-theme), and [Gruvbox](https://github.com/morhetz/gruvbox)
- [Kanagawa](https://github.com/rebelot/kanagawa.nvim), [Nightfox](https://github.com/EdenEast/nightfox.nvim), and [Nord](https://www.nordtheme.com/docs/colors-and-palettes)
- [One Light](https://github.com/atom/one-light-syntax) and [One Dark](https://github.com/atom/one-dark-syntax), [Rosé Pine](https://rosepinetheme.com/palette/), and [Solarized](https://ethanschoonover.com/solarized/)

## Select devices in priority order

Start with no pinned devices. Use separate ordered lists of stable
device IDs for input, output, and camera. Restore the first available
preference after a change. Leave the system choice alone when all
preferences are offline. Show the current
device first among unpinned devices. Indicate when a pin action will
switch the default device. Append new pins as fallbacks. Promote a manual
selection above an active pin only after the system confirms the change.
If a delayed switch overrides a newer choice within one second, correct
the stale device once. Then release an unpinned device to the system.
Save an unpin even when the next device cannot start. Changes from
another app must leave the order intact. A call app can still select an
individual device instead of the default.

Use Core Audio for sound. Use AVFoundation to discover cameras and
track suspension. Use Core Media I/O to read and set the default video
input. Keep camera errors separate from audio recovery. Some apps use
their own camera preferences. Show Continuity devices when macOS exposes
them. Do not start a capture session to reduce startup time. Discovery
and priority selection must leave idle microphones and cameras unused.

Keep device history in local preferences. Key each entry by direction
and stable device ID so that renames do not duplicate a device and an
input can be forgotten independently of the output. Record the name,
symbol, and last observation of a connected device. Only reconcile a
complete inventory. A failed read or a wake event cannot establish a
disconnect time. Keep unpinned history out of the launcher.

Refresh each active device list on the main actor when the calendar day
changes. Foundation can deliver this notification on a background thread.
Stop observing when the device controller stops and ignore pending
notifications after shutdown.

Protect pinned and present devices from cleanup, including suspended
devices. Expire other entries after 180 days by default. Allow 30 days,
90 days, or no limit. Show the scope and device names across all lists
before manual cleanup. At execution, remove only entries from the
preview that still qualify. Reserve removal of all pins for a separate
reset. Do not change Bluetooth pairings or clear system caches.

## Keep clipboard data local

Skip the current pasteboard on start, resume, and changes to capture
filters. Exclude concealed and temporary data and let users exclude apps.
Store file URLs only. Reject a selection if a URL is remote, hidden,
temporary, or matches a known credential path. Use the URL and pasteboard
metadata to avoid opening files or contacting a file provider.

Keep text for 30 days and images and file links for 7 days by default.
Shorter retention limits the lifetime of large images and stale file
references. Give each type a separate capture switch and expiry period.
Keep prior settings, including the old implicit 30-day period, for existing
histories. Restart the retention period on unpin. Expire unpinned
items at startup and hourly, even with capture off. Respect the item count
and storage limits when a type has no time limit.

Copy the original item first on click, Return, or a numbered shortcut.
With direct paste on, also paste into the app that was active when the
launcher opened. Make **Copy** and ⌘C copy only the selected text when
there is a selection. Leave the panel open in this case.

On macOS 27.3 and later, request access for the target app on the
first explicit paste. Check the grant
again at delivery. Verify the identifier and owner of the standard Paste
menu item. A custom command can also use ⌘V. Use keyboard events only
with permission to post them. Resolve V on the current Command layout.

Check focus and the change count from the original write before delivery.
Cancel pending paste when the launcher opens again. If access or a
standard command is unavailable, keep the copy for manual paste.
Show the paste action before the user selects it. Keep successful
actions quiet. Suggest manual paste only when an expected paste could not
start. If the target loses focus, direct the user back to the intended
field. A menu request can take effect even when the reply times out.
Ask the user to check the result. Never replay after a timeout or grant.

Use small thumbnails in the list. Decode a separate preview of up to
768 pixels for the selected image off the main thread. This preserves
detail on a Retina display. Check the selected item before displaying
the preview. Center the image below its metadata and preserve its aspect
ratio. Limit enlargement by the original long edge so that a rotated
image fits and a small image stays sharp. Keep the original for paste.

Keep recent deletions in memory for eight seconds each. Bound the undo
history by count and size. Discard it when the query changes or the
panel closes.

Use a separate read-only connection for large searches. Before a write,
interrupt the background scan and wait for its statement to close.
This prevents an active search from blocking a new copy. Discard results
from an older revision. Retry interrupted queries that the user still
needs. Remove a deleted row immediately so that a second deletion acts
on the next item. Keep SQLite secure deletion and the rollback
journal so that a second log does not retain old copies after cleanup.
Show the matching passage in the list and the preview. Prefer a complete
phrase when one exists. Highlight a match without selecting it so that
Copy still acts on the whole item until the user selects text. Keep a
selection when the same item expands. Start a new preview when the
selected item changes so that scrolling cannot carry over.

Use a private pasteboard for automated tests.
