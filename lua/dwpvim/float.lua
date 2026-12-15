-- One floating window for text that is read and closed: the help of a
-- surface, the blame of a line, a report. `q` and `Esc` close it, and so
-- does leaving it.

local scratch = require("dwpvim.scratch")

local float = {}

--- The window options of a framed float in the middle of the editor, cut to
--- what fits.
---@param width integer
---@param height integer
---@param title? string
---@return table
function float.centered(width, height, title)
	local columns, lines = vim.o.columns, vim.o.lines
	local w, h = math.max(1, math.min(width, columns - 4)), math.max(1, math.min(height, lines - 6))
	return {
		relative = "editor", border = "single", style = "minimal", width = w, height = h,
		row = math.max(0, math.floor((lines - h) / 2) - 1), col = math.floor((columns - w) / 2),
		title = title and (" " .. title .. " ") or nil,
	}
end

--- Show lines in a float and focus it. `opts` holds title, name (the surface,
--- for the buffer name), relative ("editor" by default, or "cursor"), and
--- filetype. Returns the window and the buffer.
---@param lines string[]
---@param opts? table
---@return integer, integer
function float.open(lines, opts)
	local given = opts or {}
	local buf = scratch.new({ surface = given.name, filetype = given.filetype or "dwpvim" })
	scratch.write(buf, lines)

	local width = vim.fn.strdisplaywidth(given.title or "") + 2
	for _, line in ipairs(lines) do
		width = math.max(width, vim.fn.strdisplaywidth(line))
	end
	local box = float.centered(width, #lines, given.title)
	if given.relative == "cursor" then
		box.relative, box.row, box.col = "cursor", 1, 0
	end
	local win = vim.api.nvim_open_win(buf, true, box)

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
