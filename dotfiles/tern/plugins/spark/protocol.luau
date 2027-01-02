-- Prompt builders, taste-profile formatting, and resilient JSON deck extraction.

local M = {}

export type Card = {
	id: string,
	round: number,
	title: string,
	tag: string,
	pitch: string,
	points: { string },
	wildcard: boolean,
	rating: string?, -- "hell_yes" | "warm" | "pass" | "veto"
	comment: string?,
}

export type ParsedDeck = {
	taste_read: string?,
	cards: { { title: string, tag: string, pitch: string, points: { string }, wildcard: boolean } },
}

local RATING_LABELS: { [string]: string } = {
	hell_yes = "HELL YES (Lock In / Anchor)",
	warm = "WARM (Good Direction / Explore More)",
	pass = "PASS (Drop / Not This One)",
	veto = "HARD VETO (Ban This Direction Permanently)",
}

local function trim(s: string): string
	return (string.match(s, "^%s*(.-)%s*$") or "")
end

local SCHEMA_INSTRUCTIONS = [[
Respond with ONLY a single JSON object (no markdown commentary outside the JSON block) matching this exact schema:
```json
{
  "taste_read": "1-2 sharp sentences summarizing the aesthetic/design preferences you are locking onto and what you are actively avoiding.",
  "cards": [
    {
      "title": "Short punchy idea name (3-6 words)",
      "tag": "1-2 word lens (e.g. Core Loop, Visual, UX, Architecture, Wildcard)",
      "pitch": "Concrete 2-3 sentence pitch explaining what this idea actually is and why it feels distinctive. Be specific, never generic.",
      "points": [
        "Concrete detail, mechanism, or signature touch",
        "Key tradeoff, tension, or design implication"
      ],
      "wildcard": false
    }
  ]
}
```
Rules:
- Every card must be genuinely distinct—no filler or slight rewordings of the same idea.
- Keep `points` to 2 or 3 crisp bullets, each under 110 characters.
- Set `"wildcard": true` on at most 1 deliberate curveball card that tests an unexpected boundary.
]]

function M.round_one_prompt(topic: string, deck_size: number, use_cwd: boolean, cwd: string?): string
	local context_note = ""
	if use_cwd and cwd and cwd ~= "" then
		context_note = string.format(
			"The user is working in `%s`. You may glance at key project files if helpful, or keep ideas grounded in this workspace when relevant.\n\n",
			cwd
		)
	else
		context_note = "Do not run tools or inspect files unless strictly necessary; focus purely on fast, imaginative ideation.\n\n"
	end

	return table.concat({
		"We are playing Spark, a fast 4-way bipolar idea-refinement game.",
		"The user will swipe each card you deal as one of:",
		"- HELL YES (Lock In — canonical keeper to anchor around)",
		"- WARM (Good direction — explore variations of this)",
		"- PASS (Drop — skip without banning the whole category)",
		"- HARD VETO (Never suggest anything in this vein again)",
		"They may also attach sharp comments to any card.",
		"",
		"BRAINSTORMING BRIEF:",
		topic,
		"",
		context_note .. string.format("Deal Round 1 with exactly %d distinct, high-craft idea cards.", deck_size),
		"Span meaningfully different directions in Round 1 (clean/focused, bold/opinionated, structural/mechanic, tactile/craft, plus 1 wildcard) so the user's first swipes give you maximum preference signal.",
		"",
		SCHEMA_INSTRUCTIONS,
	}, "\n")
end

local function format_card_line(c: Card): string
	local line = string.format('- [%s] "%s": %s', c.tag, c.title, c.pitch)
	if c.comment and trim(c.comment) ~= "" then
		line ..= "\n  USER COMMENT: " .. trim(c.comment)
	end
	return line
end

