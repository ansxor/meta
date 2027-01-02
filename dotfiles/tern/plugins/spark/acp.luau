-- Minimal, resilient Agent Client Protocol (ACP) JSON-RPC 2.0 client over stdio.

local M = {}

export type PermissionOption = {
	optionId: string,
	name: string,
	kind: string,
}

export type PermissionRequest = {
	rpcId: any,
	title: string,
	detail: string,
	options: { PermissionOption },
}

export type ModelOption = {
	id: string,
	name: string,
}

export type Callbacks = {
	on_ready: (session_id: string, agent_name: string?) -> (),
	on_chunk: (kind: string, text: string) -> (),
	on_tool: (id: string, title: string?, status: string?) -> (),
	on_permission: (req: PermissionRequest) -> (),
	on_prompt_done: (stop_reason: string?, full_text: string) -> (),
	on_error: (message: string) -> (),
	on_exit: (status: number, stderr_tail: string) -> (),
}

export type Client = {
	child: Child?,
	alive: boolean,
	ready: boolean,
	session_id: string?,
	agent_name: string?,
	prompted: boolean,
	models: { ModelOption },
	model_config_id: string?,
	model: string?,
	default_model: string?,
	next_id: number,
	pending: { [string]: (err: any, result: any) -> () },
	buffer_text: string,
	stderr_lines: { string },
	cb: Callbacks,
	prompt: (self: Client, text: string) -> (),
	use_model: (self: Client, model: string?, done: () -> ()) -> (),
	cancel: (self: Client) -> (),
	respond_permission: (self: Client, rpc_id: any, option_id: string?) -> (),
	close: (self: Client) -> (),
}

local function send_raw(self: Client, payload: { [string]: any }): boolean
	if not self.alive or not self.child then
		return false
	end
	local ok_enc, encoded = pcall(tern.json.encode, payload)
	if not ok_enc then
		self.cb.on_error("ACP encode error: " .. tostring(encoded))
		return false
	end
	local ok_wr, err_wr = pcall(function()
		(self.child :: Child):write(encoded .. "\n")
	end)
	if not ok_wr then
		self.cb.on_error("ACP write error: " .. tostring(err_wr))
		return false
	end
	return true
end

local function send_request(self: Client, method: string, params: { [string]: any }, handler: (err: any, result: any) -> ())
	self.next_id += 1
	local id = self.next_id
	self.pending[tostring(id)] = handler
	send_raw(self, {
		jsonrpc = "2.0",
		id = id,
		method = method,
		params = params,
	})
end

local function send_notification(self: Client, method: string, params: { [string]: any })
	send_raw(self, {
		jsonrpc = "2.0",
		method = method,
		params = params,
	})
end

local function send_response(self: Client, id: any, result: { [string]: any }?, err_obj: { [string]: any }?)
	local msg: { [string]: any } = {
		jsonrpc = "2.0",
		id = id,
	}
	if err_obj ~= nil then
		msg.error = err_obj
	else
		msg.result = result or {}
	end
	send_raw(self, msg)
end

local function extract_content_text(content: any): string
	if type(content) == "string" then
		return content
	end
	if type(content) ~= "table" then
		return ""
	end
	if type(content.text) == "string" then
		return content.text
	end
	if type(content.content) == "table" and type(content.content.text) == "string" then
		return content.content.text
	end
	return ""
end

local function handle_update(self: Client, params: any)
	if type(params) ~= "table" then
		return
	end
	local upd = params.update
	if type(upd) ~= "table" then
		return
	end
	local kind = tostring(upd.sessionUpdate or upd.type or "")
	if kind == "agent_message_chunk" then
		local txt = extract_content_text(upd.content)
		if txt ~= "" then
			self.buffer_text ..= txt
			self.cb.on_chunk("message", txt)
		end
	elseif kind == "agent_thought_chunk" then
		local txt = extract_content_text(upd.content)
		if txt ~= "" then
			self.cb.on_chunk("thought", txt)
		end
	elseif kind == "tool_call" or kind == "tool_call_update" then
		self.cb.on_tool(tostring(upd.toolCallId), upd.title, upd.status)
	end
end

