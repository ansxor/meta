-- Spark Deck client UI bundle: 4-way swipe card deck, live drag stamps, comments, keepers & synthesis.

local state_model: any = nil
local mounted: { [string]: boolean } = {}
local children_of: { [string]: { string } } = {}
local active_card_id: string? = nil
local comment_draft: string = ""
local topic_draft: string = ""
local custom_cmd_draft: string = ""
local steering_draft: string = ""
local model_query: string = ""
local editing_card_id: string? = nil
local editing_comment_draft: string = ""
local focused_field: string? = nil
local topic_initialized = false
local custom_initialized = false
local steering_initialized = false
local last_section_sig = ""
local elapsed = 0

local MAX_MODEL_ROWS = 50
local MAX_TOOL_ROWS = 6

local TOOL_GLYPH: { [string]: string } = {
	completed = "✓",
	failed = "✕",
}

local RATING_META: { [string]: { label: string, glyph: string, cls: string } } = {
	hell_yes = { label = "Hell Yes", glyph = "★", cls = "r-hell-yes" },
	warm = { label = "Warm", glyph = "♥", cls = "r-warm" },
	pass = { label = "Pass", glyph = "←", cls = "r-pass" },
	veto = { label = "Hard Veto", glyph = "✕", cls = "r-veto" },
}

-- Tracked tree helpers so removing a subtree cleanly drops descendant tracking.
local function forget_subtree(key: string)
	mounted[key] = nil
	local kids = children_of[key]
	if kids then
		for _, k in kids do
			forget_subtree(k)
		end
		children_of[key] = nil
	end
end

local function remove_node(ui: PaneUI, key: string)
	if mounted[key] then
		ui.remove(key)
		forget_subtree(key)
	end
end

local function clear_children(ui: PaneUI, parent: string)
	local kids = children_of[parent]
	if not kids then
		return
	end
	for _, k in kids do
		if mounted[k] then
			ui.remove(k)
			forget_subtree(k)
		end
	end
	children_of[parent] = {}
end

local function el(ui: PaneUI, key: string, parent: string, tag: string, cls: string?, txt: string?): string
	if not mounted[key] then
		ui.el(key, parent, tag)
		mounted[key] = true
		local list = children_of[parent]
		if not list then
			list = {}
			children_of[parent] = list
		end
		table.insert(list, key)
	end
	if cls ~= nil then
		ui.classes(key, cls)
	end
	if txt ~= nil then
		ui.text(key, txt)
	end
	return key
end

local function btn(ui: PaneUI, key: string, parent: string, cls: string, label: string): string
	local is_new = not mounted[key]
	el(ui, key, parent, "button", cls, label)
	if is_new then
		ui.bind(key, "click")
	end
	return key
end

local function render_header(ui: PaneUI, m: any)
	el(ui, "hdr", "app", "header", "sp-header")

	el(ui, "hdr-left", "hdr", "div", "sp-hdr-left")
	el(ui, "hdr-brand", "hdr-left", "div", "sp-brand")
	el(ui, "hdr-title", "hdr-brand", "span", "sp-title", "Spark")

	if m.phase ~= "setup" then
		el(ui, "hdr-round", "hdr-brand", "span", "sp-pill sp-pill-round", "R" .. tostring(m.round))
		local agent_cls = if m.agentConnected then "sp-pill sp-pill-agent is-live" else "sp-pill sp-pill-agent"
		local agent_text = tostring(m.agentLabel or "ACP")
		if m.selectedModel ~= "" then
			agent_text ..= " · " .. m.selectedModel
		end
		el(ui, "hdr-agent", "hdr-brand", "span", agent_cls, agent_text)
	else
		remove_node(ui, "hdr-round")
		remove_node(ui, "hdr-agent")
	end

	-- Navigation tabs (only once a session is active)
	if m.phase ~= "setup" then
		el(ui, "hdr-tabs", "hdr", "nav", "sp-tabs")
		local keepers_n = (m.counts and (m.counts.hellYes + m.counts.warm)) or 0
		local deck_label = if m.phase == "swiping" and m.totalInRound > 0
			then string.format("Deck %d/%d", math.min(m.cursor, m.totalInRound), m.totalInRound)
			else "Deck"
		btn(ui, "tab:deck", "hdr-tabs", "sp-tab" .. (if m.tab == "deck" then " is-active" else ""), deck_label)
		btn(
			ui,
			"tab:keepers",
			"hdr-tabs",
			"sp-tab" .. (if m.tab == "keepers" then " is-active" else ""),
			string.format("Keepers (%d)", keepers_n)
		)
		local synth_label = if m.hasSynthesis then "Brief ●" else "Brief"
		btn(
			ui,
			"tab:synthesis",
			"hdr-tabs",
			"sp-tab" .. (if m.tab == "synthesis" then " is-active" else ""),
			synth_label
		)

		el(ui, "hdr-right", "hdr", "div", "sp-hdr-right")
		btn(ui, "act:new_session", "hdr-right", "sp-btn sp-btn-ghost sp-btn-sm", "New")
	else
		remove_node(ui, "hdr-tabs")
		remove_node(ui, "hdr-right")
	end
end

