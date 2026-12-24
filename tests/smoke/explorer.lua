-- Explorer: at the start, as one dock, lazily, with its ignore rule, its
-- follow, its marks, and every file operation checked on disk with the
-- confirmation answered both ways. Everything runs in started editors over
-- scratch trees.

local h = dofile("tests/smoke/harness.lua")

h.check(pcall(require, "dwpvim.explorer"), "the explorer module is missing")
if not package.loaded["dwpvim.explorer"] then
	h.done()
end

local function write(path, text)
	vim.fn.mkdir(vim.fs.dirname(path), "p")
	vim.fn.writefile({ text or "x" }, path)
end
local function read(path)
	return vim.fn.filereadable(path) == 1 and vim.fn.readfile(path)[1] or nil
end
local function exists(path)
	return vim.uv.fs_lstat(path) ~= nil
end

local function tree()
	local dir = vim.uv.fs_realpath(h.scratch())
	for _, path in ipairs({
		"b.txt", "Alpha.txt", ".hidden", "app.min.js", "src/main.lua", "src/deep/er/leaf.lua", "docs/guide.md",
		"node_modules/pkg/index.js", ".git/config", "src/build/out.o", "src/__pycache__/m.pyc",
	}) do
		write(dir .. "/" .. path)
	end
	return dir
end

-- The text of the explorer rows, the root left out.
local ROWS = [[(function()
	local buf = vim.fn.bufnr("dwpvim://explorer")
	local lines = buf > 0 and vim.api.nvim_buf_get_lines(buf, 1, -1, false) or {}
	return lines
end)()]]
local function rows(child)
	return child.lua("return " .. ROWS)
end
local function until_rows(child, want, label)
	child.wait(("vim.deep_equal(%s, %s)"):format(ROWS, vim.inspect(want, { newline = " ", indent = "" })))
	h.eq(rows(child), want, label)
end
local DOCKS = [[vim.iter(vim.api.nvim_list_wins()):filter(function(win)
	return vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(win)) == "dwpvim://explorer"
end):totable()]]
local function docks(child)
	return #child.lua("return " .. DOCKS)
end
local function name_of_current(child)
	return child.lua("return vim.api.nvim_buf_get_name(0)")
end
-- Move to a row by the name at its end, inside the explorer.
local function go(child, name)
	child.lua([[
		local buf = vim.fn.bufnr("dwpvim://explorer")
		vim.api.nvim_set_current_win(vim.fn.win_findbuf(buf)[1])
		for i, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
			if vim.endswith(line, " " .. ...) then
				vim.api.nvim_win_set_cursor(0, { i, 0 })
				return
			end
		end
		error("no row " .. ...)
	]], name)
