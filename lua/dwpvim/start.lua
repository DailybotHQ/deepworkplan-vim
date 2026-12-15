-- The start page: what the edit window shows when Neovim opens with no file.
-- Text only: the name, the chords to begin with and the working directory.
-- It goes when a file opens, and typing in it starts an empty buffer.

local keys = require("dwpvim.keys")
local layout = require("dwpvim.layout")
local scratch = require("dwpvim.scratch")

local start = {}

-- The chords, in the order of a session; the words come from the mapping
-- table.
local CHORDS = {
	{ "<Space>ff", "SPC f f" }, { "<Space>fw", "SPC f w" }, { "<Space>fo", "SPC f o" }, { "<Space>e", "SPC e" },
	{ "<Space>gs", "SPC g s" }, { "<Space>gc", "SPC g c" }, { "<Space>tt", "SPC t t" }, { "<Space>hh", "SPC h h" },
}

-- The lines of the page and their groups, in the middle of a window.
local function page(width, height)
	local rows = { { { "StartName", "DeepWorkPlan Vim" } }, {} }
	for _, chord in ipairs(CHORDS) do
		for _, row in ipairs(keys.rows) do
			if row.keys == chord[1] then
				rows[#rows + 1] = { { "StartKey", chord[2] }, { "StartHint", "   " .. row.desc } }
			end
		end
	end
	rows[#rows + 1] = {}
	local folder = vim.fn.strtrans(vim.fn.fnamemodify(vim.fn.getcwd(), ":~"))
	rows[#rows + 1] = { { "StartDim", scratch.fit(folder, math.max(10, width - 4), true) } }

	local widest = 0
	for _, row in ipairs(rows) do
		local cells = 0
		for _, part in ipairs(row) do
			cells = cells + vim.fn.strdisplaywidth(part[2])
		end
		widest = math.max(widest, cells)
	end
	local margin = (" "):rep(math.max(1, math.floor((width - widest) / 2)))
	local lines, parts = {}, {}
	for i = 1, math.max(0, math.floor((height - #rows) / 2)) do
		lines[i], parts[i] = "", {}
	end
	for _, row in ipairs(rows) do
		local line, spans = #row > 0 and margin or "", {}
		for _, part in ipairs(row) do
			spans[#spans + 1] = { part[1], #line, #line + #part[2] }
			line = line .. part[2]
		end
		lines[#lines + 1], parts[#parts + 1] = line, spans
	end
	return lines, parts
end

-- Is there nothing in the buffer: no name, no text, nothing piped in?
local function untouched(buf)
	return vim.api.nvim_buf_get_name(buf) == ""
		and vim.bo[buf].buftype == ""
		and not vim.bo[buf].modified
		and vim.api.nvim_buf_line_count(buf) == 1
		and vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] == ""
end

--- Draw the page in the edit window, when that shows an empty buffer.
function start.open()
	local win = layout.edit_windows()[1]
	local before = win and vim.api.nvim_win_get_buf(win)
	if not before or not untouched(before) then
		return
	end
	local buf = scratch.new({ surface = "start", filetype = "dwpvim-start" })
	local function redraw()
		if vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == buf then
			scratch.write(buf, page(vim.api.nvim_win_get_width(win), vim.api.nvim_win_get_height(win)))
		end
	end
	vim.api.nvim_win_set_buf(win, buf)
	for name, value in pairs({ number = false, signcolumn = "no", list = false, fillchars = "eob: ", wrap = false }) do
		vim.api.nvim_set_option_value(name, value, { win = win, scope = "local" })
	end
	if #vim.fn.win_findbuf(before) == 0 then
		vim.api.nvim_buf_delete(before, {})
	end
	for _, key in ipairs({ "i", "a", "o" }) do
		vim.keymap.set("n", key, function()
			vim.cmd("enew | startinsert")
		end, { buffer = buf, nowait = true, desc = "Type in an empty buffer" })
	end
	local function follow()
		if vim.fn.bufexists(buf) == 0 then
			return true -- and this listener goes too
		end
		vim.schedule(redraw)
	end
	local moved = { desc = "Keep the start page in the middle", callback = follow }
	vim.api.nvim_create_autocmd({ "WinResized", "VimResized", "DirChanged" }, moved)
	redraw()
end

return start
