-- The tab line: the listed buffers as tabs, on screen while there is more
-- than one. Like the status line it only reads the editor during a redraw.
--
--   render(view)  pure: the text of the line for a list of tabs and a width
--   line()        what 'tabline' evaluates
--   click(buf)    the handler of a click on a tab
--   start()       show and hide the line as buffers come and go

local layout = require("dwpvim.layout")

local tabline = {}

local function escape(text)
	return (vim.fn.strtrans(text):gsub("%%", "%%%%"))
end

-- The tabs that fit: the active one always, then its neighbors, the right
-- one first. Returns the first and the last index.
local function visible(tabs, columns)
	local active = 1
	for i, tab in ipairs(tabs) do
		if tab.active then
			active = i
		end
	end
	local first, last, used = active, active, tabs[active] and tabs[active].width or 0
	local grown = true
	while grown do
		grown = false
		if tabs[last + 1] and used + tabs[last + 1].width <= columns then
			last = last + 1
			used = used + tabs[last].width
			grown = true
		end
		if tabs[first - 1] and used + tabs[first - 1].width <= columns then
			first = first - 1
			used = used + tabs[first].width
			grown = true
		end
	end
	return first, last
end

--- The text of the tab line. `view` holds columns, pages ({ current, total }
--- when there is more than one tab page) and tabs, each with buf, name,
--- modified and active.
---@param view table
---@return string
function tabline.render(view)
	local tabs = {}
	for i, tab in ipairs(view.tabs) do
		local text = " " .. tab.name .. (tab.modified and " +" or "") .. " "
		tabs[i] = { buf = tab.buf, active = tab.active, text = text, width = vim.fn.strdisplaywidth(text) }
	end
	local pages = view.pages and (" page %d/%d "):format(view.pages[1], view.pages[2]) or ""
	-- Two cells for the marks that say there is more on either side.
	local first, last = visible(tabs, view.columns - #pages - 2)
	local out = {}
	if first > 1 then
		out[#out + 1] = "%#TabLineFill#<"
	end
	for i = first, last do
		local tab = tabs[i]
		if tab then
			out[#out + 1] = ("%%#%s#%%%d@v:lua.require'dwpvim.tabline'.click@%s%%X"):format(
				tab.active and "TabLineSel" or "TabLine",
				tab.buf,
				escape(tab.text)
			)
		end
	end
	if last < #tabs then
		out[#out + 1] = "%#TabLineFill#>"
	end
	return table.concat(out) .. "%#TabLineFill#%=" .. pages
end

-- The listed buffers with the name each tab shows: the file name, with its
-- folder in front when two buffers share one.
local function listed()
	local buffers, times = {}, {}
	for _, info in ipairs(vim.fn.getbufinfo({ buflisted = 1 })) do
		local name = info.name == "" and "[No Name]" or vim.fs.basename(info.name)
		times[name] = (times[name] or 0) + 1
		buffers[#buffers + 1] = { buf = info.bufnr, path = info.name, name = name }
	end
	for _, entry in ipairs(buffers) do
		if times[entry.name] > 1 and entry.path ~= "" then
			entry.name = vim.fs.basename(vim.fs.dirname(entry.path)) .. "/" .. entry.name
		end
	end
	return buffers
end

-- The buffer that counts as active: the one of the current window, or of the
-- edit area while the cursor is in the dock or in a float.
local function active_buffer()
	local win = vim.api.nvim_get_current_win()
	if not layout.is_edit(win) then
		local previous = vim.fn.win_getid(vim.fn.winnr("#"))
		win = previous ~= 0 and layout.is_edit(previous) and previous or layout.edit_windows()[1] or win
	end
	return vim.api.nvim_win_get_buf(win)
end

--- What 'tabline' evaluates.
function tabline.line()
	local active = active_buffer()
	local tabs = {}
	for i, entry in ipairs(listed()) do
		tabs[i] = {
			buf = entry.buf,
			name = entry.name,
			modified = vim.bo[entry.buf].modified,
			active = entry.buf == active,
		}
	end
	local total = #vim.api.nvim_list_tabpages()
	return tabline.render({
		tabs = tabs,
		columns = vim.o.columns,
		pages = total > 1 and { vim.fn.tabpagenr(), total } or nil,
	})
end

--- A click on a tab shows its buffer in the edit window.
function tabline.click(buf)
	if vim.api.nvim_buf_is_valid(buf) then
		local win = layout.edit_window()
		vim.api.nvim_set_current_win(win)
		vim.api.nvim_win_set_buf(win, buf)
	end
end

local function update()
	local shown = #listed() > 1 or #vim.api.nvim_list_tabpages() > 1
	local value = shown and 2 or 0
	if vim.o.showtabline ~= value then
		vim.o.showtabline = value
	end
end

--- Show the line while more than one buffer is listed, from now on.
function tabline.start()
	vim.api.nvim_create_autocmd({ "BufAdd", "BufDelete", "BufWipeout", "BufEnter", "TabNew", "TabClosed" }, {
		group = vim.api.nvim_create_augroup("dwpvim_tabline", { clear = true }),
		desc = "Show or hide the tab line",
		-- A buffer still counts as listed while its own event runs.
		callback = vim.schedule_wrap(update),
	})
	update()
end

return tabline