end
-- Answer the next questions: `pick` the index of a choice or nil, `type` a name.
local function answer(child, how)
	child.lua([[
		local how = ...
		_G.asked = {}
		vim.ui.select = function(items, opts, done)
			asked[#asked + 1] = { prompt = opts.prompt, items = items }
			done(how.pick and items[how.pick] or nil, how.pick)
		end
		vim.ui.input = function(opts, done)
			asked[#asked + 1] = { prompt = opts.prompt }
			done(how.type)
		end
		vim.notify = function(message, level)
			_G.notified = { message, level }
		end
		_G.notified = nil
	]], how)
end
local function asked(child)
	return child.lua("return asked")
end
local function notified(child)
	return child.lua("return notified and notified[1] or ''")
end

-- 1. At the start: the dock is there with a file, lazily filled, and the
-- edit window keeps the focus.
local dir = tree()
local child = h.child({ cwd = dir, args = { "b.txt" }, project = { explorer = { ignore = { "*.min.js" } } } })
h.eq(docks(child), 1, "explorer windows at the start")
local plain = { "+  docs", "+  src", "   Alpha.txt", "   b.txt" }
until_rows(child, plain, "the rows: folders first, dotfiles, junk and ignored names left out")
h.eq(name_of_current(child), dir .. "/b.txt", "the focus at a start with a file")
h.eq(child.lua("return vim.api.nvim_win_get_position((" .. DOCKS .. ")[1])"), { 0, 0 }, "the position of the dock")
h.eq(child.lua("return vim.api.nvim_win_get_width((" .. DOCKS .. ")[1])"), 32, "the width of the dock")
local facts = child.lua([[
	local buf = vim.fn.bufnr("dwpvim://explorer")
	return { vim.bo[buf].buftype, vim.bo[buf].buflisted, vim.bo[buf].modifiable }
]])
h.eq(facts, { "nofile", false, false }, "the explorer buffer")
local grid = child.screen()
h.check(vim.startswith(grid[2], "+  docs "), "the first folder on the grid: %s", grid[2])
h.check(vim.startswith(grid[5], "   b.txt "), "the last file on the grid: %s", grid[5])
h.check(grid[2]:find("│", 1, true) ~= nil, "no separator on the grid: %s", grid[2])
h.eq(
	child.lua([[local buf = vim.fn.bufnr("dwpvim://explorer")
		return vim.api.nvim_win_get_cursor(vim.fn.win_findbuf(buf)[1])[1] ]]),
	5,
	"the row of the current file"
)

-- 2. Lazy expansion, and h collapses.
h.eq(
	child.lua([[
		_G.seen = {}
		local scandir = vim.uv.fs_scandir
		vim.uv.fs_scandir = function(path, ...)
			seen[#seen + 1] = path
			return scandir(path, ...)
		end
		return seen
	]]),
	{},
	"listings before an expansion"
)
go(child, "src")
child.keys("l")
until_rows(child, { "+  docs", "-  src", "  +  deep", "     main.lua", "   Alpha.txt", "   b.txt" }, "src expanded")
h.eq(child.lua("return seen"), { dir .. "/src" }, "one expansion lists one folder")
child.keys("h")
until_rows(child, plain, "src collapsed")
child.keys("<CR>")
until_rows(child, { "+  docs", "-  src", "  +  deep", "     main.lua", "   Alpha.txt", "   b.txt" }, "Enter expands")
go(child, "main.lua")
child.keys("h")
until_rows(child, plain, "h on a file collapses its folder")

-- 3. Opening: Enter goes to the edit window, and the dock stays.
go(child, "Alpha.txt")
child.keys("<CR>")
h.eq(name_of_current(child), dir .. "/Alpha.txt", "Enter opens the file")
h.eq(docks(child), 1, "explorer windows after opening a file")
h.eq(#child.lua("return vim.api.nvim_tabpage_list_wins(0)"), 2, "windows after opening a file")

-- 4. The dotfiles.
go(child, "docs")
child.keys("H")
until_rows(child, { "+  docs", "+  src", "   .dwpvim.json", "   .hidden", "   Alpha.txt", "   b.txt" }, "H shows the dotfiles")
child.keys("H")
until_rows(child, plain, "H hides them again")

-- 5. Follow: the tree reveals the current file and re-roots with the
-- working directory.
child.lua('require("dwpvim.layout").open_file(...)', dir .. "/src/deep/er/leaf.lua")
local revealed = {
	"+  docs", "-  src", "  -  deep", "    -  er", "         leaf.lua", "     main.lua", "   Alpha.txt", "   b.txt",
}
until_rows(child, revealed, "the current file revealed")
local SELECTED = [[(function()
	local buf = vim.fn.bufnr("dwpvim://explorer")
	local line = vim.api.nvim_win_get_cursor(vim.fn.win_findbuf(buf)[1])[1]
	return vim.trim(vim.api.nvim_buf_get_lines(buf, line - 1, line, false)[1])
end)()]]
h.check(child.wait(SELECTED .. ' == "leaf.lua"'), "the cursor of the explorer: %s", child.lua("return " .. SELECTED))
child.lua("vim.api.nvim_set_current_dir(...)", dir .. "/src")
until_rows(child, { "-  deep", "  -  er", "       leaf.lua", "   main.lua" }, "re-rooted at the new working directory")
child.lua("vim.api.nvim_set_current_dir(...)", dir)
child.wait(SELECTED .. ' == "leaf.lua"')

-- 6. Toggle, q, and one window at most.
child.keys("<Space>e")
h.eq(docks(child), 0, "explorer windows after SPC e")
h.eq(name_of_current(child), dir .. "/src/deep/er/leaf.lua", "the focus after SPC e closed it")
child.keys("<Space>e")
h.eq(docks(child), 1, "explorer windows after SPC e again")
h.eq(name_of_current(child), "dwpvim://explorer", "the focus after SPC e opened it")
child.lua('require("dwpvim.explorer").open()')
h.eq(docks(child), 1, "explorer windows after a second open()")
child.lua('vim.cmd("tabnew") require("dwpvim.explorer").open()')
h.eq(docks(child), 1, "explorer windows over two tab pages")
child.lua('vim.cmd("tabclose")')
child.lua('require("dwpvim.explorer").open()')
h.eq(docks(child), 1, "explorer windows back in the first tab page")
go(child, "docs")
child.keys("q")
h.eq(docks(child), 0, "explorer windows after q")
child.keys("<Space>e")

-- 7. Marks come from a provider the explorer does not know.
child.lua([[
	require("dwpvim.explorer").set_mark_provider(function(path, folder)
		if vim.endswith(path, "/b.txt") then
			return { text = "M", group = "ExplorerMarkChanged" }
		elseif folder and vim.endswith(path, "/docs") then
			return { text = "?", group = "ExplorerMarkUntracked" }
		end
	end)
]])
h.check(child.wait('vim.startswith(' .. ROWS .. '[1], "+? docs")'), "the mark of a folder: %s", rows(child)[1])
h.eq(child.lua("local all = " .. ROWS .. " return all[#all]"), " M b.txt", "the mark of a file")
h.check(
	child.lua([[
		local buf = vim.fn.bufnr("dwpvim://explorer")
		local space = vim.api.nvim_get_namespaces().dwpvim_scratch
		for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, space, 0, -1, { details = true })) do
			if mark[4].hl_group == "ExplorerMarkChanged" then
				return true
			end
		end
		return false
	]]),
	"the mark is not painted"
)
child.lua('require("dwpvim.explorer").set_mark_provider(nil)')
h.check(child.wait(ROWS .. '[1] == "+  docs"'), "the marks stay without a provider")

-- 8. The width, and a long name that is shortened.
go(child, "docs")
child.keys(">")
h.eq(child.lua("return vim.api.nvim_win_get_width(0)"), 34, "the width after >")
for _ = 1, 12 do
	child.keys("<lt>")
end
h.eq(child.lua("return vim.api.nvim_win_get_width(0)"), 20, "the least width")
local long = ("long"):rep(12) .. ".txt"
-- macOS may lose what happens in the instant a watch starts: write it again.
local appeared = false
for _ = 1, 5 do
	write(dir .. "/" .. long)
	appeared = child.wait("vim.iter(" .. ROWS .. [[):any(function(line) return line:find("longlong") ~= nil end)]], 3000)
	if appeared then
		break
	end
end
h.check(appeared, "a file created outside did not appear")
for _, line in ipairs(rows(child)) do
	h.check(vim.fn.strdisplaywidth(line) <= 20, "a row is wider than the window: %s", line)
end
vim.fn.delete(dir .. "/" .. long)
h.check(
	child.wait("not vim.iter(" .. ROWS .. [[):any(function(line) return line:find("longlong") ~= nil end)]]),
	"a file deleted outside is still listed"
)
child.stop()