function M.next_round_prompt(
	round_num: number,
	deck_size: number,
	round_cards: { Card },
	all_keepers: { Card },
	all_vetos: { Card },
	steering_note: string?
): string
	local lines: { string } = {
		string.format("Here are the user's Round %d swipes and comments:", round_num - 1),
		"",
	}

	local order = { "hell_yes", "warm", "pass", "veto" }
	for _, rating in order do
		local bucket: { Card } = {}
		for _, c in round_cards do
			if c.rating == rating then
				table.insert(bucket, c)
			end
		end
		if #bucket > 0 then
			table.insert(lines, "### " .. (RATING_LABELS[rating] or rating))
			for _, c in bucket do
				table.insert(lines, format_card_line(c))
			end
			table.insert(lines, "")
		end
	end

	if #all_keepers > 0 then
		table.insert(lines, "### CUMULATIVE LOCKED-IN KEEPERS (ANCHOR AROUND THESE)")
		for _, c in all_keepers do
			local note = if c.comment and trim(c.comment) ~= "" then (" — note: " .. trim(c.comment)) else ""
			table.insert(lines, string.format('- "%s" (%s)%s', c.title, c.tag, note))
		end
		table.insert(lines, "")
	end

	if #all_vetos > 0 then
		table.insert(lines, "### CUMULATIVE HARD VETOS (STRICTLY FORBIDDEN DIRECTIONS)")
		for _, c in all_vetos do
			local note = if c.comment and trim(c.comment) ~= "" then (" — why: " .. trim(c.comment)) else ""
			table.insert(lines, string.format('- "%s"%s', c.title, note))
		end
		table.insert(lines, "")
	end

	if steering_note and trim(steering_note) ~= "" then
		table.insert(lines, "### USER STEERING NOTE FOR THIS ROUND")
		table.insert(lines, trim(steering_note))
		table.insert(lines, "")
	end

	table.insert(
		lines,
		string.format(
			"Now deal Round %d with exactly %d sharper, more refined cards that converge on the user's taste.",
			round_num,
			deck_size
		)
	)
	table.insert(
		lines,
		"Build on HELL YES keepers, mutate and sharpen WARM ideas according to any user comments, never repeat HARD VETO tropes, and include at most 1 bold wildcard that still respects all vetos."
	)
	table.insert(lines, "")
	table.insert(lines, SCHEMA_INSTRUCTIONS)

	return table.concat(lines, "\n")
end

function M.synthesis_prompt(topic: string, all_cards: { Card }, taste_read: string?): string
	local lines: { string } = {
		"The user wants a crisp, actionable final Design Brief synthesizing everything from our Spark session.",
		"",
		"ORIGINAL BRIEF:",
		topic,
		"",
	}
	if taste_read and trim(taste_read) ~= "" then
		table.insert(lines, "LATEST TASTE READ:")
		table.insert(lines, taste_read)
		table.insert(lines, "")
	end

	local order = { "hell_yes", "warm", "veto" }
	for _, rating in order do
		local bucket: { Card } = {}
		for _, c in all_cards do
			if c.rating == rating then
				table.insert(bucket, c)
			end
		end
		if #bucket > 0 then
			table.insert(lines, "### " .. (RATING_LABELS[rating] or rating))
			for _, c in bucket do
				table.insert(lines, format_card_line(c))
			end
			table.insert(lines, "")
		end
	end

	table.insert(lines, "Write a clean, well-structured Markdown design brief (NOT JSON) containing:")
	table.insert(lines, "1. **North Star & Taste Profile** — the core direction and aesthetic/product identity")
	table.insert(lines, "2. **Locked-In Pillars** — synthesizing the HELL YES ideas and user comments into a cohesive whole")
	table.insert(lines, "3. **Promising Extensions** — how the best WARM ideas fit in")
	table.insert(lines, "4. **Explicit Non-Goals (Guardrails)** — derived from the HARD VETOS")
	table.insert(lines, "5. **Concrete Next Steps** — 3–5 immediate actions to execute on this design")
	return table.concat(lines, "\n")
end

