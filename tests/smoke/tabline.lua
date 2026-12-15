-- Tab line: the listed buffers as tabs with their flags, on screen only
-- while there is more than one, a click that switches, and no process and no
-- file read while it renders.

local h = dofile("tests/smoke/harness.lua")

local loaded, tabline = pcall(require, "dwpvim.tabline")
h.check(loaded, "the tab line module is missing")
if not loaded then
	h.done()
end

-- 1. The render, over given tabs.
local function text(view)
	return (tabline.render(view):gsub("%%#%w+#", ""):gsub("%%%d+@.-@", ""):gsub("%%X", ""):gsub("%%=", "|"))
end
local tabs = {
	{ buf = 1, name = "a.lua" },
	{ buf = 2, name = "b.lua", modified = true, active = true },
	{ buf = 3, name = "c.lua" },
}
h.eq(text({ columns = 80, tabs = tabs }), " a.lua  b.lua +  c.lua |", "three tabs")
h.eq(text({ columns = 80, tabs = tabs, pages = { 1, 2 } }), " a.lua  b.lua +  c.lua | page 1/2 ", "with tab pages")
h.eq(text({ columns = 20, tabs = tabs }), "< b.lua +  c.lua |", "a narrow line")
h.eq(text({ columns = 12, tabs = tabs }), "< b.lua + >|", "the active tab alone")
h.eq(text({ columns = 80, tabs = {} }), "|", "no buffer")
local line = tabline.render({ columns = 80, tabs = tabs })
h.check(line:find("%%#TabLineSel#%%2@[^@]+@ b.lua") ~= nil, "the active tab is not highlighted: %s", line)
h.check(line:find("%%#TabLine#%%1@[^@]+@ a.lua") ~= nil, "an inactive tab: %s", line)

-- 2. The live line.
local dir = h.scratch()
for _, name in ipairs({ "one", "two" }) do
	vim.fn.mkdir(dir .. "/" .. name)
	vim.fn.writefile({ name }, dir .. "/" .. name .. "/same.txt")
end
vim.fn.writefile({ "x" }, dir .. "/x.txt")
local child = h.child({ cwd = dir, args = { "x.txt" } })
h.eq(child.lua("return vim.o.showtabline"), 0, "the tab line with one buffer")
child.lua('vim.cmd("edit one/same.txt")')
h.check(child.wait("vim.o.showtabline == 2"), "the tab line did not appear with a second buffer")
h.eq(child.screen()[1], " x.txt  same.txt", "the tabs of two buffers")
child.lua('vim.cmd("edit two/same.txt")')
h.eq(child.screen()[1], " x.txt  one/same.txt  two/same.txt", "two buffers with one name")
child.keys("ix<Esc>")
h.eq(child.screen()[1], " x.txt  one/same.txt  two/same.txt +", "the modified marker")

-- A click on the first tab.
child.lua([[
	vim.api.nvim_input_mouse("left", "press", "", 0, 0, 2)
	vim.api.nvim_input_mouse("left", "release", "", 0, 0, 2)
]])
h.check(child.wait('vim.fs.basename(vim.api.nvim_buf_get_name(0)) == "x.txt"'), "a click did not switch the buffer")

-- A click while the cursor is in the dock opens in the edit area.
child.lua([[
	local layout = require("dwpvim.layout")
	local edit = vim.api.nvim_get_current_win()
	local dock = vim.api.nvim_open_win(vim.api.nvim_create_buf(false, true), true, { split = "left", win = -1 })
	layout.mark_dock(dock)
	_G.smoke = { edit = edit, dock = dock, dock_buf = vim.api.nvim_win_get_buf(dock) }
	require("dwpvim.tabline").click(vim.fn.bufnr("one/same.txt"))
]])
h.check(child.lua("return vim.api.nvim_get_current_win() == smoke.edit"), "the click did not go to the edit window")
h.check(child.lua("return vim.api.nvim_win_get_buf(smoke.dock) == smoke.dock_buf"), "the click replaced the dock")

local calls = child.lua([[
	local calls, restore = {}, {}
	for _, spec in ipairs({
		{ vim.fn, "system" }, { vim.fn, "jobstart" }, { vim.fn, "readfile" }, { vim.uv, "spawn" },
		{ vim.uv, "fs_open" }, { vim.uv, "fs_stat" }, { vim, "system" }, { io, "open" },
	}) do
		local owner, name = spec[1], spec[2]
		local original = owner[name]
		restore[#restore + 1] = function() owner[name] = original end
		owner[name] = function(...)
			calls[#calls + 1] = name
			return original(...)
		end
	end
	vim.cmd("redrawtabline")
	require("dwpvim.tabline").line()
	for _, undo in ipairs(restore) do undo() end
	return calls
]])
h.eq(calls, {}, "what a redraw called")

child.lua([[vim.cmd("bwipeout! one/same.txt two/same.txt")]])
h.check(child.wait("vim.o.showtabline == 0"), "the tab line stays with one buffer left")
h.eq(child.messages():find("E%d+:"), nil, "an error message")

h.done()