-- 9. The file operations.
dir = tree()
child = h.child({ cwd = dir, args = { "b.txt" } })
h.check(child.wait("#" .. ROWS .. " > 0"), "the explorer did not fill")

answer(child, { type = "new/inner.txt" })
go(child, "b.txt")
child.keys("a")
h.check(exists(dir .. "/new/inner.txt"), "a did not create the file")
h.check(child.wait(SELECTED .. ' == "inner.txt"'), "the new file is not selected: %s", child.lua("return " .. SELECTED))
answer(child, { type = "b.txt" })
write(dir .. "/b.txt", "kept")
go(child, "docs")
child.keys("<Space>") -- leaves no pending key behind
go(child, "b.txt")
child.keys("a")
h.eq(read(dir .. "/b.txt"), "kept", "creating over an existing file")
h.check(notified(child):find("exists already", 1, true) ~= nil, "the message: %s", notified(child))
answer(child, { type = "../escape.txt" })
child.keys("a")
h.check(not exists(vim.fs.dirname(dir) .. "/escape.txt"), "a name left the folder")
answer(child, { type = nil })
child.keys("a")
h.eq(notified(child), "", "a cancelled name")
answer(child, { type = "folder" })
child.keys("A")
h.eq(vim.fn.isdirectory(dir .. "/folder"), 1, "A creates a folder")
-- The user moves on before the tree was listed again: the cursor stays there.
h.check(child.wait(SELECTED .. ' == "+  folder"'), "the new folder is not selected")
answer(child, { type = "late.txt" })
go(child, "b.txt")
child.lua([[
	vim.api.nvim_feedkeys("a", "x", false)
	vim.api.nvim_win_set_cursor(0, { 2, 0 })
]])
h.check(child.wait("vim.iter(" .. ROWS .. [[):any(function(line) return line == "   late.txt" end)]]), "no row late.txt")
h.eq(child.lua("return " .. SELECTED), "+  docs", "the row the user went to")
-- `h` is such a move too.
go(child, "inner.txt")
answer(child, { type = "later.txt" })
child.lua('vim.api.nvim_feedkeys("ah", "x", false)')
child.wait(SELECTED .. ':find("later.txt", 1, true) ~= nil', 600) -- must not happen
h.eq(child.lua("return " .. SELECTED), "+  new", "the row after h")
h.check(exists(dir .. "/new/later.txt"), "a before h did not create the file")
vim.fn.delete(dir .. "/new/later.txt")
child.keys("l")
h.check(child.wait("vim.iter(" .. ROWS .. [[):any(function(line) return line:find("inner.txt", 1, true) ~= nil end)]]), "l after h")

