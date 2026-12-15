-- Find: each source over a scratch project: which tool lists the files, what
-- is left out, the text search with rg and without it, the recent store, the
-- buffers and the help tags.

local h = dofile("tests/smoke/harness.lua")

h.check(pcall(require, "dwpvim.find"), "the find module is missing")
if not package.loaded["dwpvim.find"] then
	h.done()
end

local function write(path, lines)
	vim.fn.mkdir(vim.fs.dirname(path), "p")
	vim.fn.writefile(lines or { "x" }, path)
end
local dir = vim.uv.fs_realpath(h.scratch())
write(dir .. "/src/needle.lua", { "local a = 1", "return Needle(a)" })
write(dir .. "/src/window.lua", { "-- a needle in here", "", "\t  needle needle" })
write(dir .. "/docs/window/notes.md", { "nothing" })
write(dir .. "/.github/ci.yml", { "name: ci" })
write(dir .. "/.git/HEAD", { "needle" })
write(dir .. "/node_modules/pkg/needle.js", { "needle" })
write(dir .. "/ignored.log", { "needle" })
write(dir .. "/.gitignore", { "*.log", "node_modules" })
write(dir .. "/call(me).txt", { "x = f(1" })
vim.fn.writefile(vim.fn.list2blob and vim.list_extend({}, { "needle\nbinary" }) or {}, dir .. "/blob.bin", "b")

-- A PATH that holds only the named tools.
local function path_with(...)
	local bin = h.scratch()
	for _, tool in ipairs({ ... }) do
		local real = vim.fn.exepath(tool)
		if real ~= "" then
			vim.uv.fs_symlink(real, bin .. "/" .. tool)
		end
	end
	return bin
end
local function editor(path)
	return h.child({ cwd = dir, env = { PATH = path }, project = { explorer = { auto_open = "never" } } })
end
local function is(child, expression, want, label)
	child.wait(("vim.deep_equal(%s, %s)"):format(expression, vim.inspect(want, { newline = " ", indent = "" })), 5000)
	h.eq(child.lua("return " .. expression), want, label)
end
local ROWS = [[(function()
	local now = require("dwpvim.picker").current
	return now and vim.tbl_map(function(match) return match.text end, now.matches) or nil
end)()]]
local CLOSED = 'require("dwpvim.picker").current == nil'
local function current(child)
	return child.lua("return vim.api.nvim_buf_get_name(0)")
end

-- 1. The files, by each tool. rg and fd read .gitignore; the walk knows only
-- the junk list.
local tracked = {
	".dwpvim.json", ".github/ci.yml", ".gitignore", "blob.bin", "call(me).txt", "docs/window/notes.md",
	"src/needle.lua", "src/window.lua",
}
local with_ignored = vim.list_extend({ "ignored.log" }, tracked)
table.sort(with_ignored)
-- Without a repository rg and fd do not read .gitignore.
if vim.fn.executable("git") == 1 then
	vim.fn.delete(dir .. "/.git", "rf")
	vim.fn.system({ "git", "init", "-q", dir })
end
local fd = vim.fn.executable("fd") == 1 and "fd" or "fdfind" -- its name in Debian
for _, case in ipairs({ { "rg", tracked, "rg", fd }, { "fd", tracked, fd }, { "walk", with_ignored } }) do
	local name, want = case[1], case[2]
	if name == "walk" or vim.fn.executable(case[3]) == 1 then
		local child = editor(path_with(case[3], case[4]))
		h.eq(child.lua("return require('dwpvim.find').source(vim.fn.getcwd()).name"), name, "the source chosen")
		child.type("<Space>ff")
		local sorted = ("(function() local rows = %s or {} table.sort(rows) return rows end)()"):format(ROWS)
		is(child, sorted, want, "the files listed by " .. name)
		child.type("window")
		is(child, ROWS .. "[1]", "src/window.lua", "a file name wins over a folder")
		child.type("<CR>")
		h.check(child.wait(CLOSED), "the picker stays")
		h.eq(current(child), dir .. "/src/window.lua", "the file opened")
		h.eq(child.messages():find("E%d+:"), nil, "an error message: " .. child.messages())
		child.stop()
	else
		print("find: skipped the file source " .. name .. ", it is not installed")
	end
