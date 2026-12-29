# Air on macOS

## Open the target in one step

Keep one search field in one panel. A global shortcut and a keyword can
start the same search. Keep the keyword editable. Do not require a category
menu. Keep confirmations next to the affected resource. Do not run a
destructive action on the keystroke that opens its confirmation.

Use the built-in commands first. A plug-in runtime would add distribution
and permission boundaries without improving these tasks.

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

Use a compact settings panel with scrollable forms. A resizable document
window can take over a large tile in a window manager.

## Keep the microphone connected

Treat the input and output as independent ordered lists of stable device
IDs. Restore the first available preference after a change. Leave the
system choice alone when all preferences are offline. Show the current
device first among unpinned devices. Indicate when a pin action will
switch the default device. Append new pins as fallbacks. Promote a manual
selection above an active pin only after Core Audio confirms the change.
Save an unpin even when the next device cannot start. Changes from
another app must leave the order intact. A call app can still select an
individual device instead of the default.

## Keep clipboard data local

Start capture only after the user turns it on. Limit retention and size.
Exclude concealed and temporary data and let users exclude applications.
A copied item remains usable when Accessibility permission is unavailable.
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