local function normalize_deck(decoded: any): ParsedDeck?
	if type(decoded) ~= "table" or type(decoded.cards) ~= "table" then
		return nil
	end
	local cards = {}
	for _, item in decoded.cards do
		if type(item) == "table" and type(item.title) == "string" and trim(item.title) ~= "" then
			local pts: { string } = {}
			if type(item.points) == "table" then
				for _, pt in item.points do
					if type(pt) == "string" and trim(pt) ~= "" then
						table.insert(pts, trim(pt))
					end
				end
			end
			table.insert(cards, {
				title = trim(item.title),
				tag = if type(item.tag) == "string" and trim(item.tag) ~= "" then trim(item.tag) else "Idea",
				pitch = if type(item.pitch) == "string" then trim(item.pitch) else "",
				points = pts,
				wildcard = item.wildcard == true,
			})
		end
	end
	if #cards == 0 then
		return nil
	end
	local taste = if type(decoded.taste_read) == "string" and trim(decoded.taste_read) ~= ""
		then trim(decoded.taste_read)
		else nil
	return {
		taste_read = taste,
		cards = cards,
	}
end

local function try_decode_deck(candidate: string): ParsedDeck?
	local ok, decoded = pcall(tern.json.decode, candidate)
	if not ok then
		return nil
	end
	return normalize_deck(decoded)
end

-- Find all top-level balanced {...} spans in text, respecting JSON string escaping.
local function find_json_objects(text: string): { string }
	local out: { string } = {}
	local n = #text
	local depth = 0
	local start_idx = 0
	local in_str = false
	local esc = false
	for i = 1, n do
		local b = string.byte(text, i)
		if in_str then
			if esc then
				esc = false
			elseif b == 92 then -- '\'
				esc = true
			elseif b == 34 then -- '"'
				in_str = false
			end
		else
			if b == 34 then
				in_str = true
			elseif b == 123 then -- '{'
				if depth == 0 then
					start_idx = i
				end
				depth += 1
			elseif b == 125 then -- '}'
				if depth > 0 then
					depth -= 1
					if depth == 0 and start_idx > 0 then
						table.insert(out, string.sub(text, start_idx, i))
						start_idx = 0
					end
				end
			end
		end
	end
	return out
end

function M.extract_deck(raw_text: string): (ParsedDeck?, string?)
	local cleaned = trim(raw_text)
	if cleaned == "" then
		return nil, "Agent returned an empty response."
	end

	-- 1. Direct JSON
	local direct = try_decode_deck(cleaned)
	if direct then
		return direct, nil
	end

	-- 2. Fenced code blocks (try from last to first)
	local fenced: { string } = {}
	for block in string.gmatch(cleaned, "```[%w%-]*%s*\n(.-)```") do
		table.insert(fenced, trim(block))
	end
	for i = #fenced, 1, -1 do
		local parsed = try_decode_deck(fenced[i])
		if parsed then
			return parsed, nil
		end
	end

	-- 3. Balanced JSON objects (try from last to first)
	local objs = find_json_objects(cleaned)
	for i = #objs, 1, -1 do
		local parsed = try_decode_deck(objs[i])
		if parsed then
			return parsed, nil
		end
	end

	return nil, "Could not parse a valid card deck JSON from the agent's reply."
end

function M.export_keepers_markdown(topic: string, all_cards: { Card }, taste_read: string?): string
	local lines: { string } = {
		"# Spark Session — " .. topic,
		"",
	}
	if taste_read and trim(taste_read) ~= "" then
		table.insert(lines, "> **Taste Read:** " .. taste_read)
		table.insert(lines, "")
	end

	local sections = {
		{ rating = "hell_yes", heading = "## ★ Hell Yes (Locked In)" },
		{ rating = "warm", heading = "## ♥ Warm (Good Directions)" },
		{ rating = "veto", heading = "## ✕ Hard Vetos (Avoid)" },
	}
	for _, sec in sections do
		local bucket: { Card } = {}
		for _, c in all_cards do
			if c.rating == sec.rating then
				table.insert(bucket, c)
			end
		end
		if #bucket > 0 then
			table.insert(lines, sec.heading)
			table.insert(lines, "")
			for _, c in bucket do
				table.insert(lines, string.format("- **%s** _(%s · R%d)_ — %s", c.title, c.tag, c.round, c.pitch))
				if c.comment and trim(c.comment) ~= "" then
					table.insert(lines, "  - Note: " .. trim(c.comment))
				end
			end
			table.insert(lines, "")
		end
	end
	return table.concat(lines, "\n")
end

return M