-- Rename: free name, taken name refused, taken name confirmed, and an open
-- buffer that follows.
answer(child, { type = "c.txt" })
go(child, "b.txt")
child.keys("r")
h.check(not exists(dir .. "/b.txt") and read(dir .. "/c.txt") == "kept", "r did not rename")
h.eq(child.lua("return vim.fn.bufnr(...)", dir .. "/c.txt") > 0, true, "the buffer did not follow the rename")
h.eq(#asked(child), 1, "a rename to a free name asks only for the name")
write(dir .. "/Alpha.txt", "alpha")
for _, case in ipairs({ { pick = 1, left = "alpha" }, { left = "alpha" }, { pick = 2, left = "kept" } }) do
	answer(child, { type = "Alpha.txt", pick = case.pick })
	h.check(child.wait("vim.iter(" .. ROWS .. [[):any(function(line) return line == "   c.txt" end)]]), "no row c.txt")
	go(child, "c.txt")
	child.keys("r")
	h.eq(read(dir .. "/Alpha.txt"), case.left, "the existing file after answering " .. tostring(case.pick))
	local question = asked(child)[2]
	h.eq(question.prompt, "Rename c.txt to Alpha.txt? Alpha.txt exists and is replaced.", "the question of a rename")
	h.eq(question.items, { "Cancel", "Overwrite" }, "the choices of a rename")
end
h.check(not exists(dir .. "/c.txt"), "the old name is still there after the rename")
h.eq(vim.fn.glob(dir .. "/*dwpvim-*"), "", "what was set aside is still there")

