-- Agent discovery for ACP-capable binaries and Tern's custom agent settings.

local M = {}

export type AgentPreset = {
	id: string,
	name: string,
	command: string,
	args: { string },
	env: { [string]: string }?,
	source: string,
	detail: string,
}

local function trim(s: string): string
	return (string.match(s, "^%s*(.-)%s*$") or "")
end

local function split_path(path_str: string): { string }
	local out = {}
	for entry in string.gmatch(path_str, "[^:]+") do
		if entry ~= "" then
			table.insert(out, entry)
		end
	end
	return out
end

local function extra_bin_dirs(): { string }
	local home = tern.getenv("HOME") or ""
	local user = tern.getenv("USER") or ""
	local dirs = {}
	if home ~= "" then
		table.insert(dirs, home .. "/.local/bin")
		table.insert(dirs, home .. "/.local/share/mise/shims")
		table.insert(dirs, home .. "/.nix-profile/bin")
		table.insert(dirs, home .. "/.cargo/bin")
	end
	if user ~= "" then
		table.insert(dirs, "/etc/profiles/per-user/" .. user .. "/bin")
	end
	table.insert(dirs, "/run/current-system/sw/bin")
	table.insert(dirs, "/usr/local/bin")
	table.insert(dirs, "/usr/bin")
	return dirs
end

function M.augmented_path(): string
	local current = tern.getenv("PATH") or ""
	local seen: { [string]: boolean } = {}
	local parts: { string } = {}
	for _, dir in split_path(current) do
		if not seen[dir] then
			seen[dir] = true
			table.insert(parts, dir)
		end
	end
	for _, dir in extra_bin_dirs() do
		if not seen[dir] and tern.fs.exists(dir) then
			seen[dir] = true
			table.insert(parts, dir)
		end
	end
	return table.concat(parts, ":")
end

function M.resolve_binary(name: string): string?
	if string.find(name, "/", 1, true) then
		if tern.fs.exists(name) then
			return name
		end
		return nil
	end
	for _, dir in split_path(M.augmented_path()) do
		local full = dir .. "/" .. name
		if tern.fs.exists(full) then
			return full
		end
	end
	return nil
end

local function format_cmd(command: string, args: { string }): string
	local parts = { command }
	for _, arg in args do
		table.insert(parts, arg)
	end
	return table.concat(parts, " ")
end

local function tern_config_dir(): string
	local env_dir = tern.getenv("TERN_CONFIG_DIR")
	if env_dir and env_dir ~= "" then
		return env_dir
	end
	local xdg = tern.getenv("XDG_CONFIG_HOME")
	if xdg and xdg ~= "" then
		return xdg .. "/tern"
	end
	local home = tern.getenv("HOME") or ""
	return home .. "/.config/tern"
end

function M.discover(): { AgentPreset }
	local presets: { AgentPreset } = {}
	local seen_cmd: { [string]: boolean } = {}
	local seen_bin: { [string]: boolean } = {}

	local function add(preset: AgentPreset, skip_if_bin_seen: boolean)
		local key = format_cmd(preset.command, preset.args)
		if seen_cmd[key] then
			return
		end
		if skip_if_bin_seen and seen_bin[preset.command] then
			return
		end
		seen_cmd[key] = true
		seen_bin[preset.command] = true
		table.insert(presets, preset)
	end

	-- 1. User's custom ACP agents configured in Tern settings.json
	local settings_path = tern_config_dir() .. "/settings.json"
	if tern.fs.exists(settings_path) then
		local ok_read, raw = pcall(tern.fs.read, settings_path, 262144)
		if ok_read and type(raw) == "string" then
			local ok_json, cfg = pcall(tern.json.decode, raw)
			if ok_json and type(cfg) == "table" and type(cfg.agents) == "table" and type(cfg.agents.custom) == "table" then
				for i, entry in cfg.agents.custom do
					if type(entry) == "table" and type(entry.command) == "string" and entry.command ~= "" then
						local args: { string } = {}
						if type(entry.args) == "table" then
							for _, a in entry.args do
								if type(a) == "string" then
									table.insert(args, a)
								end
							end
						end
						local env_map: { [string]: string }? = nil
						if type(entry.env) == "table" then
							env_map = {}
							for k, v in entry.env do
								if type(k) == "string" and type(v) == "string" then
									(env_map :: { [string]: string })[k] = v
								end
							end
						end
						add({
							id = tostring(entry.id or ("custom-" .. i)),
							name = tostring(entry.name or entry.id or entry.command),
							command = entry.command,
							args = args,
							env = env_map,
							source = "Tern settings",
							detail = format_cmd(entry.command, args),
						}, false)
					end
				end
			end
		end
	end

	-- 2. Well-known installed ACP binaries
	local builtins = {
		{ id = "omp", name = "OMP", command = "omp", args = { "acp", "--yolo" } },
		{ id = "agy", name = "Antigravity", command = "agy", args = { "acp" } },
		{ id = "codex-acp", name = "Codex", command = "codex-acp", args = {} },
		{ id = "opencode", name = "OpenCode", command = "opencode", args = { "acp" } },
		{ id = "claude-agent-acp", name = "Claude Code", command = "claude-agent-acp", args = {} },
		{ id = "vibe-acp", name = "Mistral Vibe", command = "vibe-acp", args = {} },
	}
	for _, b in builtins do
		if M.resolve_binary(b.command) ~= nil then
			add({
				id = b.id,
				name = b.name,
				command = b.command,
				args = b.args,
				env = nil,
				source = "Detected",
				detail = format_cmd(b.command, b.args),
			}, true)
		end
	end

	return presets
end

-- Simple shell-style tokenizer supporting single and double quotes.
function M.parse_command(raw: string): { string }
	local s = trim(raw)
	local tokens: { string } = {}
	local buf = ""
	local in_token = false
	local quote: string? = nil
	local i = 1
	local n = #s
	while i <= n do
		local ch = string.sub(s, i, i)
		if quote ~= nil then
			if ch == "\\" and quote == '"' and i < n then
				i += 1
				buf ..= string.sub(s, i, i)
			elseif ch == quote then
				quote = nil
			else
				buf ..= ch
			end
		else
			if ch == "'" or ch == '"' then
				quote = ch
				in_token = true
			elseif ch == "\\" and i < n then
				i += 1
				buf ..= string.sub(s, i, i)
				in_token = true
			elseif string.match(ch, "%s") then
				if in_token then
					table.insert(tokens, buf)
					buf = ""
					in_token = false
				end
			else
				buf ..= ch
				in_token = true
			end
		end
		i += 1
	end
	if in_token then
		table.insert(tokens, buf)
	end
	return tokens
end

function M.build_argv(preset: AgentPreset?, custom_cmd: string): ({ string }, { [string]: string })
	local argv: { string } = {}
	local env: { [string]: string } = {
		PATH = M.augmented_path(),
	}
	if preset ~= nil then
		local bin = M.resolve_binary(preset.command) or preset.command
		table.insert(argv, bin)
		for _, a in preset.args do
			table.insert(argv, a)
		end
		if preset.env then
			for k, v in preset.env do
				env[k] = v
			end
		end
	else
		local parsed = M.parse_command(custom_cmd)
		if #parsed > 0 then
			parsed[1] = M.resolve_binary(parsed[1]) or parsed[1]
		end
		argv = parsed
	end
	return argv, env
end

return M
