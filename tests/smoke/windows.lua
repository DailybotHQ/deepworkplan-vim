-- Windows: moves, splits, closing, sizes and the zoom, with the dock in its
-- place through all of them.

local h = dofile("tests/smoke/harness.lua")

h.check(pcall(require, "dwpvim.windows"), "the windows module is missing")
if not package.loaded["dwpvim.windows"] then
	h.done()
end

local dir = h.scratch()
vim.fn.writefile({ "a" }, dir .. "/a.txt")
local child = h.child({ cwd = dir, args = { "a.txt" } })
child.lua("_G.notes = {} vim.notify = function(message) notes[#notes + 1] = message end")
local function windows()
	return #child.lua("return vim.api.nvim_tabpage_list_wins(0)")
end
local function dock_width()
	return child.lua([[local dock = require("dwpvim.layout").dock()
		return dock and vim.api.nvim_win_get_width(dock) or 0]])
end
local function current()
	return child.lua("return vim.api.nvim_get_current_win()")
end
local function size()
	return child.lua("return { vim.api.nvim_win_get_width(0), vim.api.nvim_win_get_height(0) }")
end

-- Splits, also from the dock.
local first = current()
child.keys("<Space>wv")
local right = current()
h.eq(windows(), 3, "windows after SPC w v")
h.check(right ~= first, "the new split has no focus")
child.lua('vim.api.nvim_set_current_win(require("dwpvim.layout").dock())')
child.keys("<Space>ws")
h.eq(windows(), 4, "windows after SPC w s in the dock")
h.check(child.lua('return require("dwpvim.layout").is_edit(0 + vim.api.nvim_get_current_win())'), "the dock was split")
h.eq(dock_width(), 32, "the dock after two splits")
local below = current()

-- Moves, with both sets of chords.
for _, chords in ipairs({ { "<C-%s>", "Ctrl" }, { "<Space>w%s", "SPC w" } }) do
	local function go(side)
		child.keys(chords[1]:format(side))
		return current()
	end
	child.lua("vim.api.nvim_set_current_win(...)", below)
	local above = go("k")
	h.check(above ~= below, "%s k", chords[2])
	h.eq(go("j"), below, chords[2] .. " j")
	go("h")
	go("h")
	go("h")
	h.check(child.lua("return vim.w.dwpvim_dock == true"), "%s h does not reach the dock", chords[2])
	h.check(go("l") ~= child.lua('return require("dwpvim.layout").dock()'), "%s l does not leave the dock", chords[2])
end

-- Sizes.
child.lua("vim.api.nvim_set_current_win(...)", right)
local before = size()
child.keys("<Space>w>")
h.eq(size()[1], before[1] + 4, "SPC w >")
child.keys("<Space>w<lt><Space>w<lt>")
h.eq(size()[1], before[1] - 4, "SPC w <")
child.lua("vim.api.nvim_set_current_win(...)", below)
before = size()
child.keys("<Space>w+")
h.eq(size()[2], before[2] + 2, "SPC w +")
child.keys("<Space>w-")
h.eq(size()[2], before[2], "SPC w -")
child.keys("<Space>w=")
h.eq(dock_width(), 32, "the dock after SPC w =")

-- The zoom, there and back.
local sizes = "return vim.tbl_map(vim.api.nvim_win_get_width, vim.api.nvim_tabpage_list_wins(0))"
local normal = child.lua(sizes)
before = size()
child.keys("<Space>wz")
local zoomed = size()
h.check(zoomed[1] > before[1] + 20 and zoomed[2] > before[2] + 5, "the zoom: %s", vim.inspect(zoomed))
h.eq(dock_width(), 32, "the dock while zoomed")
h.eq(windows(), 4, "windows while zoomed")
child.keys("<Space>wz")
h.eq(child.lua(sizes), normal, "the sizes after the zoom")
child.keys("<Space>wz")
child.keys("<Space>wc")
child.keys("<Space>wz")
h.eq(windows(), 3, "windows after closing the zoomed one")
h.eq(dock_width(), 32, "the dock after a zoom that lost its window")

-- Close, and close the others.
child.keys("<Space>wv<Space>ws")
local keep = current()
child.keys("<Space>wo")
h.eq(windows(), 2, "windows after SPC w o")
h.eq(current(), keep, "the window that stays")
h.eq(dock_width(), 32, "the dock after SPC w o")
child.keys("<Space>wc")
h.eq(windows(), 2, "the last edit window was closed")
h.eq(#child.lua("return notes"), 1, "the message about the last window")
child.lua([[vim.cmd("split") vim.api.nvim_set_current_win(require("dwpvim.layout").dock())]])
child.keys("<Space>wo")
h.eq(windows(), 2, "windows after SPC w o in the dock")
h.eq(dock_width(), 32, "SPC w o in the dock closed it")
child.lua('vim.api.nvim_set_current_win(require("dwpvim.layout").dock())')
child.keys("<Space>wc")
h.eq({ windows(), dock_width() }, { 1, 0 }, "SPC w c in the dock closes it")
h.eq(child.messages():find("E%d+:"), nil, "an error message: " .. child.messages())

h.done()
