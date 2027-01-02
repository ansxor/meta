--!strict
-- Spark Deck service half: manages ACP agent subprocess, round state, taste profile, and persistence.

local acp = require("./acp")
local agents = require("./agents")
local protocol = require("./protocol")

type Card = protocol.Card
type AgentPreset = agents.AgentPreset
type PermissionRequest = acp.PermissionRequest

type Rating = "hell_yes" | "warm" | "pass" | "veto"

type Tool = {
	id: string,
	title: string,
	status: string,
}

type State = {
	phase: "setup" | "dealing" | "swiping" | "round_done" | "synthesizing",
	tab: "deck" | "keepers" | "synthesis",
	presets: { AgentPreset },
	selected_preset: string, -- preset id or "__custom__"
	custom_cmd: string,
	selected_model: string, -- ACP model id, or "" for the agent's default
	model_picker: boolean,
	topic: string,
	deck_size: number,
	use_cwd: boolean,
	cwd: string?,

	round: number,
	seq: number,
	taste_read: string,
	cards: { Card }, -- all cards across all rounds
	round_ids: { string }, -- ordered card ids in current round
	cursor: number, -- 1-based index into round_ids for current unswiped card
	undo_stack: { { id: string, prev_cursor: number, prev_comment: string? } },
	steering_note: string,
	synthesis_md: string,

	-- Live ACP session (transient, not saved)
	client: acp.Client?,
	agent_label: string,
	pending_prompt: string?,
	pending_kind: ("deck" | "synthesis")?,
	status_text: string,
	stream_preview: string,
	tools: { Tool }, -- tool calls of the current turn, oldest first
	turn_started: number,
	error_text: string?,
	raw_failed_reply: string?,
	permissions: { PermissionRequest }, -- agents ask for parallel tool calls all at once
	render_scheduled: boolean,
	stopped: boolean,
}

local VALID_RATINGS: { [string]: boolean } = {
	hell_yes = true,
	warm = true,
	pass = true,
	veto = true,
}

local function trim(s: string): string
	return (string.match(s, "^%s*(.-)%s*$") or "")
end

local function is_pane_alive(pane: number): boolean
	for _, p in tern.pane.list() do
		if p.pane == pane then
			return true
		end
	end
	return false
end

local function find_preset(state: State, id: string): AgentPreset?
	for _, p in state.presets do
		if p.id == id then
			return p
		end
	end
	return nil
end

local function find_card(state: State, id: string): Card?
	for _, c in state.cards do
		if c.id == id then
			return c
		end
	end
	return nil
end

local function round_cards(state: State): { Card }
	local out: { Card } = {}
	for _, id in state.round_ids do
		local c = find_card(state, id)
		if c then
			table.insert(out, c)
		end
	end
	return out
end

local function filter_by_rating(cards: { Card }, rating: string): { Card }
	local out: { Card } = {}
	for _, c in cards do
		if c.rating == rating then
			table.insert(out, c)
		end
	end
	return out
end

-- Updates carry only the fields that changed, so the title usually comes once, with the first one.
local function track_tool(state: State, id: string, title: string?, status: string?)
	for _, tool in state.tools do
		if tool.id == id then
			tool.title = title or tool.title
			tool.status = status or tool.status
			return
		end
	end
	table.insert(state.tools, { id = id, title = title or "Tool call", status = status or "pending" })
end

local function has_running_tool(state: State): boolean
	for _, tool in state.tools do
		if tool.status ~= "completed" and tool.status ~= "failed" then
			return true
		end
	end
	return false
end

local function schedule_render(state: State, cx: BlockCx)
	if state.stopped or state.render_scheduled then
		return
	end
	state.render_scheduled = true
	tern.timer(100, function()
		state.render_scheduled = false
		if not state.stopped and is_pane_alive(cx.pane) then
			cx:render()
		end
	end)
end

local function stop_client(state: State)
	local client = state.client
	state.client = nil
	state.permissions = {}
	state.pending_prompt = nil
	if client then
		client:close()
	end
