-- Buffers: closing keeps the windows and the unsaved changes, and the moves
-- between buffers go around the list.

local h = dofile("tests/smoke/harness.lua")

h.check(pcall(require, "dwpvim.buffers"), "the buffers module is missing")
if not package.loaded["dwpvim.buffers"] then
	h.done()
end

local dir = vim.uv.fs_realpath(h.scratch())
for _, name in ipairs({ "a.txt", "b.txt", "c.txt", "d.txt" }) do
	vim.fn.writefile({ name }, dir .. "/" .. name)
end
local child = h.child({ cwd = dir, args = { "a.txt" } })
child.lua([[
	_G.notes = {}
	vim.notify = function(message) notes[#notes + 1] = message end
	vim.ui.select = function(items, opts, done)
		_G.asked = opts.prompt
		done(items[_G.pick or 1])
	end
]])
local function name()
	return child.lua('return vim.fn.expand("%:t")')
end
local function listed()
	return child.lua([[return vim.tbl_map(function(info) return vim.fs.basename(info.name) end,
		vim.fn.getbufinfo({ buflisted = 1 }))]])
end
local function windows()
	return #child.lua("return vim.api.nvim_tabpage_list_wins(0)")
end
for _, file in ipairs({ "b.txt", "c.txt", "d.txt" }) do
	child.lua("vim.cmd.edit(...)", file)
end
h.eq(listed(), { "a.txt", "b.txt", "c.txt", "d.txt" }, "the listed buffers")
h.eq(windows(), 2, "the explorer and one edit window")

-- Moves.
child.keys("]b")
h.eq(name(), "a.txt", "]b goes around the end")
child.keys("]b")
h.eq(name(), "b.txt", "]b")
child.keys("[b[b")
h.eq(name(), "d.txt", "[b goes around the start")
child.keys("<Space><Tab>")
h.eq(name(), "a.txt", "SPC Tab goes to the alternate file")
child.keys("<Space><Tab>")
h.eq(name(), "d.txt", "SPC Tab comes back")

-- Close: the window stays and shows what was used before.
child.lua('vim.cmd("vsplit")')
h.eq(windows(), 3, "windows before closing")
child.keys("<Space>bd")
h.eq(listed(), { "a.txt", "b.txt", "c.txt" }, "the buffers after SPC b d")
h.eq(windows(), 3, "windows after SPC b d")
h.eq(name(), "a.txt", "the buffer used before")
child.keys("ichanged <Esc>")
child.keys("<Space>bd")
h.eq(name(), "a.txt", "a modified buffer was closed")
h.eq(child.lua("return notes"), { "a.txt has unsaved changes: it stays open" }, "the message of a refused close")

-- From the dock the chord is about the edit window.
child.keys("]b")
child.lua('vim.api.nvim_set_current_win(require("dwpvim.layout").dock())')
child.keys("<Space>bd")
h.eq(listed(), { "a.txt", "c.txt" }, "SPC b d in the dock")
h.check(child.lua('return require("dwpvim.explorer").is_open()'), "SPC b d closed the dock")
child.keys("<C-l>")

-- Close the others: the modified one stays and is named.
child.lua([[vim.cmd("edit b.txt") vim.cmd("edit d.txt") notes = {}]])
child.keys("<Space>bo")
h.eq(listed(), { "a.txt", "d.txt" }, "the buffers after SPC b o")
h.eq(child.lua("return notes"), { "Unsaved changes, still open: a.txt" }, "the message of SPC b o")
h.eq(child.lua('return vim.fn.getbufline("a.txt", 1)[1]'), "changed a.txt", "the unsaved text after SPC b o")
h.eq(windows(), 3, "windows after SPC b o")

-- The last buffer leaves an empty one, which goes when a file opens.
child.lua([[vim.cmd("bwipeout! a.txt") vim.cmd("only") ]])
child.keys("<Space>bd")
h.eq(listed(), { "" }, "the buffers after closing the last one")
child.keys("<Space><Tab>]b[b")
h.eq(listed(), { "" }, "moving with one buffer")
child.lua('require("dwpvim.layout").show_buffer(vim.fn.bufadd("c.txt"))')
h.eq(#listed() <= 1, true, "the empty buffer stays after another one took its place")

-- A terminal asks before its job ends.
child.lua([[
	vim.cmd("enew")
	_G.job = vim.fn.jobstart({ "sh" }, { term = true })
	_G.term = vim.api.nvim_get_current_buf()
]])
child.keys("<Space>bd")
h.eq(child.lua("return asked"), "End the terminal and what runs in it?", "the question for a terminal")
h.check(child.lua("return vim.api.nvim_buf_is_valid(term)"), "a terminal was ended without a yes")
child.lua("pick = 2")
child.keys("<Space>bd")
h.check(not child.lua("return vim.api.nvim_buf_is_valid(term)"), "the terminal stays after a yes")
h.eq(child.messages():find("E%d+:"), nil, "an error message: " .. child.messages())

h.done()
