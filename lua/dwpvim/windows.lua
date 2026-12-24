-- The windows of the edit area: moves, splits, sizes and the zoom. The left
-- dock keeps its place and its width through all of them.

local layout = require("dwpvim.layout")

local windows = {}

--- Move to the window on a side: "h", "j", "k" or "l".
function windows.move(side)
	vim.cmd.wincmd(side)
end

--- Split the edit window: "vsplit" or "split".
function windows.split(how)
	vim.api.nvim_set_current_win(layout.edit_window())
	vim.cmd(how)
end

--- Close the current window. The last window of the edit area stays, and in
--- the dock this closes the dock.
function windows.close()
	local win = vim.api.nvim_get_current_win()
	if vim.w[win].dwpvim_dock then
		return require("dwpvim.explorer").close()
	end
	local edit = layout.edit_windows()
	if #edit == 1 and edit[1] == win and #vim.api.nvim_list_tabpages() == 1 then
		vim.notify("The last window stays; :q leaves the editor", vim.log.levels.INFO)
		return
	end
	local ok, err = pcall(vim.api.nvim_win_close, win, false)
	if ok == false then
		vim.notify(tostring(err), vim.log.levels.WARN)
	end
end

--- Close the other windows of the edit area. The dock stays.
function windows.others()
	local keep = vim.api.nvim_get_current_win()
	if not layout.is_edit(keep) then
		keep = layout.edit_window()
	end
	for _, win in ipairs(layout.edit_windows()) do
		if win ~= keep then
			pcall(vim.api.nvim_win_close, win, false)
		end
	end
	vim.api.nvim_set_current_win(keep)
end

--- Give the windows of the edit area the same size.
function windows.equalize()
	vim.t.dwpvim_zoom = nil
	vim.cmd.wincmd("=")
end

--- Make the current window as large as it can be, or bring the sizes back.
--- When windows came or went meanwhile, they get equal sizes instead.
function windows.zoom()
	local zoom = vim.t.dwpvim_zoom
	if zoom then
		vim.t.dwpvim_zoom = nil
		if vim.deep_equal(zoom.layout, vim.fn.winlayout()) then
			vim.cmd(zoom.restore)
		else
			vim.cmd.wincmd("=")
		end
		return
	end
	vim.api.nvim_set_current_win(layout.edit_window())
	if #layout.edit_windows() < 2 then
		return
	end
	vim.t.dwpvim_zoom = { restore = vim.fn.winrestcmd(), layout = vim.fn.winlayout() }
	local dock = layout.dock()
	local width = dock and vim.api.nvim_win_get_width(dock)
	vim.cmd.wincmd("_")
	vim.cmd.wincmd("|")
	if dock then
		vim.api.nvim_win_set_width(dock, width)
	end
end

--- Change the size of the current window: "width" or "height", by a step.
function windows.resize(side, step)
	local win = vim.api.nvim_get_current_win()
	if side == "width" then
		vim.api.nvim_win_set_width(win, math.max(1, vim.api.nvim_win_get_width(win) + step))
	else
		vim.api.nvim_win_set_height(win, math.max(1, vim.api.nvim_win_get_height(win) + step))
	end
end

return windows
