# Local Albedo patches

CrystalHeart's [Home Manager module](../../hosts/crystalheart/home/programs/albedo.nix)
applies these patches in order at the root of the locked Albedo input. Only the
web client uses the patched tree. Use `git apply`, not GNU `patch`: the terminal
patch includes binary files.

## 0001 — Manual diff review

Keep the desk as you left it when a turn changes files. Opening the changes tab
on every edit interrupted reading and displaced other tabs. Click **review** in
the turn summary or a changed file to open the diff. No patch dependencies.

## 0002 — Fold session work

Keep long tool runs from pushing the conversation off screen. Like Tern and
Cairn, the web chat shows the last five steps under **Working**. The icons
summarize up to four distinct kinds of work. Open a step to keep its details
in view, or choose **Show earlier** for the full run. Click the header to fold
or reopen it. Finished work folds to **Worked for …** when timing is available;
failures and diff counts stay visible. **Collapse traces** also folds live
steps and commentary into one line. No patch dependencies.

## 0003 — Ghostty terminal

Use Cairn’s Ghostty canvas terminal in board windows and focused chat. Drawing
box lines, prompt separators and combining marks on the cell grid keeps them
aligned at different zoom levels. The patch bundles the VT WebAssembly modules,
Symbols Nerd Font Mono and their licenses. No patch dependencies.

Removing xterm changes `web/package-lock.json`. Keep the module’s `npmDeps`
output hash in sync with `npmDepsHash` in the patched `nix/packages/web.nix`.
To drop 0003, remove its `git apply` line and the `npmDeps` override together.
