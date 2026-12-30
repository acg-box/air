# Air on macOS

## Open the target in one step

Keep one search field in one panel. A global shortcut and a keyword can
start the same search. Keep the keyword editable. Do not require a category
menu. Keep confirmations next to the affected resource. Do not run a
destructive action on the keystroke that opens its confirmation.

Use the built-in commands first. A plug-in runtime would add distribution
and permission boundaries without improving these tasks.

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

Keep AppKit objects, permissions, and device handles in the Mac host.
Send the list only the text and image references it needs for display.
Recheck the selected item before acting on a response from the view.
Keep usage counts on the Mac. Do not store queries in the ranking model.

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

Use a compact settings panel with a persistent sidebar and scrollable
forms. Give each settings page a direct target. Keep the window size
independent of the length of a list or the number of devices.

## Keep the microphone connected

Start with no pinned device. Treat the input and output as independent
ordered lists of stable device IDs. Restore the first available preference after a change. Leave the
system choice alone when all preferences are offline. Show the current
device first among unpinned devices. Indicate when a pin action will
switch the default device. Append new pins as fallbacks. Promote a manual
selection above an active pin only after Core Audio confirms the change.
Save an unpin even when the next device cannot start. Changes from
another app must leave the order intact. A call app can still select an
individual device instead of the default.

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

On macOS 27.3 and later, guide the user to choose individual apps for
direct paste. Check permission for the target bundle before using its
standard Paste menu item. A custom command can also use ⌘V, so check
the selector and the process that owns the item. Use keyboard events
only with permission to post them. Ask for access only on a user action.

Check focus and the change count from the original write before delivery.
Cancel pending paste when the launcher opens again. If access or a
standard command is unavailable, keep the copy for manual paste.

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