-- Delete: refused, cancelled and confirmed; a folder; a link keeps its target.
for _, case in ipairs({ { pick = 1, left = true }, { left = true }, { pick = 2, left = false } }) do
	answer(child, case)
	h.check(child.wait("vim.iter(" .. ROWS .. [[):any(function(line) return line == "   Alpha.txt" end)]]), "no Alpha.txt")
	go(child, "Alpha.txt")
	child.keys("d")
	h.eq(exists(dir .. "/Alpha.txt"), case.left, "the file after answering " .. tostring(case.pick))
	h.eq(asked(child)[1], { prompt = "Delete Alpha.txt?", items = { "Keep", "Delete" } }, "the question of a deletion")
	h.eq(notified(child), case.left and "" or "Deleted Alpha.txt", "the message of a deletion")
end
local outside = h.scratch()
write(outside .. "/precious.txt", "precious")
vim.uv.fs_symlink(outside, dir .. "/folder/link")
vim.uv.fs_symlink(outside, dir .. "/link")
h.check(child.wait("vim.iter(" .. ROWS .. [[):any(function(line) return line == "+  link@" end)]]), "a link to a folder is not a folder")
answer(child, { pick = 2 })
go(child, "link@")
child.keys("d")
h.check(not exists(dir .. "/link"), "the link was not deleted")
h.eq(read(outside .. "/precious.txt"), "precious", "deleting a link touched its target")
go(child, "folder")
child.keys("d")
h.check(asked(child)[2].prompt == "Delete folder and everything in it?", "the question for a folder")
h.check(not exists(dir .. "/folder"), "the folder was not deleted")
h.eq(read(outside .. "/precious.txt"), "precious", "deleting a folder followed a link in it")

-- Copy and cut, over a free name and over a taken one.
write(dir .. "/docs/guide.md", "guide")
write(dir .. "/src/guide.md", "other")
answer(child, { pick = 1 })
go(child, "docs")
child.keys("l")
h.check(child.wait("vim.iter(" .. ROWS .. [[):any(function(line) return line == "     guide.md" end)]]), "docs did not expand")
go(child, "guide.md")
child.keys("c")
go(child, "src")
child.keys("p")
h.eq(read(dir .. "/src/guide.md"), "other", "a paste over a name was not refused")
h.eq(asked(child)[1].items, { "Cancel", "Overwrite" }, "the choices of a paste")
answer(child, { pick = 2 })
child.keys("p")
h.eq(read(dir .. "/src/guide.md"), "guide", "a confirmed paste")
h.eq(read(dir .. "/docs/guide.md"), "guide", "a copy keeps its source")
h.check(child.wait(SELECTED .. ' == "guide.md"'), "the pasted file is not selected")
answer(child, {})
go(child, "new")
child.keys("p")
h.eq(read(dir .. "/new/guide.md"), "guide", "a paste to a free name")
h.eq(asked(child), {}, "a paste to a free name asks nothing")
h.check(child.wait("vim.iter(" .. ROWS .. [[):any(function(line) return line == "-  new" end)]]), "the target is not shown")
go(child, "src")
child.keys("x")
go(child, "new")
child.keys("p")
h.check(not exists(dir .. "/src") and exists(dir .. "/new/src/deep/er/leaf.lua"), "x and p did not move the folder")
h.check(child.wait(SELECTED .. ' == "+  src"'), "the moved folder is not selected")
answer(child, {})
child.keys("p")
h.check(notified(child):find("Nothing to paste", 1, true) ~= nil, "a second paste after a cut: %s", notified(child))
go(child, "new")
child.keys("c")
child.keys("p")
h.check(notified(child):find("cannot go into itself", 1, true) ~= nil, "a folder into itself: %s", notified(child))
child.keys("y")
h.eq(child.lua([[return vim.fn.getreg('"')]]), dir .. "/new", "y yanks the path")

-- An operation that fails is a message, not an error.
vim.uv.fs_chmod(dir .. "/docs", 320) -- 0500
answer(child, { pick = 2 })
go(child, "docs")
child.keys("l")
h.check(child.wait("vim.iter(" .. ROWS .. [[):any(function(line) return line == "     guide.md" end)]]), "docs did not expand")
child.lua([[vim.fn.search("^     guide.md", "w")]])
go(child, "docs")
child.keys("j")
child.keys("d")
if exists(dir .. "/docs/guide.md") then
	h.check(notified(child):find("Could not delete docs/guide.md", 1, true) ~= nil, "a failure: %s", notified(child))
