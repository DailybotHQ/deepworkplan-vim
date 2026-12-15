-- One floating window for text that is read and closed: the help of a
-- surface, the blame of a line, a report. `q` and `Esc` close it, and so
-- does leaving it.

local float = {}

--- Show lines in a float and focus it. `opts` holds title, name (the surface,
--- for the buffer name), relative ("editor" by default, or "cursor"), and
--- filetype. Returns the window and the buffer.
---@param lines string[]
---@param opts? table
---@return integer, integer
function float.open(lines, opts)
	local given = opts or {}
	local buf = vim.api.nvim_create_buf(false, true)
	vim.api.nvim_buf_set_lines(buf, 0, 1, false, lines)
	local settings = { modifiable = false, bufhidden = "wipe", filetype = given.filetype or "dwpvim" }
	for name, value in pairs(settings) do
		vim.bo[buf][name] = value
	end
	if given.name then
		pcall(vim.api.nvim_buf_set_name, buf, "dwpvim://" .. given.name)
	end

	local width = vim.fn.strdisplaywidth(given.title or "") + 2
	for _, line in ipairs(lines) do
		width = math.max(width, vim.fn.strdisplaywidth(line))
	end
	width = math.max(1, math.min(width, vim.o.columns - 4))
	local height = math.max(1, math.min(#lines, vim.o.lines - 6))
	local at_cursor = given.relative == "cursor"
	local win = vim.api.nvim_open_win(buf, true, {
		relative = at_cursor and "cursor" or "editor",
		row = at_cursor and 1 or math.floor((vim.o.lines - height) / 2) - 1,
		col = at_cursor and 0 or math.floor((vim.o.columns - width) / 2),
		width = width, height = height,
		border = "single", style = "minimal",
		title = given.title and (" " .. given.title .. " ") or nil,
	})

	local function leave()
		return pcall(vim.api.nvim_win_close, win, true)
	end
	for _, key in ipairs({ "q", "<Esc>" }) do
		vim.keymap.set("n", key, leave, { buffer = buf, nowait = true, desc = "Close this window" })
	end
	vim.api.nvim_create_autocmd("WinLeave", { buffer = buf, once = true, callback = vim.schedule_wrap(leave) })
	return win, buf
end

return float
