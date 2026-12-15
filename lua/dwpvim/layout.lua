-- The windows of the editor by their part in the layout (docs/DESIGN.md): the
-- left dock, the floats, and the edit area, where files open.

local layout = {}

--- Mark a window as the left dock.
---@param win integer
function layout.mark_dock(win)
	vim.w[win].dwpvim_dock = true
end

--- The left dock of the current tab page, or nil.
function layout.dock()
	for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
		if vim.w[win].dwpvim_dock then
			return win
		end
	end
end

--- Open the left dock with a buffer in it. The focus stays where it is.
--- `selected` is the highlight group of the current row.
---@param buf integer
---@param width integer
---@param selected string
---@return integer
function layout.open_dock(buf, width, selected)
	local win = vim.api.nvim_open_win(buf, false, { split = "left", win = -1, width = width })
	layout.mark_dock(win)
	local settings = {
		number = false, relativenumber = false, signcolumn = "no", foldcolumn = "0", wrap = false, list = false,
		spell = false, fillchars = "eob: ", cursorline = true, winfixwidth = true, winfixbuf = true, colorcolumn = "",
		winhighlight = "CursorLine:" .. selected,
	}
	for name, value in pairs(settings) do
		vim.api.nvim_set_option_value(name, value, { win = win, scope = "local" })
	end
	vim.api.nvim_win_set_width(win, width)
	return win
end

--- Keep the dock from being alone on screen: the last edit window takes the
--- editor with it on :q, and is replaced when it closes in another way.
--- `surface` is what the dock shows: { is_open, open, close }.
---@param group integer
---@param surface table
function layout.guard_dock(group, surface)
	local function keep_edit_area()
		if not surface.is_open() or not layout.dock() or #layout.edit_windows() > 0 then
			return
		end
		if #vim.api.nvim_list_tabpages() > 1 then
			surface.close()
		else
			layout.edit_window()
		end
	end
	local function leave_with_last_window()
		local edit = layout.edit_windows()
		if #edit ~= 1 or edit[1] ~= vim.api.nvim_get_current_win() or not layout.dock() then
			return
		end
		if #vim.api.nvim_list_tabpages() > 1 or not surface.is_open() then
			return
		end
		surface.close()
		vim.schedule(function()
			surface.open() -- still here: Neovim refused to quit
		end)
	end
	local closed = { group = group, desc = "Keep an edit window beside the dock" }
	closed.callback = vim.schedule_wrap(keep_edit_area)
	vim.api.nvim_create_autocmd("WinClosed", closed)
	local quit = { group = group, desc = "Quit with the last edit window", callback = leave_with_last_window }
	vim.api.nvim_create_autocmd("QuitPre", quit)
end

--- Does the window belong to the edit area: neither the dock nor a float?
---@param win integer
---@return boolean
function layout.is_edit(win)
	return vim.api.nvim_win_is_valid(win)
		and vim.w[win].dwpvim_dock == nil
		and vim.api.nvim_win_get_config(win).relative == ""
end

--- The windows of the edit area of the current tab page.
---@return integer[]
function layout.edit_windows()
	return vim.tbl_filter(layout.is_edit, vim.api.nvim_tabpage_list_wins(0))
end

-- Can the window show another buffer? A terminal and a pinned window keep
-- theirs.
local function takes_files(win)
	return layout.is_edit(win)
		and not vim.wo[win].winfixbuf
		and vim.bo[vim.api.nvim_win_get_buf(win)].buftype ~= "terminal"
end

--- The edit window: the current one, else the one that was current before,
--- else the first of the edit area, else a new one right of the dock.
---@return integer
function layout.edit_window()
	local current = vim.api.nvim_get_current_win()
	local previous = vim.fn.win_getid(vim.fn.winnr("#"))
	local windows = { current }
	if previous ~= 0 then
		windows[#windows + 1] = previous
	end
	vim.list_extend(windows, layout.edit_windows())
	for _, win in ipairs(windows) do
		if takes_files(win) then
			return win
		end
	end
	-- What was used last, or an empty buffer.
	local buffers = require("dwpvim.buffers")
	local buf = buffers.recent() or buffers.empty()
	local anchor = layout.edit_windows()[1]
	if anchor then
		return vim.api.nvim_open_win(buf, false, { split = "above", win = anchor })
	end
	local dock = layout.dock()
	local width = dock and vim.api.nvim_win_get_width(dock)
	local win = vim.api.nvim_open_win(buf, false, { split = "right", win = -1 })
	if dock and width then
		vim.api.nvim_win_set_width(dock, width)
	end
	return win
end

--- Set by a surface that borrows windows of the edit area (a diff): a
--- function that gives them back, called before a file opens.
---@type fun()?
layout.give_back = nil

-- Focus the window a file or a buffer goes to.
local function focus_target(how)
	if layout.give_back then
		layout.give_back()
	end
	if how == "tab" then
		vim.cmd("tabnew")
		vim.bo.bufhidden = "wipe"
		return
	end
	vim.api.nvim_set_current_win(layout.edit_window())
	if how == "vsplit" or how == "split" then
		vim.cmd(how)
	end
end

--- Show a buffer in the edit window and focus it; `how` as in open_file().
---@param buf integer
---@param how? "edit"|"vsplit"|"split"|"tab"
function layout.show_buffer(buf, how)
	focus_target(how)
	local before = vim.api.nvim_get_current_buf()
	vim.api.nvim_win_set_buf(0, buf)
	-- An empty buffer that only filled the window goes with it.
	local filler = before ~= buf
		and vim.api.nvim_buf_is_valid(before)
		and vim.api.nvim_buf_get_name(before) == ""
		and vim.bo[before].buftype == ""
		and not vim.bo[before].modified
		and #vim.fn.win_findbuf(before) == 0
	if filler then
		vim.api.nvim_buf_delete(before, {})
	end
end

--- Open a file in the edit window and focus it. `how` is "edit" (the
--- default), "vsplit", "split" or "tab". Returns whether it worked; a
--- failure is one message. `at` is { line, column }, both from 1.
---@param path string
---@param how? "edit"|"vsplit"|"split"|"tab"
---@param at? integer[]
---@return boolean
function layout.open_file(path, how, at)
	focus_target(how)
	-- `:edit +command name` runs the command, so no name may start with a "+".
	local name = vim.fn.fnamemodify(path, ":."):gsub("^%+", "./+")
	local ok, err = pcall(vim.cmd.edit, { args = { name }, magic = { file = false, bar = false } })
	if ok == false then
		vim.notify(("Could not open %s: %s"):format(path, tostring(err):gsub("^.-(E%d+:)", "%1")), vim.log.levels.ERROR)
	elseif at then
		local line = math.max(1, math.min(at[1], vim.api.nvim_buf_line_count(0)))
		vim.api.nvim_win_set_cursor(0, { line, math.max(0, (at[2] or 1) - 1) })
		vim.cmd("normal! zz")
	end
	return ok
end

return layout