local function render_banners(ui: PaneUI, m: any)
	-- Error banner
	if m.errorText and m.errorText ~= "" then
		el(ui, "err-bar", "banners", "div", "sp-banner sp-banner-err")
		el(ui, "err-msg", "err-bar", "div", "sp-banner-text", m.errorText)
		if m.canReformat then
			btn(ui, "act:reformat", "err-bar", "sp-btn sp-btn-sm", "Ask Agent to Fix JSON")
		else
			remove_node(ui, "act:reformat")
		end
	else
		remove_node(ui, "err-bar")
	end

	-- Permission requests (ACP session/request_permission), one bar each
	el(ui, "perms", "banners", "div", "sp-perms")
	clear_children(ui, "perms")
	for i, permission in m.permissions do
		local pk = "perm-bar:" .. permission.id
		el(ui, pk, "perms", "div", "sp-banner sp-banner-perm")
		el(ui, pk .. ":info", pk, "div", "sp-perm-info")
		el(ui, pk .. ":title", pk .. ":info", "div", "sp-perm-title", "Agent permission: " .. permission.title)
		if permission.detail ~= "" then
			el(ui, pk .. ":detail", pk .. ":info", "div", "sp-perm-detail", permission.detail)
		end
		el(ui, pk .. ":acts", pk, "div", "sp-perm-acts")
		for j, opt in permission.options do
			local cls = "sp-btn sp-btn-sm"
			if string.find(opt.kind, "allow", 1, true) then
				cls ..= " sp-btn-ok"
			elseif string.find(opt.kind, "reject", 1, true) then
				cls ..= " sp-btn-bad"
			end
			btn(ui, string.format("perm:%d:%d", i, j), pk .. ":acts", cls, opt.name)
		end
		btn(ui, string.format("perm:%d:0", i), pk .. ":acts", "sp-btn sp-btn-ghost sp-btn-sm", "Cancel")
	end
end

