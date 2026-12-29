# Air

Keep a single editable command field and direct shortcuts. See
[architecture](specs/architecture.md) for the Rust and Mac boundaries.

- Run `cargo test --locked --workspace` for core changes and
  `./script/build_and_run.sh --test` for Mac integration. Check the
  signed bundle with `./script/build_and_run.sh --release` after changes
  to the native surface, resources, or build.
- Use private pasteboards, disposable child processes, and simulated
  audio routes for tests. Keep personal history and system defaults
  intact. Stop before a real lock, sleep, or Trash operation.
- Check the bundled notices when a runtime dependency changes.

<!-- OPENWIKI:START -->

## OpenWiki

This repository has a generated `openwiki/` evidence index. It is optional just-in-time context, not required startup reading.

- Treat source code and tests as authoritative. A brief's unknowns and review items are verification gaps, not automatic requirements.
- Prefer the narrowest quiet validation that proves the changed behavior. Preserve complete failure output.

Run OpenWiki refreshes on demand through the resumable page-job lifecycle. No
recurring OpenWiki workflow is configured or authorized. Do not hand-edit
generated OpenWiki pages unless explicitly asked; prefer updating source code
or documentation and regenerating the pages through that lifecycle.

<!-- OPENWIKI:END -->
