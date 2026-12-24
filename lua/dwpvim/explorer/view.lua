-- The window of the explorer: one scratch buffer in the left dock, drawn
-- from the rows of the tree. It owns no facts: the tree decides what is
-- listed, and a provider decides the mark of a row.

local layout = require("dwpvim.layout")
local scratch = require("dwpvim.scratch")

local view = {}

--- The rows on screen, by line.
view.rows = {}

--- The buffer, once it exists.
view.buf = nil

-- The line where this module left the cursor, and the moves of the user since
-- the start: a cursor on another line was moved by the user.
local placed, moves = nil, 0

--- The window that shows the explorer, in whatever tab page, or nil.
function view.window()
	if view.buf and vim.api.nvim_buf_is_valid(view.buf) then
		return vim.fn.win_findbuf(view.buf)[1]
	end
end

--- Create the buffer; keymap(buf) adds its keys once.
function view.buffer(keymap)
	if view.buf and vim.api.nvim_buf_is_valid(view.buf) then
		return view.buf
	end
	view.buf = scratch.new({ surface = "explorer", filetype = "dwpvim-explorer", keep = true })
	keymap(view.buf)
	return view.buf
end

--- Open the dock with the buffer in it. The focus stays where it is.
function view.open(width)
	return layout.open_dock(view.buf, width, "ExplorerCursorLine")
end

--- Close the window; the buffer stays for the next opening.
function view.close()
	vim.api.nvim_win_close(view.window(), true)
end

-- One row as text and the groups of its parts: { group, start, end } in bytes.
local function draw(row, cells, mark, cut)
	if row.root then
		local text = scratch.fit(vim.fn.strtrans(vim.fn.fnamemodify(row.path, ":~")), cells, true)
		return text, { { "ExplorerRoot", 0, #text } }
	end
	local indent = ("  "):rep(row.depth)
	local fold = row.folder and (row.expanded and "-" or "+") or " "
	local lead = indent .. fold
	local name = vim.fn.strtrans(row.name) .. (row.link and "@" or "")
	name = scratch.fit(name, cells - #lead - 2)
	local text = lead .. (mark and mark.text or " ") .. " " .. name
	local parts = {
		{ "ExplorerDim", 0, #lead },
		{ cut and "ExplorerDim" or row.folder and "ExplorerFolder" or "ExplorerFile", #lead + 2, #text },
	}
	if mark then
		parts[#parts + 1] = { mark.group, #lead, #lead + 1 }
	end
	return text, parts
end

--- Draw the rows. `mark_of(path, folder)` returns { text, group } or nil;
--- `cut` is the path waiting to be moved. The cursor stays on its row.
function view.render(rows, mark_of, cut)
	local win = view.window()
	if not win then
		return
	end
	local selected = view.selected()
	view.moves()
	local cells = vim.api.nvim_win_get_width(win)
	local lines, parts = {}, {}
	for i, row in ipairs(rows) do
		lines[i], parts[i] = draw(row, cells, not row.root and mark_of(row.path, row.folder) or nil, cut == row.path)
	end
	view.rows = rows
	local top = vim.api.nvim_win_call(win, vim.fn.winsaveview)
	scratch.write(view.buf, lines, parts)
	vim.api.nvim_win_call(win, function()
		vim.fn.winrestview({ topline = top.topline, lnum = math.min(top.lnum, #lines), col = 0 })
	end)
	if selected then
		view.select(selected.path)
	end
	placed = vim.api.nvim_win_get_cursor(win)[1]
end

--- How many times the user was seen to move the cursor of the explorer. What
--- ends later compares it, and leaves the cursor of a user who moved on.
---@return integer
function view.moves()
	local win = view.window()
	local line = win and vim.api.nvim_win_get_cursor(win)[1]
	if line and line ~= placed then
		placed, moves = line, moves + 1
	end
	return moves
end

--- Count a move that a key of the user made through select().
function view.moved()
	moves = view.moves() + 1
end

--- The row under the cursor of the explorer, or nil.
function view.selected()
	local win = view.window()
	return win and view.rows[vim.api.nvim_win_get_cursor(win)[1]] or nil
end

--- Put the cursor of the explorer on a path. Returns whether it is a row.
function view.select(path)
	local win = view.window()
	for i, row in ipairs(win and view.rows or {}) do
		if row.path == path then
			if vim.api.nvim_win_get_cursor(win)[1] ~= i then
				vim.api.nvim_win_set_cursor(win, { i, 0 })
			end
			placed = i
			return true
		end
	end
	return false
end

return view
