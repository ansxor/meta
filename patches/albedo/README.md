# Local Albedo patches

CrystalHeart's [Home Manager module](../../hosts/crystalheart/home/programs/albedo.nix)
applies these patches to the web client from the locked Albedo input. Paths are
relative to the upstream repository root (`git apply` there, `-p2` in `web/`).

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