local function handle_server_request(self: Client, msg: any)
	local method = tostring(msg.method or "")
	local id = msg.id
	local params = if type(msg.params) == "table" then msg.params else {}

	if method == "session/request_permission" then
		local tool_call = if type(params.toolCall) == "table" then params.toolCall else {}
		local title = tostring(tool_call.title or tool_call.kind or "Agent requests permission")
		local detail = ""
		if type(tool_call.rawInput) == "table" then
			local ok_s, s = pcall(tern.json.encode, tool_call.rawInput)
			if ok_s then
				detail = string.sub(s, 1, 240)
			end
		elseif type(tool_call.rawInput) == "string" then
			detail = string.sub(tool_call.rawInput, 1, 240)
		end

		local opts: { PermissionOption } = {}
		if type(params.options) == "table" then
			for _, o in params.options do
				if type(o) == "table" and o.optionId ~= nil then
					table.insert(opts, {
						optionId = tostring(o.optionId),
						name = tostring(o.name or o.kind or o.optionId),
						kind = tostring(o.kind or ""),
					})
				end
			end
		end

		self.cb.on_permission({
			rpcId = id,
			title = title,
			detail = detail,
			options = opts,
		})
	else
		-- Cleanly decline unsupported client-side filesystem/terminal RPCs so the agent never hangs.
		send_response(self, id, nil, {
			code = -32601,
			message = "Method not supported by Spark Deck client: " .. method,
		})
	end
end

local function handle_line(self: Client, line: string)
	local trimmed = string.match(line, "^%s*(.-)%s*$") or ""
	if trimmed == "" or string.sub(trimmed, 1, 1) ~= "{" then
		return
	end
	local ok, msg = pcall(tern.json.decode, trimmed)
	if not ok or type(msg) ~= "table" then
		return
	end

	-- Response to one of our requests
	if msg.id ~= nil and msg.method == nil then
		local key = tostring(msg.id)
		local handler = self.pending[key]
		if handler then
			self.pending[key] = nil
			handler(msg.error, msg.result)
		end
		return
	end

	-- Server-initiated request (expects a response)
	if msg.id ~= nil and msg.method ~= nil then
		handle_server_request(self, msg)
		return
	end

	-- Notification
	if msg.method == "session/update" then
		handle_update(self, msg.params)
	end
end

local function format_rpc_error(err: any): string
	if type(err) == "table" then
		local msg = tostring(err.message or "Unknown ACP error")
		if err.code ~= nil then
			return string.format("[%s] %s", tostring(err.code), msg)
		end
		return msg
	end
	return tostring(err)
end

-- ACP select options are either flat or nested one level in named groups.
local function collect_models(options: { any }, out: { ModelOption }): { ModelOption }
	for _, o in options do
		if type(o.options) == "table" then
			collect_models(o.options, out)
		else
			table.insert(out, { id = o.value, name = o.name })
		end
	end
	return out
end

local function read_models(self: Client, config_options: any)
	if type(config_options) ~= "table" then
		return
	end
	for _, option in config_options do
		if option.category == "model" and type(option.options) == "table" then
			self.model_config_id = option.id
			self.model = option.currentValue
			self.default_model = option.currentValue
			self.models = collect_models(option.options, {})
			return
		end
	end
end

