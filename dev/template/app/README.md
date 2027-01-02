# template/app

Copy this folder to `apps/<name>/` to start a new family app, then:

1. Rename `x_` files to the app's own prefix (two or three letters, e.g. `fc_`, `wm_`).
2. Fill `app.json`: id, name, a new widget key (max 7 characters, checked by probe P2),
   folder, version 1.0.0, tag prefix, introduction, and the module list
   (shared modules first, then the app's own; lazy modules separately).
3. Replace the stub `M.widget` with the shared shell once `shared/lib/lib_shell.lua`
   exists, and fill the app hooks.
4. Add a smoke test under `harness/` and the app to the CI list.
5. `python3 tools/build.py <name>` must pass before any review.

See `build/MODULE_STANDARD.md` and `build/CODE_REVIEW.md`.
