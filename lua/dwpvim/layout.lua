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

-- What a new edit window shows: the listed buffer used last, or an empty one.
local function recent_buffer()
	local best = nil
	for _, info in ipairs(vim.fn.getbufinfo({ buflisted = 1 })) do
		if vim.bo[info.bufnr].buftype == "" and (not best or info.lastused > best.lastused) then
			best = info
		end
	end
	return best and best.bufnr or vim.api.nvim_create_buf(true, false)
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
	local buf = recent_buffer()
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

-- Focus the window a file or a buffer goes to.
local function focus_target(how)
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
	vim.api.nvim_win_set_buf(0, buf)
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
	local ok, err = pcall(vim.cmd.edit, { args = { vim.fn.fnamemodify(path, ":.") }, magic = { file = false, bar = false } })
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
