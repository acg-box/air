# Air

Keep a single editable command field and direct shortcuts. See
[architecture](specs/architecture.md) for the Rust and Mac boundaries.

- Keep build and test checks local so pushes and pull requests do not
  wait for hosted runners. Run `cargo test --locked --workspace` for core changes and
  `./script/build_and_run.sh --test` for Mac integration. Check the
  signed bundle with `./script/build_and_run.sh --release` after changes
  to the native surface, resources, or build.
- Use private pasteboards, disposable child processes, and simulated
  audio routes for tests. Keep personal history and system defaults
  intact. Stop before a real lock, sleep, or Trash operation.
- Check the bundled notices when a runtime dependency changes.
- For local updates in Applications, keep the Developer ID identity.
  [Verify the signed update](README.md#local-updates) before replacement
  to preserve macOS permissions.

<!-- OPENWIKI:START -->

## OpenWiki

This repository has a generated `openwiki/` evidence index. It is optional just-in-time context, not required startup reading.

- Do not enumerate, preload, or search wikis at task start. Use retrieval when the user asks for it, when unfamiliar architecture or dependency behavior materially affects the task, or when source inspection leaves an important uncertainty. Stop once the question is grounded.
- When those conditions apply and OpenWiki retrieval tools are available, use `openwiki_search` for just-in-time context and `openwiki_read` for the relevant complete sections. If search returns `workspace_required`, ask which listed workspace to use and retry with its ID.
- Use `openwiki_list_workspaces` or `openwiki_list_wikis` when workspace membership itself needs to be discovered.
- If the retrieval tools are unavailable, read `openwiki/quickstart.md` and follow its links to the relevant pages.
- Treat source code and tests as authoritative. A brief's unknowns and review items are verification gaps, not automatic requirements.
- Prefer the narrowest quiet validation that proves the changed behavior. Preserve complete failure output.

Use the repository's documented maintenance process to refresh generated pages after source changes. Check its configuration and completed runs before relying on automatic updates. Do not hand-edit generated OpenWiki pages unless explicitly asked; prefer updating source code/docs and letting OpenWiki regenerate.

<!-- OPENWIKI:END -->