else
	print("explorer: skipped the failure message, this user ignores permissions")
end
vim.uv.fs_chmod(dir .. "/docs", 448) -- 0700

-- The help lists every key of the explorer.
child.keys("?")
local help = table.concat(child.lua("return vim.api.nvim_buf_get_lines(0, 0, -1, false)"), "\n")
for _, key in ipairs({ "j", "gg", "h", "l", "Enter", ".", "R", "a", "A", "r", "d", "x", "c", "p", "y", "<", ">", "H", "?", "q" }) do
	h.check(("\n" .. help):find("\n " .. vim.pesc(key) .. " +%u") ~= nil, "the help has no line for %s", key)
end
child.keys("q")
h.eq(name_of_current(child), "dwpvim://explorer", "the focus after the help")
h.eq(child.messages():find("E%d+:"), nil, "an error message: " .. child.messages())

-- 10. A click opens a file and toggles a folder.
child.lua([[
	vim.o.mouse = "a"
	local row = vim.fn.search("docs$", "nw")
	vim.api.nvim_input_mouse("left", "press", "", 0, row - 1, 5)
	vim.api.nvim_input_mouse("left", "release", "", 0, row - 1, 5)
]])
h.check(child.wait("vim.iter(" .. ROWS .. [[):any(function(line) return line == "+  docs" end)]]), "a click on a folder")
child.stop()

-- 11. The other starts.
dir = tree()
local function start(args, auto_open, cwd)
	local started = h.child({ cwd = cwd or dir, args = args, project = { explorer = { auto_open = auto_open } } })
	local open = docks(started)
	return open, started
end
for _, case in ipairs({
	{ {}, "always", 1 }, { {}, "no_args", 1 }, { { "b.txt" }, "no_args", 0 }, { {}, "never", 0 }, { { "b.txt" }, "never", 0 },
	{ { ".git/COMMIT_EDITMSG" }, "always", 0 }, { { "-d", "b.txt", "Alpha.txt" }, "always", 0 },
}) do
	local open, started = start(case[1], case[2])
	h.eq(open, case[3], ("explorer windows with %s and %s"):format(vim.inspect(case[1], { newline = "" }), case[2]))
	started.stop()
end
local _, empty = start({}, "always")
h.eq(name_of_current(empty), "dwpvim://explorer", "the focus at a start with no file")
empty.stop()
local open, folder = start({ "src" }, "always")
h.eq(open, 1, "explorer windows at a start with a folder")
h.eq(folder.lua("return vim.fn.getcwd()"), dir .. "/src", "the working directory at a start with a folder")
until_rows(folder, { "+  deep", "   main.lua" }, "the tree of the folder")
folder.stop()

-- 12. The dock never ends up alone, and the last edit window quits.
local _, alone = start({ "b.txt" }, "always")
alone.lua([[vim.cmd("split") vim.cmd("only")]])
h.eq(docks(alone), 0, ":only closes the dock like any window")
alone.lua('require("dwpvim.explorer").open()')
alone.lua([[vim.api.nvim_win_close(0, true)]])
h.check(alone.wait("#vim.api.nvim_tabpage_list_wins(0) == 2"), "no edit window beside the explorer")
alone.lua([[
	vim.api.nvim_set_current_win(require("dwpvim.layout").edit_window())
	vim.api.nvim_buf_set_lines(0, 0, -1, false, { "unsaved" })
	pcall(vim.cmd.quit)
]])
h.check(alone.wait("require('dwpvim.explorer').is_open()"), "a refused quit lost the explorer")
h.eq(alone.lua("return vim.bo.modified"), true, "the unsaved text after a refused quit")
h.check(alone.exits([[
	vim.api.nvim_set_current_win(require("dwpvim.layout").edit_window())
	vim.cmd("quit!")
]]), "the editor stays open with the explorer alone")

h.done()
