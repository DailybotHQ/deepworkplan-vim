-- The open buffers: closing them without losing a window or a change, and
-- moving between them. Every action is about the edit window, also when the
-- cursor is in the dock.

local confirm = require("dwpvim.confirm")
local layout = require("dwpvim.layout")

local buffers = {}

local function name_of(buf)
	local path = vim.api.nvim_buf_get_name(buf)
	return path == "" and "[No Name]" or vim.fn.fnamemodify(path, ":~:.")
end

local function listed()
	return vim.tbl_map(function(info)
		return info.bufnr
	end, vim.fn.getbufinfo({ buflisted = 1 }))
end

--- The listed buffer used last, other than `buf`, or nil.
---@param buf? integer
---@return integer?
function buffers.recent(buf)
	local best = nil
	for _, info in ipairs(vim.fn.getbufinfo({ buflisted = 1 })) do
		if info.bufnr ~= buf and (not best or info.lastused > best.lastused) then
			best = info
		end
	end
	return best and best.bufnr
end

--- A new empty buffer, for a window that needs one.
---@return integer
function buffers.empty()
	return vim.api.nvim_create_buf(true, false)
end

-- Delete a buffer; the windows that show it get the buffer used before it,
-- or an empty one.
local function drop(buf)
	local windows = vim.fn.win_findbuf(buf)
	if #windows > 0 then
		local other = buffers.recent(buf) or buffers.empty()
		for _, win in ipairs(windows) do
			vim.wo[win].winfixbuf = false
			vim.api.nvim_win_set_buf(win, other)
		end
	end
	if vim.api.nvim_buf_is_valid(buf) then -- a scratch buffer went with its window
		vim.api.nvim_buf_delete(buf, { force = true })
	end
end

--- Close a buffer and keep its windows. A modified buffer stays, with a
--- message; a terminal asks before its job ends.
---@param buf? integer the buffer of the edit window by default
function buffers.close(buf)
	local current = vim.api.nvim_get_current_win()
	local target = buf or vim.api.nvim_win_get_buf(layout.is_edit(current) and current or layout.edit_window())
	if vim.bo[target].buftype == "terminal" then
		return confirm("End the terminal and what runs in it?", "End", function()
			drop(target)
		end)
	end
	if vim.bo[target].modified then
		vim.notify(("%s has unsaved changes: it stays open"):format(name_of(target)), vim.log.levels.WARN)
		return
	end
	drop(target)
end

--- Close every other listed buffer. The modified ones and the terminals stay,
--- and are named.
function buffers.others()
	local keep = vim.api.nvim_win_get_buf(layout.edit_window())
	local stayed, terminals = {}, {}
	for _, buf in ipairs(listed()) do
		if buf ~= keep then
			if vim.bo[buf].buftype == "terminal" then
				terminals[#terminals + 1] = name_of(buf)
			elseif vim.bo[buf].modified then
				stayed[#stayed + 1] = name_of(buf)
			else
				drop(buf)
			end
		end
	end
	if #stayed > 0 then
		vim.notify(("Unsaved changes, still open: %s"):format(table.concat(stayed, ", ")), vim.log.levels.WARN)
	end
	if #terminals > 0 then
		vim.notify(("Terminals, still open: %s"):format(table.concat(terminals, ", ")), vim.log.levels.WARN)
	end
end

--- Show the alternate file, or the buffer used last when there is none.
function buffers.alternate()
	local win = layout.edit_window()
	vim.api.nvim_set_current_win(win)
	local other = vim.fn.bufnr("#")
	if other < 1 or vim.fn.buflisted(other) == 0 then
		other = buffers.recent(vim.api.nvim_win_get_buf(win)) or -1
	end
	if other > 0 then
		layout.show_buffer(other)
	else
		vim.notify("No other buffer", vim.log.levels.INFO)
	end
end

--- Show the listed buffer `step` places after the current one, around the
--- end of the list.
---@param step integer
function buffers.step(step)
	local all = listed()
	if #all == 0 then
		return
	end
	local current = vim.api.nvim_win_get_buf(layout.edit_window())
	local at = vim.fn.index(all, current) -- from 0, or -1
	if at < 0 then
		at = step > 0 and -1 or 0
	end
	layout.show_buffer(all[(at + step) % #all + 1])
end

return buffers