local function elapsed_text(): string
	return string.format("%d:%02d", elapsed // 60, elapsed % 60)
end

-- What the agent is doing right now: status, time spent, recent tool calls and streamed text.
local function render_progress(ui: PaneUI, parent: string, m: any)
	el(ui, "work", parent, "div", "sp-deal-card")
	el(ui, "work-spin", "work", "div", "sp-spinner")
	el(ui, "work-title", "work", "div", "sp-deal-title", m.statusText)

	elapsed = m.elapsed
	local is_new_time = not mounted["work-time"]
	el(ui, "work-time", "work", "div", "sp-muted sp-deal-time", elapsed_text())
	if is_new_time then
		ui.every(1000, function(ticking)
			elapsed += 1
			ticking.text("work-time", elapsed_text())
		end, "work-time")
	end

	el(ui, "work-tools", "work", "div", "sp-deal-tools")
	clear_children(ui, "work-tools")
	for i = math.max(1, #m.tools - MAX_TOOL_ROWS + 1), #m.tools do
		local tool = m.tools[i]
		local row = "work-tool:" .. tool.id
		el(ui, row, "work-tools", "div", "sp-deal-tool is-" .. tool.status, (TOOL_GLYPH[tool.status] or "•") .. " " .. tool.title)
	end

	el(ui, "work-log", "work", "div", "sp-deal-log")
	if m.streamPreview ~= "" then
		local is_new_stream = not mounted["work-stream"]
		el(ui, "work-stream", "work-log", "pre", "sp-deal-stream", m.streamPreview)
		if is_new_stream then
			ui.follow("work-stream")
		end
	else
		remove_node(ui, "work-stream")
	end
end

-- Models whose id or name contains every word of the query, those containing it verbatim first.
local function matching_models(models: any, query: string): { any }
	local phrase = string.lower(query)
	local words = string.split(phrase, " ")
	local verbatim, scattered = {}, {}
	for _, model in models do
		local haystack = string.lower(model.id .. " " .. model.name)
		local matches = true
		for _, word in words do
			if not string.find(haystack, word, 1, true) then
				matches = false
				break
			end
		end
		if matches then
			table.insert(if string.find(haystack, phrase, 1, true) then verbatim else scattered, model)
		end
	end
	return table.move(scattered, 1, #scattered, #verbatim + 1, verbatim)
end

local function render_model_row(ui: PaneUI, m: any, id: string, name: string, detail: string)
	local key = "model:" .. id
	btn(ui, key, "model-list", "sp-model-row" .. (if m.selectedModel == id then " is-selected" else ""), "")
	el(ui, key .. ":n", key, "span", "sp-agent-name", name)
	el(ui, key .. ":d", key, "span", "sp-agent-cmd", detail)
end

local function render_model_list(ui: PaneUI, m: any)
	el(ui, "model-list", "model-pop", "div", "sp-model-list")
	clear_children(ui, "model-list")
	if model_query == "" then
		render_model_row(ui, m, "", "Agent default", m.modelPicker.defaultModel)
	end
	local found = matching_models(m.modelPicker.models, model_query)
	for i = 1, math.min(#found, MAX_MODEL_ROWS) do
		render_model_row(ui, m, found[i].id, found[i].name, found[i].id)
	end
	if #found == 0 then
		el(ui, "model-more", "model-list", "div", "sp-muted sp-model-msg", "No matching models.")
	elseif #found > MAX_MODEL_ROWS then
		local more = string.format("%d more. Type to narrow the list.", #found - MAX_MODEL_ROWS)
		el(ui, "model-more", "model-list", "div", "sp-muted sp-model-msg", more)
	end
end

local function render_model_picker(ui: PaneUI, m: any)
	el(ui, "model-sec", "setup-card", "div", "sp-model")
	el(ui, "model-lbl", "model-sec", "label", "sp-label", "Model")
	local picker = m.modelPicker
	local current = if m.selectedModel ~= "" then m.selectedModel else "Agent default"
	btn(ui, "act:toggle_models", "model-sec", "sp-model-btn", current .. (if picker then "  ▴" else "  ▾"))

	if not picker then
		remove_node(ui, "model-pop")
		model_query = ""
		if focused_field == "in:model" then
			focused_field = nil
		end
		return
	end

	el(ui, "model-pop", "model-sec", "div", "sp-model-pop")
	if not picker.ready or #picker.models == 0 then
		local message = if picker.ready then "This agent does not offer a model choice." else m.statusText
		el(ui, "model-msg", "model-pop", "div", "sp-muted sp-model-msg", message)
		return
	end
	remove_node(ui, "model-msg")

	if not mounted["in:model"] then
		el(ui, "in:model", "model-pop", "input", "sp-input sp-input-sm")
		ui.attr("in:model", "placeholder", string.format("Search %d models…", #picker.models))
		ui.bind("in:model", "input")
		ui.bind("in:model", "submit")
		ui.bind("in:model", "focus")
		ui.bind("in:model", "blur")
		ui.shortcut("in:model", "escape", "close_models", { label = "Close model list", category = "Spark" })
		ui.focus("in:model")
	end
	render_model_list(ui, m)
end

local function render_setup(ui: PaneUI, m: any)
	el(ui, "setup", "body", "div", "sp-setup")

	el(ui, "setup-hero", "setup", "div", "sp-setup-hero")
	el(ui, "setup-h1", "setup-hero", "h1", "sp-hero-title", "Swipe your way to a sharper idea.")
	el(
		ui,
		"setup-sub",
		"setup-hero",
		"p",
		"sp-hero-sub",
		"Open an ACP agent, get a deck of concrete directions, and rate each one on a zero-mush 4-way scale: Hell Yes, Warm, Pass, or Hard Veto — with comments."
	)

	-- Scale legend strip
	el(ui, "setup-legend", "setup", "div", "sp-legend")
	local legend_items = {
		{ k = "hy", dir = "↑", name = "Hell Yes", desc = "Lock in & anchor", cls = "r-hell-yes" },
		{ k = "wm", dir = "→", name = "Warm", desc = "Explore direction", cls = "r-warm" },
		{ k = "ps", dir = "←", name = "Pass", desc = "Drop this one", cls = "r-pass" },
		{ k = "vt", dir = "↓", name = "Hard Veto", desc = "Ban trope forever", cls = "r-veto" },
	}
	for _, it in legend_items do
		el(ui, "leg-" .. it.k, "setup-legend", "div", "sp-leg-item " .. it.cls)
		el(ui, "leg-d-" .. it.k, "leg-" .. it.k, "span", "sp-leg-dir", it.dir)
		el(ui, "leg-t-" .. it.k, "leg-" .. it.k, "div", "sp-leg-txt")
		el(ui, "leg-n-" .. it.k, "leg-t-" .. it.k, "span", "sp-leg-name", it.name)
		el(ui, "leg-s-" .. it.k, "leg-t-" .. it.k, "span", "sp-leg-desc", it.desc)
	end

	-- Topic brief card
	el(ui, "setup-card", "setup", "div", "sp-panel")
	el(ui, "topic-lbl", "setup-card", "label", "sp-label", "What are we brainstorming or designing?")
	local is_new_topic = not mounted["in:topic"]
	el(ui, "in:topic", "setup-card", "textarea", "sp-textarea")
	if is_new_topic then
		ui.attr(
			"in:topic",
			"placeholder",
			"e.g. Boss fight mechanics for a 2D action game, visual identity for a Nix CLI, or onboarding UX for a local-first notes app…"
		)
		ui.attr("in:topic", "rows", "4")
		ui.bind("in:topic", "input")
		ui.bind("in:topic", "focus")
		ui.bind("in:topic", "blur")
		ui.shortcut("in:topic", "cmd+enter", "start_session", { label = "Start Swiping", category = "Spark" })
		ui.shortcut("in:topic", "ctrl+enter", "start_session", { label = "Start Swiping", category = "Spark" })
		if m.topic and m.topic ~= "" then
			topic_draft = m.topic
			ui.field("in:topic", topic_draft)
		elseif topic_draft ~= "" then
			ui.field("in:topic", topic_draft)
		end
		topic_initialized = true
	elseif not topic_initialized and m.topic and m.topic ~= "" then
		topic_draft = m.topic
		ui.field("in:topic", topic_draft)
		topic_initialized = true
	end

	-- ACP agent selector
	el(ui, "agent-lbl", "setup-card", "label", "sp-label", "ACP Agent")
	el(ui, "agent-grid", "setup-card", "div", "sp-agent-grid")
	if m.presets then
		for _, p in m.presets do
			local pk = "preset:" .. tostring(p.id)
			local sel = m.selectedPreset == p.id
			local is_new = not mounted[pk]
			el(ui, pk, "agent-grid", "button", "sp-agent-chip" .. (if sel then " is-selected" else ""))
			if is_new then
				ui.bind(pk, "click")
			end
			el(ui, pk .. ":n", pk, "span", "sp-agent-name", tostring(p.name))
			el(ui, pk .. ":d", pk, "span", "sp-agent-cmd", tostring(p.detail))
		end
	end
	local custom_sel = m.selectedPreset == "__custom__"
	local is_new_cust = not mounted["preset:__custom__"]
	el(ui, "preset:__custom__", "agent-grid", "button", "sp-agent-chip" .. (if custom_sel then " is-selected" else ""))
	if is_new_cust then
		ui.bind("preset:__custom__", "click")
	end
	el(ui, "preset:__custom__:n", "preset:__custom__", "span", "sp-agent-name", "Custom command")
	el(ui, "preset:__custom__:d", "preset:__custom__", "span", "sp-agent-cmd", "Any stdio ACP binary")

	if custom_sel then
		local is_new_ci = not mounted["in:custom_cmd"]
		el(ui, "in:custom_cmd", "setup-card", "input", "sp-input")
		if is_new_ci then
			ui.attr("in:custom_cmd", "placeholder", "e.g. agy acp  or  codex-acp  or  opencode acp")
			ui.bind("in:custom_cmd", "input")
			ui.bind("in:custom_cmd", "focus")
			ui.bind("in:custom_cmd", "blur")
			if m.customCmd and m.customCmd ~= "" then
				custom_cmd_draft = m.customCmd
				ui.field("in:custom_cmd", custom_cmd_draft)
			elseif custom_cmd_draft ~= "" then
				ui.field("in:custom_cmd", custom_cmd_draft)
			end
			custom_initialized = true
		elseif not custom_initialized and m.customCmd and m.customCmd ~= "" then
			custom_cmd_draft = m.customCmd
			ui.field("in:custom_cmd", custom_cmd_draft)
			custom_initialized = true
		end
	else
		remove_node(ui, "in:custom_cmd")
	end

	render_model_picker(ui, m)

	-- Deck options row
	el(ui, "opts-row", "setup-card", "div", "sp-opts-row")

	el(ui, "size-grp", "opts-row", "div", "sp-opt-grp")
	el(ui, "size-lbl", "size-grp", "span", "sp-opt-lbl", "Cards per round")
	el(ui, "size-seg", "size-grp", "div", "sp-seg")
	for _, n in { 5, 7, 10 } do
		local sk = "size:" .. tostring(n)
		btn(ui, sk, "size-seg", "sp-seg-btn" .. (if m.deckSize == n then " is-active" else ""), tostring(n))
	end

	el(ui, "cwd-grp", "opts-row", "div", "sp-opt-grp")
	local cwd_cls = "sp-toggle" .. (if m.useCwd then " is-on" else "")
	btn(
		ui,
		"act:toggle_cwd",
		"cwd-grp",
		cwd_cls,
		(if m.useCwd then "✓ " else "") .. "Share workspace context"
	)

	-- Launch CTA
	el(ui, "setup-foot", "setup-card", "div", "sp-setup-foot")
	el(ui, "setup-hint", "setup-foot", "span", "sp-muted", "Ctrl/⌘+Enter to deal Round 1")
	btn(ui, "act:start", "setup-foot", "sp-btn sp-btn-primary", "Deal Round 1 →")
end

local function render_dealing(ui: PaneUI, m: any)
	el(ui, "dealing", "body", "div", "sp-dealing")
	render_progress(ui, "dealing", m)
	btn(ui, "act:cancel_turn", "work", "sp-btn sp-btn-ghost sp-btn-sm", "Cancel")
end

local function render_swipe_deck(ui: PaneUI, m: any)
	el(ui, "stage", "body", "div", "sp-stage")

	-- Taste read banner (Round 2+ or whenever agent returns a taste read)
	if m.tasteRead and m.tasteRead ~= "" then
		el(ui, "taste-box", "stage", "div", "sp-taste")
		el(ui, "taste-k", "taste-box", "span", "sp-taste-k", "TASTE READ")
		el(ui, "taste-v", "taste-box", "span", "sp-taste-v", m.tasteRead)
	else
		remove_node(ui, "taste-box")
	end

	-- Progress strip
	el(ui, "prog-row", "stage", "div", "sp-prog-row")
	el(
		ui,
		"prog-txt",
		"prog-row",
		"span",
		"sp-muted",
		string.format("Card %d of %d", math.min(m.cursor, m.totalInRound), m.totalInRound)
	)
	el(ui, "prog-pills", "prog-row", "div", "sp-prog-pills")
	if m.counts then
		el(ui, "cnt-hy", "prog-pills", "span", "sp-mini-pill r-hell-yes", "★ " .. tostring(m.counts.hellYes))
		el(ui, "cnt-wm", "prog-pills", "span", "sp-mini-pill r-warm", "♥ " .. tostring(m.counts.warm))
		el(ui, "cnt-vt", "prog-pills", "span", "sp-mini-pill r-veto", "✕ " .. tostring(m.counts.veto))
	end
	if m.cursor > 1 then
		btn(ui, "act:refine_early", "prog-row", "sp-btn sp-btn-ghost sp-btn-sm", "Finish Round Early")
	else
		remove_node(ui, "act:refine_early")
	end

	-- Card stack arena
	el(ui, "arena", "stage", "div", "sp-arena")

	-- Peek card underneath
	if m.peekCard then
		el(ui, "peek", "arena", "div", "sp-card sp-card-peek")
		el(ui, "peek-tag", "peek", "span", "sp-card-tag", tostring(m.peekCard.tag or "Idea"))
		el(ui, "peek-title", "peek", "div", "sp-card-title", tostring(m.peekCard.title or ""))
	else
		remove_node(ui, "peek")
	end

	-- Active swipeable card (keyed by card.id so every new card gets fresh swipe + spring motion!)
	local card = m.activeCard
	if card then
		local new_id = tostring(card.id)
		if active_card_id ~= nil and active_card_id ~= new_id then
			remove_node(ui, "card:" .. active_card_id)
			comment_draft = card.comment or ""
			if mounted["in:comment"] then
				ui.field("in:comment", comment_draft)
			end
		elseif active_card_id == nil then
			comment_draft = card.comment or ""
		end
		active_card_id = new_id

		local ck = "card:" .. new_id
		local is_new_card = not mounted[ck]
		local card_cls = "sp-card sp-card-active" .. (if card.wildcard then " is-wildcard" else "")
		el(ui, ck, "arena", "div", card_cls)
		if is_new_card then
			ui.swipe(ck, {
				up = "hell_yes",
				right = "warm",
				left = "pass",
				down = "veto",
				commit = 0.26,
			})
			ui.motion(ck, { flip = 240, bounce = 0.15, exit = 160 })
		end

		-- Directional live stamps revealed by CSS during drag
		el(ui, ck .. ":st-up", ck, "div", "sp-stamp sp-stamp-up", "★ HELL YES")
		el(ui, ck .. ":st-right", ck, "div", "sp-stamp sp-stamp-right", "♥ WARM")
		el(ui, ck .. ":st-left", ck, "div", "sp-stamp sp-stamp-left", "← PASS")
		el(ui, ck .. ":st-down", ck, "div", "sp-stamp sp-stamp-down", "✕ HARD VETO")

		-- Card content
		el(ui, ck .. ":top", ck, "div", "sp-card-top")
		el(ui, ck .. ":tag", ck .. ":top", "span", "sp-card-tag", tostring(card.tag or "Idea"))
		if card.wildcard then
			el(ui, ck .. ":wild", ck .. ":top", "span", "sp-card-wild", "✦ WILDCARD")
		end
		el(ui, ck .. ":num", ck .. ":top", "span", "sp-card-num", string.format("R%d · #%d", card.round, m.cursor))

		el(ui, ck .. ":title", ck, "h2", "sp-card-title", tostring(card.title or ""))
		el(ui, ck .. ":pitch", ck, "p", "sp-card-pitch", tostring(card.pitch or ""))

		if card.points and #card.points > 0 then
			el(ui, ck .. ":pts", ck, "ul", "sp-card-pts")
			for i, pt in card.points do
				el(ui, ck .. ":pt:" .. tostring(i), ck .. ":pts", "li", "sp-card-pt", tostring(pt))
			end
		end

		el(ui, ck .. ":hint", ck, "div", "sp-card-drag-hint", "Drag card in any direction · or use arrow keys / 1–4")
	end

	-- Comment bar right under the deck
	el(ui, "comment-wrap", "stage", "div", "sp-comment-wrap")
	local is_new_com = not mounted["in:comment"]
	el(ui, "in:comment", "comment-wrap", "input", "sp-input sp-comment-input")
	if is_new_com then
		ui.attr("in:comment", "placeholder", "Optional note for this card (press C to focus, Enter to lock note & swipe)…")
		ui.bind("in:comment", "input")
		ui.bind("in:comment", "submit")
		ui.bind("in:comment", "focus")
		ui.bind("in:comment", "blur")
		if comment_draft ~= "" then
			ui.field("in:comment", comment_draft)
		end
	end

	-- Tactile 4-way bipolar buttons + Undo
	el(ui, "controls", "stage", "div", "sp-controls")
	btn(ui, "rate:veto", "controls", "sp-act-btn r-veto", "✕ Veto  ↓")
	btn(ui, "rate:pass", "controls", "sp-act-btn r-pass", "← Pass  ←")
	local undo_cls = "sp-act-btn sp-act-undo" .. (if not m.canUndo then " is-disabled" else "")
	btn(ui, "act:undo", "controls", undo_cls, "↺ Undo  Z")
	btn(ui, "rate:warm", "controls", "sp-act-btn r-warm", "♥ Warm  →")
	btn(ui, "rate:hell_yes", "controls", "sp-act-btn r-hell-yes", "★ Hell Yes  ↑")
end

local function render_round_done(ui: PaneUI, m: any)
	el(ui, "rdone", "body", "div", "sp-rdone")

	el(ui, "rd-head", "rdone", "div", "sp-rd-head")
	el(ui, "rd-title", "rd-head", "h2", "sp-rd-title", string.format("Round %d Complete", m.round))
	el(
		ui,
		"rd-sub",
		"rd-head",
		"p",
		"sp-muted",
		"Review your swipes, add an optional steering note, then deal the next refined deck or synthesize a final brief."
	)

	-- Steering + Next Round panel
	el(ui, "rd-next", "rdone", "div", "sp-panel sp-rd-next")
	el(ui, "rd-steer-lbl", "rd-next", "label", "sp-label", "Steering note for Round " .. tostring(m.round + 1) .. " (optional)")
	local is_new_st = not mounted["in:steering"]
	el(ui, "in:steering", "rd-next", "input", "sp-input")
	if is_new_st then
		ui.attr("in:steering", "placeholder", "e.g. Push weirder on the visuals, combine #1 and #4, keep scope solo-dev friendly…")
		ui.bind("in:steering", "input")
		ui.bind("in:steering", "submit")
		ui.bind("in:steering", "focus")
		ui.bind("in:steering", "blur")
		if m.steeringNote and m.steeringNote ~= "" then
			steering_draft = m.steeringNote
			ui.field("in:steering", steering_draft)
		elseif steering_draft ~= "" then
			ui.field("in:steering", steering_draft)
		end
		steering_initialized = true
	elseif not steering_initialized and m.steeringNote and m.steeringNote ~= "" then
		steering_draft = m.steeringNote
		ui.field("in:steering", steering_draft)
		steering_initialized = true
	end

	el(ui, "rd-actions", "rd-next", "div", "sp-rd-actions")
	if m.canUndo then
		btn(ui, "act:undo", "rd-actions", "sp-btn sp-btn-ghost", "↺ Undo Last Swipe")
	else
		remove_node(ui, "act:undo")
	end
	btn(ui, "act:synthesize", "rd-actions", "sp-btn", "Synthesize Final Brief")
	btn(ui, "act:next_round", "rd-actions", "sp-btn sp-btn-primary", string.format("Deal Round %d →", m.round + 1))

	-- Summary of this round's swiped cards
	el(ui, "rd-list", "rdone", "div", "sp-rd-list")
	clear_children(ui, "rd-list")
	if m.roundCards then
		for _, c in m.roundCards do
			if c.rating then
				local meta = RATING_META[c.rating] or { label = c.rating, glyph = "•", cls = "" }
				local rk = "rdc:" .. tostring(c.id)
				el(ui, rk, "rd-list", "div", "sp-mini-card " .. meta.cls)
				el(ui, rk .. ":h", rk, "div", "sp-mini-head")
				el(ui, rk .. ":b", rk .. ":h", "span", "sp-verdict-badge " .. meta.cls, meta.glyph .. " " .. meta.label)
				el(ui, rk .. ":t", rk .. ":h", "span", "sp-mini-title", tostring(c.title))
				el(ui, rk .. ":g", rk .. ":h", "span", "sp-card-tag", tostring(c.tag))
				if c.comment and c.comment ~= "" then
					el(ui, rk .. ":c", rk, "div", "sp-mini-note", "Note: " .. tostring(c.comment))
				end
			end
		end
	end
end

local function render_keeper_group(ui: PaneUI, parent: string, gid: string, heading: string, cls: string, cards: any)
	el(ui, "kg:" .. gid, parent, "section", "sp-kgroup")
	el(ui, "kgh:" .. gid, "kg:" .. gid, "div", "sp-kgroup-head " .. cls, string.format("%s (%d)", heading, #cards))
	if #cards == 0 then
		el(ui, "kge:" .. gid, "kg:" .. gid, "div", "sp-muted sp-kempty", "None yet.")
		return
	end
	for _, c in cards do
		local id = tostring(c.id)
		local ck = "kc:" .. id
		el(ui, ck, "kg:" .. gid, "div", "sp-kcard " .. cls)
		el(ui, ck .. ":top", ck, "div", "sp-kcard-top")
		el(ui, ck .. ":title", ck .. ":top", "span", "sp-kcard-title", tostring(c.title))
		el(ui, ck .. ":meta", ck .. ":top", "span", "sp-card-tag", string.format("%s · R%d", tostring(c.tag), c.round))
		el(ui, ck .. ":pitch", ck, "p", "sp-kcard-pitch", tostring(c.pitch))

		if editing_card_id == id then
			el(ui, ck .. ":ed", ck, "div", "sp-kedit")
			local ik = "edit_in:" .. id
			local is_new_ed = not mounted[ik]
			el(ui, ik, ck .. ":ed", "input", "sp-input sp-input-sm")
			if is_new_ed then
				ui.attr(ik, "placeholder", "Add or update note on this idea…")
				ui.bind(ik, "input")
				ui.bind(ik, "submit")
				ui.bind(ik, "focus")
				ui.bind(ik, "blur")
				ui.field(ik, editing_comment_draft)
				ui.focus(ik)
			end
			btn(ui, "save_note:" .. id, ck .. ":ed", "sp-btn sp-btn-sm sp-btn-primary", "Save")
			btn(ui, "cancel_note:" .. id, ck .. ":ed", "sp-btn sp-btn-sm sp-btn-ghost", "Cancel")
		else
			if c.comment and c.comment ~= "" then
				el(ui, ck .. ":note", ck, "div", "sp-mini-note", "Note: " .. tostring(c.comment))
			end
			el(ui, ck .. ":foot", ck, "div", "sp-kcard-foot")
			btn(
				ui,
				"edit_note:" .. id,
				ck .. ":foot",
				"sp-btn sp-btn-ghost sp-btn-xs",
				if c.comment and c.comment ~= "" then "Edit note" else "+ Note"
			)
			if c.rating ~= "hell_yes" then
				btn(ui, "reclass:" .. id .. ":hell_yes", ck .. ":foot", "sp-btn sp-btn-ghost sp-btn-xs", "★ Lock In")
			end
			if c.rating ~= "warm" then
				btn(ui, "reclass:" .. id .. ":warm", ck .. ":foot", "sp-btn sp-btn-ghost sp-btn-xs", "♥ Warm")
			end
			if c.rating ~= "veto" then
				btn(ui, "reclass:" .. id .. ":veto", ck .. ":foot", "sp-btn sp-btn-ghost sp-btn-xs", "✕ Veto")
			end
		end
	end
end

local function render_keepers(ui: PaneUI, m: any)
	el(ui, "keepers", "body", "div", "sp-keepers")

	el(ui, "kp-bar", "keepers", "div", "sp-kp-bar")
	el(ui, "kp-topic", "kp-bar", "div", "sp-kp-topic", m.topic or "")
	el(ui, "kp-acts", "kp-bar", "div", "sp-kp-acts")
	btn(ui, "act:copy_keepers", "kp-acts", "sp-btn sp-btn-sm", "Copy Markdown")
	btn(ui, "act:synthesize", "kp-acts", "sp-btn sp-btn-sm sp-btn-primary", "Synthesize Brief")

	if m.tasteRead and m.tasteRead ~= "" then
		el(ui, "kp-taste", "keepers", "div", "sp-taste")
		el(ui, "kp-taste-k", "kp-taste", "span", "sp-taste-k", "TASTE READ")
		el(ui, "kp-taste-v", "kp-taste", "span", "sp-taste-v", m.tasteRead)
	else
		remove_node(ui, "kp-taste")
	end

	el(ui, "kp-groups", "keepers", "div", "sp-kp-groups")
	clear_children(ui, "kp-groups")
	render_keeper_group(ui, "kp-groups", "hy", "★ Hell Yes — Locked In", "r-hell-yes", m.hellYes or {})
	render_keeper_group(ui, "kp-groups", "wm", "♥ Warm — Good Directions", "r-warm", m.warm or {})
	render_keeper_group(ui, "kp-groups", "vt", "✕ Hard Vetos — Banned", "r-veto", m.vetos or {})
end

local function render_synthesis(ui: PaneUI, m: any)
	el(ui, "synth", "body", "div", "sp-synth")
	el(ui, "synth-bar", "synth", "div", "sp-kp-bar")
	el(ui, "synth-h", "synth-bar", "div", "sp-kp-topic", "Synthesized Design Brief")
	el(ui, "synth-acts", "synth-bar", "div", "sp-kp-acts")
	if m.hasSynthesis then
		btn(ui, "act:copy_synthesis", "synth-acts", "sp-btn sp-btn-sm", "Copy Markdown")
	else
		remove_node(ui, "act:copy_synthesis")
	end
	if m.phase ~= "synthesizing" then
		remove_node(ui, "act:cancel_turn")
		btn(
			ui,
			"act:synthesize",
			"synth-acts",
			"sp-btn sp-btn-sm sp-btn-primary",
			if m.hasSynthesis then "Regenerate Brief" else "Generate Brief"
		)
	else
		remove_node(ui, "act:synthesize")
		btn(ui, "act:cancel_turn", "synth-acts", "sp-btn sp-btn-sm sp-btn-ghost", "Cancel")
	end

	if m.hasSynthesis then
		remove_node(ui, "synth-empty")
		remove_node(ui, "work")
		local is_new_emb = not mounted["synth-md"]
		el(ui, "synth-md", "synth", "div", "sp-synth-md")
		if is_new_emb then
			ui.embed("synth-md", "native", "synthesis")
		end
	elseif m.phase == "synthesizing" then
		remove_node(ui, "synth-md")
		remove_node(ui, "synth-empty")
		render_progress(ui, "synth", m)
	else
		remove_node(ui, "synth-md")
		remove_node(ui, "work")
		el(ui, "synth-empty", "synth", "div", "sp-empty")
		el(
			ui,
			"synth-ep",
			"synth-empty",
			"p",
			"sp-muted",
			"Swipe at least one round, then click Generate Brief to have the ACP agent distill your keepers, comments, and vetos into a clean Markdown design doc."
		)
	end
end

local function section_signature(m: any): string
	if m.phase == "setup" then
		return "setup"
	end
	if m.tab == "keepers" then
		return "keepers"
	end
	if m.tab == "synthesis" then
		return "synthesis"
	end
	if m.phase == "dealing" or m.phase == "synthesizing" then
		return "dealing"
	end
	if m.phase == "swiping" then
		return "swiping"
	end
	return "round_done"
end

local function render(ui: PaneUI, m: any)
	state_model = m

	local root_new = not mounted["app"]
	el(ui, "app", "", "div", "sp-app")
	if root_new then
		ui.attr("app", "tabindex", "0")
		ui.shortcut("app", "up", "rate:hell_yes", { label = "Rate: Hell Yes (Lock In)", category = "Spark" })
		ui.shortcut("app", "right", "rate:warm", { label = "Rate: Warm (Explore)", category = "Spark" })
		ui.shortcut("app", "left", "rate:pass", { label = "Rate: Pass", category = "Spark" })
		ui.shortcut("app", "down", "rate:veto", { label = "Rate: Hard Veto", category = "Spark" })
		ui.shortcut("app", "1", "rate:hell_yes", { label = "Rate: Hell Yes", category = "Spark" })
		ui.shortcut("app", "2", "rate:warm", { label = "Rate: Warm", category = "Spark" })
		ui.shortcut("app", "3", "rate:pass", { label = "Rate: Pass", category = "Spark" })
		ui.shortcut("app", "4", "rate:veto", { label = "Rate: Hard Veto", category = "Spark" })
		ui.shortcut("app", "c", "focus_comment", { label = "Focus card comment", category = "Spark" })
		ui.shortcut("app", "z", "undo", { label = "Undo last swipe", category = "Spark" })
		ui.shortcut("app", "escape", "blur_input", { label = "Return to deck keys", category = "Spark" })
	end

	render_header(ui, m)
	el(ui, "banners", "app", "div", "sp-banners")
	render_banners(ui, m)
	el(ui, "body", "app", "main", "sp-body")

	local sig = section_signature(m)
	if sig ~= last_section_sig then
		clear_children(ui, "body")
		if sig ~= "swiping" then
			active_card_id = nil
		end
		last_section_sig = sig
	end

	if sig == "setup" then
		render_setup(ui, m)
	elseif sig == "dealing" then
		render_dealing(ui, m)
	elseif sig == "swiping" then
		render_swipe_deck(ui, m)
	elseif sig == "round_done" then
		render_round_done(ui, m)
	elseif sig == "keepers" then
		render_keepers(ui, m)
	elseif sig == "synthesis" then
		render_synthesis(ui, m)
	end
end

local function submit_rating(ui: PaneUI, rating: string)
	if not state_model or state_model.phase ~= "swiping" or state_model.tab ~= "deck" then
		return
	end
	local card = state_model.activeCard
	if not card then
		return
	end
	local note = comment_draft
	comment_draft = ""
	if mounted["in:comment"] then
		ui.field("in:comment", "")
	end
	ui.send(tostring(card.id), "rate", rating .. "\t" .. note)
end

local function find_card_comment(m: any, id: string): string
	for _, list in { m.hellYes, m.warm, m.vetos, m.roundCards } do
		if list then
			for _, c in list do
				if tostring(c.id) == id then
					return tostring(c.comment or "")
				end
			end
		end
	end
	return ""
end

return {
	mount = function(ui: PaneUI, model: any)
		render(ui, model)
	end,

	update = function(ui: PaneUI, model: any)
		render(ui, model)
	end,

	event = function(ui: PaneUI, ev: PaneEvent)
		local k = ev.key
		local e = ev.ev
		local v = ev.value

		-- Focus tracking so arrow shortcuts never fire while editing text fields
		if e == "focus" then
			if string.sub(k, 1, 3) == "in:" or string.sub(k, 1, 8) == "edit_in:" then
				focused_field = k
			end
			return
		elseif e == "blur" then
			if focused_field == k then
				focused_field = nil
			end
			return
		end

		-- Text inputs
		if e == "input" then
			if k == "in:topic" then
				topic_draft = v
				ui.send("topic", "set_topic", v)
			elseif k == "in:custom_cmd" then
				custom_cmd_draft = v
				ui.send("custom_cmd", "set_custom_cmd", v)
			elseif k == "in:model" then
				model_query = v
				if state_model and state_model.modelPicker then
					render_model_list(ui, state_model)
				end
			elseif k == "in:comment" then
				comment_draft = v
			elseif k == "in:steering" then
				steering_draft = v
				ui.send("steering", "set_steering", v)
			elseif string.sub(k, 1, 8) == "edit_in:" then
				editing_comment_draft = v
			end
			return
		end

		if e == "submit" then
			if k == "in:comment" then
				-- Lock comment draft and return focus to deck so arrows swipe immediately
				focused_field = nil
				ui.focus("app")
			elseif k == "in:model" then
				local picker = state_model and state_model.modelPicker
				local first = picker and matching_models(picker.models, model_query)[1]
				if first and model_query ~= "" then
					ui.send("model", "select_model", first.id)
				end
			elseif k == "in:steering" then
				ui.send("next_round", "next_round", steering_draft)
			elseif string.sub(k, 1, 8) == "edit_in:" then
				local cid = string.sub(k, 9)
				editing_card_id = nil
				focused_field = nil
				ui.send(cid, "edit_card_comment", editing_comment_draft)
			end
			return
		end

		-- Native 4-direction card swipe gesture
		if e == "swipe" then
			local kind, _dir, action = string.match(v, "^(%S+)%s+(%S+)%s*(.*)$")
			if kind == "commit" and action ~= "" then
				submit_rating(ui, action)
			end
			return
		end

		-- Keyboard shortcuts
		if e == "shortcut" then
			if v == "start_session" then
				ui.send("start", "start", topic_draft)
				return
			elseif v == "close_models" then
				ui.send("model", "toggle_models", "")
				return
			elseif v == "blur_input" then
				focused_field = nil
				if editing_card_id ~= nil then
					editing_card_id = nil
					if state_model then
						render(ui, state_model)
					end
				end
				ui.focus("app")
				return
			end

			-- Do not hijack typing in any text field
			if focused_field ~= nil then
				return
			end

			if v == "focus_comment" then
				if state_model and state_model.phase == "swiping" and mounted["in:comment"] then
					ui.focus("in:comment")
				end
			elseif v == "undo" then
				if state_model and state_model.canUndo then
					ui.send("undo", "undo", "")
				end
			elseif string.sub(v, 1, 5) == "rate:" then
				submit_rating(ui, string.sub(v, 6))
			end
			return
		end

		-- Button clicks
		if e == "click" then
			if string.sub(k, 1, 7) == "preset:" then
				ui.send("preset", "select_preset", string.sub(k, 8))
			elseif k == "act:toggle_models" then
				ui.send("model", "toggle_models", "")
			elseif string.sub(k, 1, 6) == "model:" then
				ui.send("model", "select_model", string.sub(k, 7))
			elseif string.sub(k, 1, 5) == "size:" then
				ui.send("size", "set_deck_size", string.sub(k, 6))
			elseif k == "act:toggle_cwd" then
				ui.send("cwd", "toggle_cwd", "")
			elseif k == "act:start" then
				ui.send("start", "start", topic_draft)
			elseif string.sub(k, 1, 5) == "rate:" then
				submit_rating(ui, string.sub(k, 6))
			elseif k == "act:undo" then
				ui.send("undo", "undo", "")
			elseif k == "act:refine_early" then
				ui.send("refine_early", "refine_early", "")
			elseif k == "act:next_round" then
				ui.send("next_round", "next_round", steering_draft)
			elseif k == "act:reformat" then
				ui.send("reformat", "reformat", "")
			elseif k == "act:cancel_turn" then
				ui.send("cancel", "cancel_turn", "")
			elseif k == "act:synthesize" then
				ui.send("synthesize", "synthesize", "")
			elseif k == "act:copy_keepers" then
				ui.send("copy_keepers", "copy_keepers", "")
			elseif k == "act:copy_synthesis" then
				ui.send("copy_synthesis", "copy_synthesis", "")
			elseif k == "act:new_session" then
				editing_card_id = nil
				ui.send("new_session", "new_session", "")
			elseif string.sub(k, 1, 4) == "tab:" then
				editing_card_id = nil
				ui.send("tab", "tab", string.sub(k, 5))
			elseif string.sub(k, 1, 5) == "perm:" then
				-- perm:<request index>:<option index, 0 to cancel>
				local i, j = string.match(k, "^perm:(%d+):(%d+)$")
				local permission = state_model and state_model.permissions[tonumber(i)]
				if permission then
					local opt = permission.options[tonumber(j)]
					ui.send(permission.id, "permission", if opt then opt.optionId else "")
				end
			elseif string.sub(k, 1, 10) == "edit_note:" then
				local cid = string.sub(k, 11)
				editing_card_id = cid
				editing_comment_draft = if state_model then find_card_comment(state_model, cid) else ""
				if state_model then
					render(ui, state_model)
				end
			elseif string.sub(k, 1, 10) == "save_note:" then
				local cid = string.sub(k, 11)
				editing_card_id = nil
				focused_field = nil
				ui.send(cid, "edit_card_comment", editing_comment_draft)
			elseif string.sub(k, 1, 12) == "cancel_note:" then
				editing_card_id = nil
				focused_field = nil
				if state_model then
					render(ui, state_model)
				end
			elseif string.sub(k, 1, 8) == "reclass:" then
				local cid, rating = string.match(k, "^reclass:([^:]+):(.+)$")
				if cid and rating then
					ui.send(cid, "reclassify_card", rating)
				end
			end
		end
	end,
}
