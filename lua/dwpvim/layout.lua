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
	local buf = vim.api.nvim_create_buf(true, false)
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

return layout
