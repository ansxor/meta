# Local Albedo patches

CrystalHeart's [Home Manager module](../../hosts/crystalheart/home/programs/albedo.nix)
applies these patches in order at the root of the locked Albedo input. The
module evaluates the patched flake with the original locked inputs so that the
web client, daemon and separately compiled Gleam libraries use the same tree.
This requires Nix import from derivation. Use `git apply`, not GNU `patch`:
the terminal patch includes binary files.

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

Removing xterm changes `web/package-lock.json`. The patch updates `npmDepsHash`
in `nix/packages/web.nix` alongside it. To drop 0003, remove its `git apply` line.

## 0004 — Persistent Codex reasoning

Choose `/effort persistent` for long-running work on GPT-6.3 Astra or another
model that advertises it in the serving Codex account's catalog. Albedo used to
discard that level. Like [OMP](https://github.com/can1357/oh-my-pi/blob/ec57302d1316dac599fd11610135eebd3095c6b1/packages/ai/src/providers/openai-codex/request-transformer.ts#L142-L155),
map it to `reasoning.effort = "disabled"` rather than turning reasoning off.
Replay a clock within the turn and give root tasks a renewable deadline
(default 24 hours, refreshed after 12). This guides the model, not the runtime.
Other effort levels and defaults stay unchanged. No patch dependencies.

## 0005 — Alt + right-drag to resize canvas cards

Resize a card without aiming for its thin handles. Hold Alt and drag with the
right button from an edge or corner, or from the centre for the bottom-right
corner. Escape cancels. Notes still size themselves and chips resize horizontally.
Alt + left-drag still moves cards, and ordinary right-click keeps its menu. No
patch dependencies.

## 0006 — Two-page new session dialog

Keep folder selection first, then write the optional message and start without
stepping through a model list. The header opens the composer's model and effort
menus separately, offers personas when available and links back to the folder.
Without a default model, choose one before starting. The choices apply to the
new session only. No worktree controls or patch dependencies.

## 0007 — Default persona

Choose a global persona once in **Settings → Personas** (leave workspace scope
blank) instead of selecting it every time you start a session. **No persona**
clears the default. The daemon saves only the ID in `picker.json`; the web and
terminal new-session pickers preselect its current definition. Pick another or
none to override it for one session. Missing, archived or project-shadowed IDs
fall back to no persona. Existing sessions and programmatic agents are unchanged.
No patch dependencies.

## 0008 — Canvas group frames

Keep related windows together without rearranging them into a tiled section.
As in Cairn, Shift-click title bars and press Ctrl+G (⌘G on Mac) or use **Group
windows** in the canvas controls. With no picks this creates an empty frame.
Drag the header to move fully enclosed windows, resize the edges to change
membership, and rename, recolor or remove the frame without closing windows.
Frames are saved with their canvas. Alt+G still makes sections. No patch dependencies.
