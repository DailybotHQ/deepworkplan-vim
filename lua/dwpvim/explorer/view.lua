-- The window of the explorer: one scratch buffer in the left dock, drawn
-- from the rows of the tree. It owns no facts: the tree decides what is
-- listed, and a provider decides the mark of a row.

local layout = require("dwpvim.layout")

local view = {}

local NAME = "dwpvim://explorer"
local namespace = vim.api.nvim_create_namespace("dwpvim_explorer")

--- The rows on screen, by line.
view.rows = {}

--- The buffer, once it exists.
view.buf = nil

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
	local buf = vim.api.nvim_create_buf(false, true)
	vim.api.nvim_buf_set_name(buf, NAME)
	vim.api.nvim_set_option_value("modifiable", false, { buf = buf })
	vim.bo[buf].bufhidden = "hide"
	vim.bo[buf].filetype = "dwpvim-explorer"
	view.buf = buf
	keymap(buf)
	return buf
end

--- Open the dock with the buffer in it. The focus stays where it is.
function view.open(width)
	local win = vim.api.nvim_open_win(view.buf, false, { split = "left", win = -1, width = width })
	layout.mark_dock(win)
	local settings = {
		number = false, relativenumber = false, signcolumn = "no", foldcolumn = "0", wrap = false, list = false,
		spell = false, fillchars = "eob: ", cursorline = true, winfixwidth = true, winfixbuf = true, colorcolumn = "",
		winhighlight = "CursorLine:ExplorerCursorLine",
	}
	for name, value in pairs(settings) do
		vim.api.nvim_set_option_value(name, value, { win = win, scope = "local" })
	end
	vim.api.nvim_win_set_width(win, width)
	return win
end

--- Close the window; the buffer stays for the next opening.
function view.close()
	vim.api.nvim_win_close(view.window(), true)
end

-- Shorten a text to a number of cells: at its end, or at its start for a
-- path, with a ~ where something is missing.
local function fit(text, cells, keep_end)
	if vim.fn.strdisplaywidth(text) <= cells then
		return text
	end
	local count = vim.fn.strchars(text)
	while count > 0 do
		count = count - 1
		local part = keep_end and vim.fn.strcharpart(text, vim.fn.strchars(text) - count) or vim.fn.strcharpart(text, 0, count)
		if vim.fn.strdisplaywidth(part) < cells then
			return keep_end and ("~" .. part) or (part .. "~")
		end
	end
	return ""
end

-- One row as text and the groups of its parts: { group, start, end } in bytes.
local function draw(row, cells, mark, cut)
	if row.root then
		local text = fit(vim.fn.strtrans(vim.fn.fnamemodify(row.path, ":~")), cells, true)
		return text, { { "ExplorerRoot", 0, #text } }
	end
	local indent = ("  "):rep(row.depth)
	local fold = row.folder and (row.expanded and "-" or "+") or " "
	local lead = indent .. fold
	local name = vim.fn.strtrans(row.name) .. (row.link and "@" or "")
	name = fit(name, cells - #lead - 2)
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
	local cells = vim.api.nvim_win_get_width(win)
	local lines, parts = {}, {}
	for i, row in ipairs(rows) do
		lines[i], parts[i] = draw(row, cells, not row.root and mark_of(row.path, row.folder) or nil, cut == row.path)
	end
	view.rows = rows
	local top = vim.api.nvim_win_call(win, vim.fn.winsaveview)
	vim.bo[view.buf].modifiable = true
	vim.api.nvim_buf_set_lines(view.buf, 0, -1, false, lines)
	vim.bo[view.buf].modifiable = false
	vim.api.nvim_buf_clear_namespace(view.buf, namespace, 0, -1)
	for i, spans in ipairs(parts) do
		for _, span in ipairs(spans) do
			vim.api.nvim_buf_set_extmark(view.buf, namespace, i - 1, span[2], {
				end_col = span[3],
				hl_group = span[1],
			})
		end
	end
	vim.api.nvim_win_call(win, function()
		vim.fn.winrestview({ topline = top.topline, lnum = math.min(top.lnum, #lines), col = 0 })
	end)
	if selected then
		view.select(selected.path)
	end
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
			return true
		end
	end
	return false
end

return view
