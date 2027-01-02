# Local Albedo patches

CrystalHeart's [Home Manager module](../../hosts/crystalheart/home/programs/albedo.nix)
applies these patches in order at the root of the locked Albedo input. The
module evaluates the patched flake with the original locked inputs so that the
web client, daemon and separately compiled Gleam libraries use the same tree.
This requires Nix import from derivation. Use `git apply`, not GNU `patch`:
the terminal patch includes binary files.

The series starts at 0003. Upstream now collapses traces by default
(`45ae008a1`) and shows live activity above the composer (`f78e13d79`), so
we retired 0002 rather than maintaining a separate inline preview.

## 0003 — Ghostty terminal

Use Cairn’s Ghostty canvas terminal in board windows and focused chat. Drawing
box lines, prompt separators and combining marks on the cell grid keeps them
aligned at different zoom levels. The patch bundles the VT WebAssembly modules,
Symbols Nerd Font Mono and their licenses. It keeps upstream's slow-link input
preview and acknowledges live PTY output after Ghostty parses it, without
sending replies during replay. No patch dependencies.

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

## 0009 — Links in user messages

Open a pasted URL directly from a web session instead of copying it back out.
Highlight HTTP, HTTPS and www addresses in messages and quotes without treating
the rest of the text as Markdown. Fenced code stays literal. No patch dependencies.

## 0010 — Shared session hints

Generate recaps and suggestions through the same request path as `/btw` so the
model sees earlier decisions and the provider can reuse the prompt cache. Only
the final instruction differs. The session’s projected history, pinned prompt,
tool definitions, provider and effort match `/btw`. Cache misses can cost the
full input price. External agents need a configured `agent.fallback`.

Hints cannot run tools, write a turn or replace a side question. New work
cancels the request, which has a 15-second deadline. The browser remembers the
latest hint or attempt per session and kind for seven days, keyed to the answer
ID, so reopening the same chat doesn’t ask again. No patch dependencies.

## 0011 — Idle recaps in web chat

Pick a conversation back up without rereading the thread. After four quiet
minutes following a reply, show the goal, outcome and next step beneath it.
Drafting interrupts the countdown. **Idle recaps** in the browser’s **Chat
windows** settings is on by default and can use one extra model call. Requires
0010, not 0012.

## 0012 — Suggested replies in the web composer

After a reply, offer a likely follow-up in the empty composer when the model
has a plausible suggestion. Finishing a task or offering a choice does not by
itself suppress a follow-up. Tab, Right or **insert** fills an editable draft;
it never sends. Escape dismisses the suggestion. **Suggest replies** in **Chat
windows** is on by default and can use one extra model call. Requires 0010,
not 0011. Both features follow OMP’s
[idle recap](https://github.com/can1357/oh-my-pi/blob/820f21070c2edaf760d71dfb1d3a72669f8e2119/packages/coding-agent/src/session/idle-maintenance.ts)
and [composer prediction](https://github.com/can1357/oh-my-pi/blob/820f21070c2edaf760d71dfb1d3a72669f8e2119/packages/coding-agent/src/modes/controllers/composer-prediction-controller.ts)
behavior.

## 0013 — Session cards and sidebar

Identify a chat on a crowded canvas by its expanded title, project and colour
before typing. Colour stays on the canvas. The muted project label ends with
an unread dot when needed. Click its icon to change it or use Settings →
Project icons. Dragging a header moves the card without selecting it or
marking it read. The title shrinks to fit, then truncates before the animated
face. Short titles stop growing at 40% zoom, leaving room on the right.
Below 45% zoom, only longer titles take a second line. The face and controls
grow as you zoom out. Only the large, unselected header limits its controls
to jobs, menu, focus and close. Selecting or maximizing a chat restores its
usual toolbar, with overflow in the menu.
Click empty canvas to clear selection. Layout settings control the working face,
colours, icons, board order, grouping and the two independent bottom pins.
Open pins lead the board in pin order. Closing one returns it to Pinned.
Grouped sessions keep the same left edge as other rows. Section spacing
separates projects without taking width from session titles.
The optional heading counts the listed chats. A separate close button can
sit to the right of Archive without replacing it. Both toggles
are under Layout → Sidebar and require “board sessions first”. The separate
“close on archive” option closes the current board’s chat after a successful
sidebar archive, regardless of grouping. It leaves other boards alone. This
backport enables the layout by default, except grouping by project and close
on archive.
It follows the existing sidebar and chat settings patches in this series and
does not require 0014.

## 0014 — Working animations

Spot a running turn without reading the transcript. Layout → working animations
starts with a pixel wave in the expanded header. Pixel dissolve, dot matrix and
glyph ripple cover the transcript only. Compare varies them by session.
Selecting the card shows the conversation. The composer stays visible. Reduced
motion disables these effects. Requires 0013. Header kaomoji belong to 0013.
