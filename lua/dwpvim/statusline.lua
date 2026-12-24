-- The status line. A redraw only reads: the branch, the diagnostics and the
-- search count are facts that events and asynchronous callbacks put into the
-- state, never something a render asks for.
--
--   render(view)  pure: the text of the line for a table of facts
--   line()        what 'statusline' evaluates: the facts of the window drawn
--   set(facts)    how another module hands over a fact it owns, such as the
--                 branch from the git modules

local statusline = {}

--- The cached facts: `branch` (a string or nil), `search` ({ current, total }
--- or nil) and `diagnostics` (by buffer, { errors, warnings }).
statusline.state = { branch = nil, search = nil, diagnostics = {} }

local modes = {
	n = "NORMAL", v = "VISUAL", V = "V-LINE", ["\22"] = "V-BLOCK", s = "SELECT", S = "S-LINE", ["\19"] = "S-BLOCK",
	i = "INSERT", R = "REPLACE", c = "COMMAND", r = "PROMPT", ["!"] = "SHELL", t = "TERMINAL",
}

local function escape(text)
	return (vim.fn.strtrans(text):gsub("%%", "%%%%"))
end

--- The text of a status line. `view` holds active, mode, branch, path,
--- surface (one of our own windows: it has no position), modified, readonly, errors, warnings and search; what is missing is not
--- drawn. Line, column and position are items of Neovim.
---@param view table
---@return string
function statusline.render(view)
	local base = view.active and "%#StatusLine#" or "%#StatusLineNC#"
	local function paint(group, text)
		return view.active and ("%#" .. group .. "#" .. text .. base) or text
	end
	local left, right = {}, {}
	if view.active and view.mode then
		left[#left + 1] = view.mode
	end
	if view.branch then
		left[#left + 1] = paint("Directory", escape(view.branch))
	end
	local path = "%<" .. escape(view.path or "")
	if view.modified then
		path = path .. " +"
	end
	if view.readonly then
		path = path .. " -"
	end
	left[#left + 1] = path
	if (view.errors or 0) > 0 then
		right[#right + 1] = paint("ErrorMsg", "E" .. view.errors)
	end
	if (view.warnings or 0) > 0 then
		right[#right + 1] = paint("WarningMsg", "W" .. view.warnings)
	end
	if view.search then
		right[#right + 1] = ("%d/%d"):format(view.search[1], view.search[2])
	end
	if not view.surface then
		right[#right + 1] = "%l:%c"
		right[#right + 1] = "%P"
	end
	return base .. " " .. table.concat(left, "  ") .. " %=" .. " " .. table.concat(right, "  ") .. " "
end

-- The name a buffer goes by: a path relative to the working directory, the
-- surface of one of our scratch buffers, or the command of a terminal.
local function label(buf)
	local name = vim.api.nvim_buf_get_name(buf)
	if #name == 0 then
		return "[No Name]"
	end
	local surface = name:match("^dwpvim://(.+)$")
	if surface then
		return surface
	end
	if vim.bo[buf].buftype == "terminal" then
		return "terminal: " .. (name:match(":([^:]+)$") or name)
	end
	return vim.fn.fnamemodify(name, ":~:.")
end

--- What 'statusline' evaluates, once per window drawn.
function statusline.line()
	local win = vim.g.statusline_winid
	local buf, state = vim.api.nvim_win_get_buf(win), statusline.state
	local options = vim.bo[buf]
	local active = win == vim.api.nvim_get_current_win()
	local counts = state.diagnostics[buf] or {}
	local scratch = options.buftype ~= ""
	return statusline.render({
		active = active,
		mode = modes[vim.api.nvim_get_mode().mode:sub(1, 1)],
		branch = not scratch and state.branch or nil,
		path = label(buf),
		surface = vim.startswith(vim.api.nvim_buf_get_name(buf), "dwpvim://"),
		modified = options.modified and not scratch,
		readonly = options.readonly or (not options.modifiable and not scratch),
		errors = counts[1],
		warnings = counts[2],
		search = active and vim.v.hlsearch == 1 and state.search or nil,
	})
end

--- Merge facts into the state and redraw. `vim.NIL` clears a fact.
---@param facts table
function statusline.set(facts)
	for name, value in pairs(facts) do
		if value == vim.NIL then
			value = nil
		end
		statusline.state[name] = value
	end
	vim.cmd.redrawstatus({ bang = true })
end

local function count_diagnostics(buf)
	local counts = vim.diagnostic.count(buf)
	local severity = vim.diagnostic.severity
	statusline.state.diagnostics[buf] = { counts[severity.ERROR] or 0, counts[severity.WARN] or 0 }
end

-- The search count walks the buffer, so it is bounded and runs after the
-- cursor came to rest, once per burst of moves.
local timer = nil
local function count_matches()
	if vim.v.hlsearch == 0 or vim.fn.getreg("/") == "" then
		statusline.set({ search = vim.NIL })
		return
	end
	local ok, found = pcall(vim.fn.searchcount, { maxcount = 9999, timeout = 50 })
	local known = ok and found.total and found.total > 0 and found.incomplete == 0
	statusline.set({ search = known and { found.current, found.total } or vim.NIL })
end
local function count_later()
	if vim.v.hlsearch == 0 and not statusline.state.search then
		return
	end
	timer = timer or assert(vim.uv.new_timer())
	timer:start(60, 0, vim.schedule_wrap(count_matches))
end

local group = vim.api.nvim_create_augroup("dwpvim_statusline", { clear = true })
local function on(events, desc, run)
	vim.api.nvim_create_autocmd(events, { group = group, desc = desc, callback = run })
end
on("DiagnosticChanged", "Count the diagnostics for the status line", function(event)
	if vim.api.nvim_buf_is_valid(event.buf) then
		count_diagnostics(event.buf)
		vim.cmd.redrawstatus({ bang = true })
	end
end)
on("BufWipeout", "Forget the facts of a buffer", function(event)
	statusline.state.diagnostics[event.buf] = nil
end)
on({ "CursorMoved", "CmdlineLeave", "BufEnter" }, "Count the search matches for the status line", count_later)

return statusline