end

-- 2. The listing is kept, and listed again once it is stale.
local child = editor(path_with())
child.type("<C-p>")
is(child, "#" .. ROWS, #with_ignored, "C-p lists the files")
child.type("<Esc>")
child.wait(CLOSED)
write(dir .. "/src/late.lua")
child.lua([[
	_G.listed = 0
	local walk = require("dwpvim.find").source(vim.fn.getcwd())
	local list = walk.list
	walk.list = function(...) listed = listed + 1 return list(...) end
]])
child.type("<C-p>")
is(child, "#" .. ROWS, #with_ignored, "a fresh listing is reused")
h.eq(child.lua("return listed"), 0, "listings while the last one is fresh")
child.type("<Esc>")
child.wait(CLOSED)
child.lua('vim.api.nvim_exec_autocmds("FocusGained", {})')
child.type("<C-p>")
is(child, "#" .. ROWS, #with_ignored + 1, "a file created outside appears after FocusGained")
h.eq(child.lua("return listed"), 1, "listings after FocusGained")
child.type("<Esc>")
child.wait(CLOSED)
child.lua("vim.api.nvim_set_current_dir(...)", dir .. "/src")
child.type("<C-p>")
is(child, ROWS, { "late.lua", "needle.lua", "window.lua" }, "the files of another working directory")
child.type("<Esc>")
child.stop()
vim.fn.delete(dir .. "/src/late.lua")

-- 3. The text, with rg and with the built-in reader.
for _, tool in ipairs({ "rg", "reader" }) do
	if tool == "reader" or vim.fn.executable("rg") == 1 then
		child = editor(path_with(tool == "rg" and "rg" or nil))
		child.type("<Space>fw")
		h.check(child.wait("not (" .. CLOSED .. ")"), "SPC f w did not open the picker")
		child.type("needle")
		local want = {
			"src/needle.lua:2:8: return Needle(a)",
			"src/window.lua:1:6: -- a needle in here",
			"src/window.lua:3:4: needle needle",
		}
		if tool == "reader" then
			table.insert(want, 1, "ignored.log:1:1: needle")
		end
		is(child, ROWS, want, "the matches of needle with " .. tool)
		child.type("<BS><BS><BS><BS><BS><BS>Needle")
		is(child, ROWS, { "src/needle.lua:2:8: return Needle(a)" }, "a capital letter respects the case with " .. tool)
		child.type("<BS><BS><BS><BS><BS><BS>f(1")
		is(child, ROWS, { "call(me).txt:1:5: x = f(1" }, "a text that is no expression with " .. tool)
		child.type("<BS><BS><BS>absent")
		is(child, ROWS, {}, "no match with " .. tool)
		child.type("<Esc>")
		child.wait(CLOSED)
		-- Typed in one go with Enter: the choice waits for the answer.
		child.type("<Space>/")
		child.type("in here<CR>")
		h.check(child.wait(CLOSED .. ' and vim.fn.expand("%:t") == "window.lua"'), "Enter did not open the match with " .. tool)
		h.eq(child.lua("return vim.api.nvim_win_get_cursor(0)"), { 1, 12 }, "the cursor on the match")
		is(child, "#vim.fn.getqflist()", 1, "the matches in the quickfix list")
		child.type("<Space>/")
		child.type("needle<C-q>")
		is(child, "vim.bo.buftype", "quickfix", "C-q opens the quickfix list")
		is(child, "#vim.fn.getqflist()", #want, "the quickfix list with " .. tool)
		child.keys("G<CR>")
		h.eq(child.lua("return vim.api.nvim_win_get_cursor(0)"), { 3, 3 }, "Enter in the quickfix list jumps")
		h.eq(child.messages():find("E%d+:"), nil, "an error message: " .. child.messages())
		h.eq(
			child.messages():find("rg not found", 1, true) ~= nil,
			tool == "reader",
			"the message about the missing tool with " .. tool
		)
		child.stop()
	else
		print("find: skipped the text search with rg, it is not installed")
	end
end

-- 4. The recent files: newest first, each once, over two sessions, capped.
child = editor(path_with())
for _, name in ipairs({ "src/needle.lua", "src/window.lua", ".gitignore", "src/needle.lua" }) do
	child.lua("vim.cmd.edit(...)", name)
end
child.lua('vim.cmd("edit .git/HEAD")')
local RECENT = [[vim.tbl_map(function(path) return vim.fs.basename(path) end, require("dwpvim.recent").list())]]
is(child, "vim.list_slice(" .. RECENT .. ", 1, 3)", { "needle.lua", ".gitignore", "window.lua" }, "the recent files")
h.check(not vim.tbl_contains(child.lua("return " .. RECENT), "HEAD"), "a file of .git is a recent file")
child.lua('vim.cmd("edit src/window.lua")')
h.check(child.exits("vim.cmd('qa!')"), "the editor did not quit")
child = editor(path_with())
is(child, "vim.list_slice(" .. RECENT .. ", 1, 2)", { "window.lua", "needle.lua" }, "the recent files of the next session")
child.lua([[
	require("dwpvim.config").values.picker.recent_size = 2
	vim.cmd("edit docs/window/notes.md")
]])
is(child, RECENT, { "notes.md", "window.lua" }, "the recent files at their limit")
h.check(
	child.wait([[(function()
		local file = io.open(require("dwpvim.recent").path())
		local paths = file and vim.json.decode(file:read("*a")) or {}
		return #paths == 2 and vim.endswith(paths[1], "notes.md")
	end)()]], 4000),
	"the store was not written after a pause"
)
child.type("<Space>fo")
is(child, ROWS, { "src/window.lua" }, "SPC f o leaves the current file out")
child.type("<CR>")
h.check(child.wait('vim.fn.expand("%:t") == "window.lua"'), "SPC f o did not open the file")
child.lua([[
	local file = io.open(require("dwpvim.recent").path(), "w")
	file:write("not json")
	file:close()
]])
h.eq(child.lua("return #require('dwpvim.recent').list() > 0"), true, "the recent files over a broken store")

-- 5. The buffers: the current one last, and how a choice opens.
child.lua([[
	vim.cmd("%bwipeout!")
	vim.cmd("edit src/needle.lua") vim.cmd("edit .gitignore") vim.cmd("edit src/window.lua")
	vim.fn.setline(1, "changed")
]])
child.type("<Space>fb")
is(child, ROWS .. "[3]", "src/window.lua +", "the current buffer is last, with its modified marker")
child.type("needle<C-v>")
h.check(child.wait('vim.fn.expand("%:t") == "needle.lua"'), "the buffer was not shown")
h.eq(#child.lua("return vim.api.nvim_tabpage_list_wins(0)"), 2, "windows after C-v")
child.type("<Space>bb")
is(child, "#" .. ROWS, 3, "SPC b b lists the buffers")
child.type("<Esc>")
child.wait(CLOSED)

-- 6. The help tags.
child.type("<Space>fh")
h.check(child.wait("#(" .. ROWS .. ") > 100"), "SPC f h lists no tags")
child.type("nvim_win_get_cursor()<CR>")
h.check(child.wait('vim.bo.buftype == "help"'), "SPC f h did not open a help page")
h.check(child.lua("return vim.api.nvim_get_current_line()"):find("nvim_win_get_cursor", 1, true) ~= nil, "another tag opened")
h.eq(child.messages():find("E%d+:"), nil, "an error message: " .. child.messages())

h.done()