function M.start(argv: { string }, opts: { cwd: string?, env: { [string]: string }? }, cb: Callbacks): (Client?, string?)
	if #argv == 0 then
		return nil, "No ACP agent command specified."
	end

	local self: Client = {
		child = nil,
		alive = true,
		ready = false,
		session_id = nil,
		agent_name = nil,
		prompted = false,
		models = {},
		model_config_id = nil,
		model = nil,
		default_model = nil,
		next_id = 0,
		pending = {},
		buffer_text = "",
		stderr_lines = {},
		cb = cb,
		prompt = function() end,
		use_model = function() end,
		cancel = function() end,
		respond_permission = function() end,
		close = function() end,
	}

	function self:prompt(text: string)
		if not self.alive or not self.ready or not self.session_id then
			self.cb.on_error("ACP session is not ready yet.")
			return
		end
		self.prompted = true
		self.buffer_text = ""
		send_request(self, "session/prompt", {
			sessionId = self.session_id,
			prompt = tern.json.array({
				{ type = "text", text = text },
			}),
		}, function(err, res)
			if not self.alive then
				return
			end
			if err ~= nil then
				self.cb.on_error("Prompt failed: " .. format_rpc_error(err))
				return
			end
			local stop_reason = if type(res) == "table" and res.stopReason ~= nil then tostring(res.stopReason) else nil
			self.cb.on_prompt_done(stop_reason, self.buffer_text)
		end)
	end

	function self:use_model(model: string?, done: () -> ())
		if model == self.model then
			done()
			return
		end
		if not self.model_config_id then
			self.cb.on_error("This agent does not offer a model choice over ACP.")
			return
		end
		send_request(self, "session/set_config_option", {
			sessionId = self.session_id,
			configId = self.model_config_id,
			value = model,
		}, function(err)
			if not self.alive then
				return
			end
			if err ~= nil then
				self.cb.on_error(string.format("Could not switch to %s: %s", tostring(model), format_rpc_error(err)))
				return
			end
			self.model = model
			done()
		end)
	end

	function self:cancel()
		if not self.alive or not self.session_id then
			return
		end
		send_notification(self, "session/cancel", {
			sessionId = self.session_id,
		})
	end

	function self:respond_permission(rpc_id: any, option_id: string?)
		if not self.alive then
			return
		end
		if option_id and option_id ~= "" then
			send_response(self, rpc_id, {
				outcome = {
					outcome = "selected",
					optionId = option_id,
				},
			}, nil)
		else
			send_response(self, rpc_id, {
				outcome = {
					outcome = "cancelled",
				},
			}, nil)
		end
	end

	function self:close()
		if not self.alive then
			return
		end
		self.alive = false
		self.ready = false
		self.pending = {}
		local child = self.child
		self.child = nil
		if child then
			pcall(function()
				child:close_stdin()
			end)
			pcall(function()
				child:kill("terminate")
			end)
		end
	end

	local ok_spawn, child_or_err = pcall(tern.process.spawn, argv, {
		cwd = opts.cwd,
		env = opts.env,
		split = "lines",
		stdout = function(line)
			if not self.alive then
				return
			end
			handle_line(self, line)
		end,
		stderr = function(line)
			if not self.alive then
				return
			end
			local clean = string.match(line, "^%s*(.-)%s*$") or ""
			if clean ~= "" then
				table.insert(self.stderr_lines, clean)
				if #self.stderr_lines > 20 then
					table.remove(self.stderr_lines, 1)
				end
			end
		end,
		exit = function(res)
			local was_alive = self.alive
			self.alive = false
			self.ready = false
			self.child = nil
			if was_alive then
				local tail = table.concat(self.stderr_lines, "\n")
				if tail == "" and res.stderr ~= "" then
					tail = res.stderr
				end
				self.cb.on_exit(res.status, tail)
			end
		end,
	})

	if not ok_spawn then
		self.alive = false
		return nil, "Failed to launch ACP agent: " .. tostring(child_or_err)
	end

	self.child = child_or_err :: Child

	-- Handshake: initialize -> session/new
	send_request(self, "initialize", {
		protocolVersion = 1,
		clientCapabilities = {},
		clientInfo = {
			name = "tern-spark",
			version = "0.1.0",
		},
	}, function(err, res)
		if not self.alive then
			return
		end
		if err ~= nil then
			self.cb.on_error("ACP initialize failed: " .. format_rpc_error(err))
			return
		end
		if type(res) == "table" and type(res.agentInfo) == "table" then
			local info = res.agentInfo
			self.agent_name = tostring(info.title or info.name or "")
			if self.agent_name == "" then
				self.agent_name = nil
			end
		end
		local session_cwd = opts.cwd or tern.getenv("HOME") or "/"
		send_request(self, "session/new", {
			cwd = session_cwd,
			mcpServers = tern.json.array({}),
		}, function(s_err, s_res)
			if not self.alive then
				return
			end
			if s_err ~= nil then
				self.cb.on_error("ACP session/new failed: " .. format_rpc_error(s_err))
				return
			end
			local sid = if type(s_res) == "table" then s_res.sessionId else nil
			if type(sid) ~= "string" or sid == "" then
				self.cb.on_error("ACP session/new returned no sessionId.")
				return
			end
			self.session_id = sid
			read_models(self, s_res.configOptions)
			self.ready = true
			self.cb.on_ready(sid, self.agent_name)
		end)
	end)

	return self, nil
end

return M