end

local function switch_agent(state: State)
	stop_client(state)
	state.selected_model = ""
	state.model_picker = false
end

local function fail(state: State, cx: BlockCx, message: string)
	state.error_text = message
	state.permissions = {}
	state.model_picker = false
	if state.phase ~= "setup" then
		state.phase = if #state.cards == 0 then "setup" else "round_done"
	end
	cx:status("error", { msg = message })
	cx:render()
end

local function working_text(state: State): string
	return if state.pending_kind == "synthesis"
		then "Synthesizing design brief…"
		else string.format("Dealing Round %d…", state.round)
end

local function send_pending(state: State, cx: BlockCx)
	local client, prompt_text = state.client, state.pending_prompt
	if not (client and prompt_text) then
		return
	end
	state.pending_prompt = nil
	state.status_text = working_text(state)
	cx:status("working", { msg = state.status_text })
	local model = if state.selected_model ~= "" then state.selected_model else client.default_model
	client:use_model(model, function()
		client:prompt(prompt_text)
	end)
end

-- Launches the selected agent. Any pending prompt is sent once its handshake completes.
local function connect(state: State, cx: BlockCx): boolean
	stop_client(state)
	local preset: AgentPreset? = if state.selected_preset ~= "__custom__"
		then find_preset(state, state.selected_preset)
		else nil
	local argv, env = agents.build_argv(preset, state.custom_cmd)
	if #argv == 0 then
		fail(state, cx, "Pick an ACP agent or enter a custom ACP command first.")
		return false
	end

	state.agent_label = if preset then preset.name else argv[1]
	state.status_text = "Connecting to " .. state.agent_label .. " via ACP…"

	local client, err = acp.start(argv, { cwd = state.cwd, env = env }, {
		on_ready = function(_session_id, agent_name)
			if state.stopped or not is_pane_alive(cx.pane) then
				stop_client(state)
				return
			end
			if agent_name and agent_name ~= "" then
				state.agent_label = agent_name
			end
			send_pending(state, cx)
			cx:render()
		end,

		on_chunk = function(chunk_kind, text)
			if state.stopped or not is_pane_alive(cx.pane) then
				return
			end
			if state.pending_kind == "synthesis" and chunk_kind == "message" then
				state.synthesis_md ..= text
			end
			state.stream_preview ..= text
			if #state.stream_preview > 600 then
				state.stream_preview = string.sub(state.stream_preview, -600)
			end
			if chunk_kind == "thought" then
				state.status_text = "Thinking…"
			elseif state.pending_kind == "synthesis" then
				state.status_text = "Writing design brief…"
			else
				state.status_text = string.format("Drafting Round %d cards…", state.round)
			end
			schedule_render(state, cx)
		end,

		on_tool = function(id, title, status)
			if state.stopped or not is_pane_alive(cx.pane) then
				return
			end
			track_tool(state, id, title, status)
			state.status_text = if has_running_tool(state) then "Running tools…" else "Thinking…"
			schedule_render(state, cx)
		end,

		on_permission = function(req)
			if state.stopped or not is_pane_alive(cx.pane) then
				return
			end
			table.insert(state.permissions, req)
			cx:status("blocked", { msg = req.title, kind = "permission" })
			cx:render()
		end,

		on_prompt_done = function(stop_reason, full_text)
			if state.stopped or not is_pane_alive(cx.pane) then
				return
			end
			state.permissions = {}

			if stop_reason == "cancelled" then
				state.phase = if #state.round_ids > 0 and state.cursor <= #state.round_ids
					then "swiping"
					elseif #state.cards > 0 then "round_done"
					else "setup"
				state.status_text = "Cancelled"
				cx:status("idle", { msg = "Cancelled" })
				cx:render()
				return
			end

			if state.pending_kind == "synthesis" then
				local final_md = trim(full_text)
				if final_md ~= "" then
					state.synthesis_md = final_md
				end
				state.phase = if #state.round_ids > 0 and state.cursor <= #state.round_ids
					then "swiping"
					else "round_done"
				state.tab = "synthesis"
				state.status_text = "Design brief ready"
				cx:status("done", { msg = "Design brief ready" })
				cx:toast("success", "Spark brief synthesized")
				cx:render()
				cx:save()
				return
			end

			local parsed, parse_err = protocol.extract_deck(full_text)
			if not parsed then
				state.error_text = parse_err or "Failed to parse card deck."
				state.raw_failed_reply = string.sub(full_text, 1, 1400)
				state.phase = if #state.cards == 0 then "setup" else "round_done"
				cx:status("error", { msg = "Could not parse deck JSON" })
				cx:render()
				return
			end

			if parsed.taste_read and parsed.taste_read ~= "" then
				state.taste_read = parsed.taste_read
			end

			local new_ids: { string } = {}
			for _, raw_card in parsed.cards do
				state.seq += 1
				local id = "c" .. tostring(state.seq)
				local card: Card = {
					id = id,
					round = state.round,
					title = raw_card.title,
					tag = raw_card.tag,
					pitch = raw_card.pitch,
					points = raw_card.points,
					wildcard = raw_card.wildcard,
					rating = nil,
					comment = nil,
				}
				table.insert(state.cards, card)
				table.insert(new_ids, id)
			end

			state.round_ids = new_ids
			state.cursor = 1
			state.undo_stack = {}
			state.steering_note = ""
			state.phase = "swiping"
			state.tab = "deck"
			state.status_text = string.format("Round %d ready (%d cards)", state.round, #new_ids)
			cx:status("done", { msg = state.status_text })
			cx:render()
			cx:save()
		end,

		on_error = function(msg)
			if state.stopped or not is_pane_alive(cx.pane) then
				return
			end
			fail(state, cx, msg)
		end,

		on_exit = function(status, stderr_tail)
			if state.stopped or not is_pane_alive(cx.pane) then
				return
			end
			state.permissions = {}
			if state.phase == "dealing" or state.phase == "synthesizing" or state.model_picker then
				local detail = if stderr_tail ~= "" then (": " .. string.sub(stderr_tail, 1, 240)) else ""
				fail(state, cx, string.format("ACP agent exited (status %d)%s", status, detail))
			end
		end,
	})

	if not client then
		fail(state, cx, err or "Could not start ACP agent.")
		return false
	end

	state.client = client
	return true
end

local function dispatch_prompt(state: State, cx: BlockCx, prompt_text: string, kind: "deck" | "synthesis")
	state.error_text = nil
	state.model_picker = false
	state.raw_failed_reply = nil
	state.stream_preview = ""
	state.tools = {}
	state.turn_started = tern.now()
	state.permissions = {}
	state.pending_kind = kind

	if kind == "deck" then
		state.phase = "dealing"
		state.tab = "deck"
	else
		state.phase = "synthesizing"
		state.tab = "synthesis"
	end
	state.status_text = working_text(state)
	cx:status("working", { msg = state.status_text })

	if not (state.client and state.client.alive) and not connect(state, cx) then
		return
	end
	state.pending_prompt = prompt_text
	if state.client and state.client.ready then
		send_pending(state, cx)
	end
	cx:render()
end

local function start_session(state: State, cx: BlockCx)
	local topic = trim(state.topic)
	if topic == "" then
		state.error_text = "Describe what you want to brainstorm or design first."
		cx:render()
		return
	end
	-- A session opened only to list models has no history, so the first round can use it.
	if state.client and state.client.prompted then
		stop_client(state)
	end
	state.round = 1
	state.seq = 0
	state.taste_read = ""
	state.cards = {}
	state.round_ids = {}
	state.cursor = 1
	state.undo_stack = {}
	state.steering_note = ""
	state.synthesis_md = ""

	local prompt_text = protocol.round_one_prompt(topic, state.deck_size, state.use_cwd, state.cwd)
	dispatch_prompt(state, cx, prompt_text, "deck")
end

local function deal_next_round(state: State, cx: BlockCx)
	local prev_round = round_cards(state)
	local rated_any = false
	for _, c in prev_round do
		if c.rating ~= nil then
			rated_any = true
			break
		end
	end
	if not rated_any and #state.cards == 0 then
		start_session(state, cx)
		return
	end

	state.round += 1
	local keepers = filter_by_rating(state.cards, "hell_yes")
	local vetos = filter_by_rating(state.cards, "veto")
	local prompt_text: string
	if state.client and state.client.alive and state.client.ready then
		prompt_text = protocol.next_round_prompt(
			state.round,
			state.deck_size,
			prev_round,
			keepers,
			vetos,
			state.steering_note
		)
	else
		-- Cold restart of ACP process (e.g. after daemon reload): include original brief + full taste history
		local warm = filter_by_rating(state.cards, "warm")
		local combined: { Card } = {}
		for _, c in keepers do
			table.insert(combined, c)
		end
		for _, c in warm do
			table.insert(combined, c)
		end
		for _, c in vetos do
			table.insert(combined, c)
		end
		prompt_text = "ORIGINAL BRAINSTORMING BRIEF:\n"
			.. state.topic
			.. "\n\n"
			.. protocol.next_round_prompt(
				state.round,
				state.deck_size,
				combined,
				keepers,
				vetos,
				state.steering_note
			)
	end
	dispatch_prompt(state, cx, prompt_text, "deck")
end

local function request_reformat(state: State, cx: BlockCx)
	if not (state.client and state.client.alive and state.client.ready) then
		deal_next_round(state, cx)
		return
	end
	local nudge = "Your previous reply could not be parsed as the required JSON deck. "
		.. "Reply with ONLY a valid JSON object containing `taste_read` and `cards` (each with `title`, `tag`, `pitch`, `points`, `wildcard`). No extra prose."
	dispatch_prompt(state, cx, nudge, "deck")
end

local function request_synthesis(state: State, cx: BlockCx)
	state.synthesis_md = ""
	local prompt_text = protocol.synthesis_prompt(state.topic, state.cards, state.taste_read)
	dispatch_prompt(state, cx, prompt_text, "synthesis")
end

local function rate_current_card(state: State, cx: BlockCx, card_id: string, rating: string, comment: string)
	if not VALID_RATINGS[rating] then
		return
	end
	local current_id = state.round_ids[state.cursor]
	if current_id ~= card_id then
		return
	end
	local card = find_card(state, card_id)
	if not card then
		return
	end
	local clean_comment = trim(comment)
	table.insert(state.undo_stack, {
		id = card.id,
		prev_cursor = state.cursor,
		prev_comment = card.comment,
	})
	card.rating = rating
	card.comment = if clean_comment ~= "" then clean_comment else nil

	state.cursor += 1
	if state.cursor > #state.round_ids then
		state.phase = "round_done"
		cx:status("idle", { msg = string.format("Round %d swiped", state.round) })
	end
	cx:render()
	cx:save()
end

local function undo_last_swipe(state: State, cx: BlockCx)
	local top = table.remove(state.undo_stack)
	if not top then
		return
	end
	local card = find_card(state, top.id)
	if not card then
		return
	end
	card.rating = nil
	card.comment = top.prev_comment
	state.cursor = top.prev_cursor
	state.phase = "swiping"
	state.tab = "deck"
	cx:render()
	cx:save()
end

local function serialize_card(c: Card): { [string]: any }
	return {
		id = c.id,
		round = c.round,
		title = c.title,
		tag = c.tag,
		pitch = c.pitch,
		points = tern.json.array(c.points),
		wildcard = c.wildcard,
		rating = c.rating,
		comment = c.comment,
	}
end

local function build_model(state: State): { [string]: any }
	local presets_out = {}
	for _, p in state.presets do
		table.insert(presets_out, {
			id = p.id,
			name = p.name,
			source = p.source,
			detail = p.detail,
		})
	end

	local active_card: { [string]: any }? = nil
	local peek_card: { [string]: any }? = nil
	if state.phase == "swiping" then
		local cur_id = state.round_ids[state.cursor]
		if cur_id then
			local c = find_card(state, cur_id)
			if c then
				active_card = serialize_card(c)
			end
		end
		local next_id = state.round_ids[state.cursor + 1]
		if next_id then
			local nc = find_card(state, next_id)
			if nc then
				peek_card = serialize_card(nc)
			end
		end
	end

	local cur_round_out = {}
	for _, c in round_cards(state) do
		table.insert(cur_round_out, serialize_card(c))
	end

	local hell_yes_out = {}
	local warm_out = {}
	local veto_out = {}
	local pass_count = 0
	for _, c in state.cards do
		if c.rating == "hell_yes" then
			table.insert(hell_yes_out, serialize_card(c))
		elseif c.rating == "warm" then
			table.insert(warm_out, serialize_card(c))
		elseif c.rating == "veto" then
			table.insert(veto_out, serialize_card(c))
		elseif c.rating == "pass" then
			pass_count += 1
		end
	end

	local permissions_out = {}
	for _, p in state.permissions do
		table.insert(permissions_out, {
			id = tostring(p.rpcId),
			title = p.title,
			detail = p.detail,
			options = tern.json.array(p.options),
		})
	end

	local picker_out: { [string]: any }? = nil
	if state.model_picker and state.client then
		picker_out = {
			ready = state.client.ready,
			defaultModel = state.client.default_model or "",
			models = tern.json.array(state.client.models),
		}
	end

	local model: { [string]: any } = {
		phase = state.phase,
		tab = state.tab,
		presets = tern.json.array(presets_out),
		selectedPreset = state.selected_preset,
		customCmd = state.custom_cmd,
		selectedModel = state.selected_model,
		modelPicker = picker_out,
		topic = state.topic,
		deckSize = state.deck_size,
		useCwd = state.use_cwd,
		cwd = state.cwd or "",
		round = state.round,
		totalInRound = #state.round_ids,
		cursor = state.cursor,
		canUndo = #state.undo_stack > 0,
		agentLabel = state.agent_label,
		agentConnected = state.client ~= nil and state.client.alive and state.client.ready,
		tasteRead = state.taste_read,
		activeCard = active_card,
		peekCard = peek_card,
		roundCards = tern.json.array(cur_round_out),
		hellYes = tern.json.array(hell_yes_out),
		warm = tern.json.array(warm_out),
		vetos = tern.json.array(veto_out),
		counts = {
			hellYes = #hell_yes_out,
			warm = #warm_out,
			pass = pass_count,
			veto = #veto_out,
			total = #state.cards,
		},
		steeringNote = state.steering_note,
		statusText = if #state.permissions > 0 then "Waiting for your permission" else state.status_text,
		elapsed = math.floor((tern.now() - state.turn_started) / 1000),
		streamPreview = state.stream_preview,
		tools = tern.json.array(state.tools),
		errorText = state.error_text or "",
		canReformat = state.raw_failed_reply ~= nil and state.client ~= nil and state.client.alive,
		permissions = tern.json.array(permissions_out),
		hasSynthesis = trim(state.synthesis_md) ~= "",
	}

	if trim(state.synthesis_md) ~= "" then
		model.nativeLeaves = {
			synthesis = {
				kind = "markdown",
				text = state.synthesis_md,
			},
		}
	end

	return model
end

local deck_block: BlockDef<State> = {
	init = function(cx, args, saved)
		local presets = agents.discover()
		local default_preset = if #presets > 0 then presets[1].id else "__custom__"
		local initial_topic = if #args > 0 then table.concat(args, " ") else ""

		local state: State = {
			phase = "setup",
			tab = "deck",
			presets = presets,
			selected_preset = default_preset,
			custom_cmd = "",
			selected_model = "",
			model_picker = false,
			topic = initial_topic,
			deck_size = 7,
			use_cwd = false,
			cwd = cx.cwd,

			round = 1,
			seq = 0,
			taste_read = "",
			cards = {},
			round_ids = {},
			cursor = 1,
			undo_stack = {},
			steering_note = "",
			synthesis_md = "",

			client = nil,
			agent_label = if #presets > 0 then presets[1].name else "Custom ACP",
			pending_prompt = nil,
			pending_kind = nil,
			status_text = "",
			stream_preview = "",
			tools = {},
			turn_started = 0,
			error_text = nil,
			raw_failed_reply = nil,
			permissions = {},
			render_scheduled = false,
			stopped = false,
		}

		if type(saved) == "table" then
			if type(saved.selected_preset) == "string" then
				if saved.selected_preset == "__custom__" or find_preset(state, saved.selected_preset) then
					state.selected_preset = saved.selected_preset
					if type(saved.selected_model) == "string" then
						state.selected_model = saved.selected_model
					end
				end
			end
			if type(saved.custom_cmd) == "string" then
				state.custom_cmd = saved.custom_cmd
			end
			if type(saved.topic) == "string" and saved.topic ~= "" then
				state.topic = saved.topic
			end
			if type(saved.deck_size) == "number" then
				state.deck_size = saved.deck_size
			end
			if type(saved.use_cwd) == "boolean" then
				state.use_cwd = saved.use_cwd
			end
			if type(saved.round) == "number" then
				state.round = saved.round
			end
			if type(saved.seq) == "number" then
				state.seq = saved.seq
			end
			if type(saved.taste_read) == "string" then
				state.taste_read = saved.taste_read
			end
			if type(saved.steering_note) == "string" then
				state.steering_note = saved.steering_note
			end
			if type(saved.synthesis_md) == "string" then
				state.synthesis_md = saved.synthesis_md
			end
			if type(saved.agent_label) == "string" and saved.agent_label ~= "" then
				state.agent_label = saved.agent_label
			end
			if type(saved.cards) == "table" then
				state.cards = saved.cards
			end
			if type(saved.round_ids) == "table" then
				state.round_ids = saved.round_ids
			end
			if type(saved.cursor) == "number" then
				state.cursor = saved.cursor
			end
			if #state.cards > 0 then
				if #state.round_ids > 0 and state.cursor <= #state.round_ids then
					state.phase = "swiping"
				else
					state.phase = "round_done"
				end
			end
		end

		return state
	end,

	title = function(state)
		local short = trim(state.topic)
		if #short > 26 then
			short = string.sub(short, 1, 25) .. "…"
		end
		if state.phase == "setup" then
			return "Spark Deck"
		elseif short ~= "" then
			return string.format("Spark R%d · %s", state.round, short)
		end
		return string.format("Spark · Round %d", state.round)
	end,

	model = function(state, _cx)
		return build_model(state)
	end,

	event = function(state, ev, cx)
		local name = tostring(ev.ev or "")
		local key = tostring(ev.key or "")
		local val = tostring(ev.value or "")

		if name == "select_preset" then
			if val ~= state.selected_preset then
				switch_agent(state)
			end
			state.selected_preset = val
			local p = find_preset(state, val)
			if p then
				state.agent_label = p.name
			end
			state.error_text = nil
		elseif name == "set_custom_cmd" then
			switch_agent(state)
			state.custom_cmd = val
			state.selected_preset = "__custom__"
		elseif name == "toggle_models" then
			state.model_picker = not state.model_picker
			if state.model_picker then
				state.error_text = nil
				if not (state.client and state.client.alive) then
					connect(state, cx)
				end
			end
		elseif name == "select_model" then
			state.selected_model = val
			state.model_picker = false
		elseif name == "set_topic" then
			state.topic = val
		elseif name == "set_deck_size" then
			local n = tonumber(val)
			if n == 5 or n == 7 or n == 10 then
				state.deck_size = n
			end
		elseif name == "toggle_cwd" then
			state.use_cwd = not state.use_cwd
		elseif name == "start" then
			-- Optional packed topic if sent directly with start
			if val ~= "" then
				state.topic = val
			end
			start_session(state, cx)
		elseif name == "rate" then
			-- value format: "<rating>\t<optional comment>"
			local tab_pos = string.find(val, "\t", 1, true)
			local rating = if tab_pos then string.sub(val, 1, tab_pos - 1) else val
			local comment = if tab_pos then string.sub(val, tab_pos + 1) else ""
			rate_current_card(state, cx, key, rating, comment)
		elseif name == "undo" then
			undo_last_swipe(state, cx)
		elseif name == "refine_early" then
			state.phase = "round_done"
			state.tab = "deck"
			cx:render()
		elseif name == "set_steering" then
			state.steering_note = val
		elseif name == "next_round" then
			if val ~= "" then
				state.steering_note = val
			end
			deal_next_round(state, cx)
		elseif name == "reformat" then
			request_reformat(state, cx)
		elseif name == "cancel_turn" then
			if state.client and state.client.alive then
				state.client:cancel()
				for _, p in state.permissions do
					state.client:respond_permission(p.rpcId, nil)
				end
				state.permissions = {}
			end
		elseif name == "permission" then
			for i, p in state.permissions do
				if tostring(p.rpcId) == key and state.client then
					table.remove(state.permissions, i)
					state.client:respond_permission(p.rpcId, if val ~= "" then val else nil)
					break
				end
			end
			local next_up = state.permissions[1]
			if next_up then
				cx:status("blocked", { msg = next_up.title, kind = "permission" })
			else
				cx:status("working", { msg = state.status_text })
			end
		elseif name == "tab" then
			if val == "deck" or val == "keepers" or val == "synthesis" then
				state.tab = val :: any
			end
		elseif name == "edit_card_comment" then
			local c = find_card(state, key)
			if c then
				local cleaned = trim(val)
				c.comment = if cleaned ~= "" then cleaned else nil
			end
		elseif name == "reclassify_card" then
			local c = find_card(state, key)
			if c and VALID_RATINGS[val] then
				c.rating = val
			end
		elseif name == "synthesize" then
			request_synthesis(state, cx)
		elseif name == "copy_keepers" then
			local md = protocol.export_keepers_markdown(state.topic, state.cards, state.taste_read)
			cx:copy(md)
			cx:toast("success", "Copied keepers as Markdown")
		elseif name == "copy_synthesis" then
			if trim(state.synthesis_md) ~= "" then
				cx:copy(state.synthesis_md)
				cx:toast("success", "Copied design brief")
			end
		elseif name == "new_session" then
			stop_client(state)
			state.phase = "setup"
			state.tab = "deck"
			state.error_text = nil
			state.raw_failed_reply = nil
			state.status_text = ""
			cx:status(nil)
		end
	end,

	save = function(state)
		local saved_cards = {}
		for _, c in state.cards do
			table.insert(saved_cards, serialize_card(c))
		end
		return {
			selected_preset = state.selected_preset,
			custom_cmd = state.custom_cmd,
			selected_model = state.selected_model,
			topic = state.topic,
			deck_size = state.deck_size,
			use_cwd = state.use_cwd,
			round = state.round,
			seq = state.seq,
			taste_read = state.taste_read,
			steering_note = state.steering_note,
			synthesis_md = state.synthesis_md,
			agent_label = state.agent_label,
			cards = tern.json.array(saved_cards),
			round_ids = tern.json.array(state.round_ids),
			cursor = state.cursor,
		}
	end,

	unmount = function(state, _cx)
		state.stopped = true
		stop_client(state)
	end,
}

tern.block.define("deck", deck_block)
