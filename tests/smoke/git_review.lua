-- Git review: the panel and its groups, the side-by-side diff and what is
-- painted in it, staging, unstaging and discarding one file, and the two
-- windows and the dock as they were after closing.

local h = dofile("tests/smoke/harness.lua")

h.check(vim.uv.fs_stat("lua/dwpvim/git/review.lua") ~= nil, "the review module is missing")
if not vim.uv.fs_stat("lua/dwpvim/git/review.lua") then
	h.done()
end

local numbers = {}
for i = 1, 60 do
	numbers[i] = "line " .. i
end
local repo = h.repository({
	["a.txt"] = numbers, ["b.txt"] = { "one", "two" }, ["c.txt"] = { "c" }, ["gone.txt"] = { "gone" },
	["old.txt"] = { "a file", "that is", "renamed" }, ["*.txt"] = { "star" }, ["safe.txt"] = { "safe" },
})
local edited = vim.deepcopy(numbers)
edited[5] = "line FIVE"
table.remove(edited, 20)
table.insert(edited, 40, "new one")
table.insert(edited, 41, "new two")
repo.write("a.txt", edited)
repo.write("b.txt", { "one", "two", "three" })
repo.git("add", "b.txt")
repo.git("mv", "old.txt", "new.txt")
vim.fn.delete(repo.dir .. "/gone.txt")
repo.write("src/fresh.txt", { "fresh", "file" })
repo.write("*.txt", { "another star" })
repo.write("safe.txt", { "also changed" })

local child = h.child({ cwd = repo.dir, args = { "c.txt" } })
child.lua([[
	_G.notes, _G.asked, _G.pick = {}, {}, 1
	vim.notify = function(message) notes[#notes + 1] = message end
	vim.ui.select = function(items, opts, done)
		asked[#asked + 1] = { opts.prompt, unpack(items) }
		done(items[pick])
	end
]])
local LIST = 'vim.fn.getbufline("dwpvim://review", 1, "$")'
local function is(expression, want, label)
	child.wait(("vim.deep_equal(%s, %s)"):format(expression, vim.inspect(want, { newline = " ", indent = "" })), 5000)
	h.eq(child.lua("return " .. expression), want, label)
end
local function cached()
	return vim.split(vim.trim(repo.git("diff", "--cached", "--name-only", "--no-renames")), "\n")
end
local function stand_on(name, group)
	child.lua([[
		local name, group = ...
		local buf = vim.fn.bufnr("dwpvim://review")
		local now
		for i, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
			now = line:match("^(%a+) %(") or now
			if vim.endswith(line, " " .. name) and (not group or group == now) then
				vim.api.nvim_set_current_win(vim.fn.win_findbuf(buf)[1])
				vim.api.nvim_win_set_cursor(0, { i, 0 })
			end
		end
	]], name, group)
end

-- 1. The groups, in the dock, where the explorer was.
h.check(child.lua('return require("dwpvim.explorer").is_open()'), "the explorer is not open before the panel")
child.keys("<Space>gs")
is(LIST, {
	"Staged (2)", "  M b.txt", "  R new.txt", "Unstaged (4)", "  M *.txt", "  M a.txt", "  D gone.txt", "  M safe.txt",
	"Untracked (1)", "  ? src/fresh.txt",
}, "the groups of the panel")
h.eq(child.lua("return vim.bo.filetype"), "dwpvim-review", "the focus after SPC g s")
h.check(not child.lua('return require("dwpvim.explorer").is_open()'), "the explorer stays beside the panel")
h.eq(child.lua("return #vim.api.nvim_tabpage_list_wins(0)"), 2, "windows with the panel")

-- 2. The diff of a.txt: one changed, one removed and two added lines, with
-- filler that keeps the sides level.
stand_on("a.txt")
child.keys("<CR>")
is('vim.fn.bufname()', "dwpvim://b/a.txt", "the focus after Enter")
h.eq(child.lua("return #vim.api.nvim_tabpage_list_wins(0)"), 3, "windows with a diff")
h.eq(child.lua("return vim.api.nvim_win_get_cursor(0)"), { 5, 0 }, "the first hunk")
local PAINTED = [[(function()
	local space, out = vim.api.nvim_get_namespaces().dwpvim_diff, {}
	for _, side in ipairs({ "a", "b" }) do
		local buf = vim.fn.bufnr("^dwpvim://" .. side .. "/")
		for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, space, 0, -1, { details = true })) do
			local what = mark[4].line_hl_group or mark[4].hl_group or (#mark[4].virt_lines .. " filler")
			out[#out + 1] = side .. (mark[2] + 1) .. " " .. what .. " " .. vim.trim(mark[4].sign_text or "")
		end
	end
	return out
end)()]]
local painted = child.lua("return " .. PAINTED)
table.sort(painted)
h.eq(painted, {
	"a20 ReviewRemoved -", "a40 2 filler ", "a5 DiffText ", "a5 ReviewChanged ~",
	"b19 1 filler ", "b40 ReviewAdded +", "b41 ReviewAdded +", "b5 DiffText ", "b5 ReviewChanged ~",
}, "what is painted in the diff")

-- The same on the screen grid: the same rows on both sides, and the number of
-- cells in the color of a changed line.
child.keys("gg")
local function sides(row)
	return child.lua([[
		local row = ...
		vim.cmd("redraw!")
		local out = {}
		for i, side in ipairs({ "a", "b" }) do
			local win = vim.fn.win_findbuf(vim.fn.bufnr("^dwpvim://" .. side .. "/"))[1]
			local at, text = vim.fn.win_screenpos(win), {}
			local info = vim.fn.getwininfo(win)[1]
			for col = at[2] + info.textoff, at[2] + info.width - 1 do
				text[#text + 1] = vim.fn.screenstring(at[1] + row - 1, col)
			end
			out[i] = vim.trim(table.concat(text))
		end
		return out
	]], row)
end
h.eq(sides(5), { "line 5", "line FIVE" }, "row 5")
h.eq(sides(19), { "line 19", "line 19" }, "row 19")
local removed = sides(20)
h.check(removed[1] == "line 20" and removed[2]:find("^%-%-%-") ~= nil, "row 20: %s", vim.inspect(removed))
h.eq(sides(21), { "line 21", "line 21" }, "row 21")
local added = sides(41)
child.keys("G")
h.eq(child.lua([[
	local tops = {}
	for i, side in ipairs({ "a", "b" }) do
		tops[i] = vim.fn.getline and vim.fn.getbufline(vim.fn.bufnr("^dwpvim://" .. side .. "/"), "$")[1]
	end
	return tops
]]), { "line 60", "line 60" }, "the last lines")
local bottom = sides(child.lua("return vim.api.nvim_win_get_height(0)"))
h.eq(bottom, { "line 60", "line 60" }, "the last row of both sides after G")
h.check(added ~= nil, "the rows past the end")

-- The jumps, and back to the list.
child.keys("gg]c]c]c")
h.eq(child.lua("return vim.api.nvim_win_get_cursor(0)[1]"), 40, "]c in the diff")
child.keys("q")
is("vim.bo.filetype", "dwpvim-review", "the focus after q")
h.eq(child.lua("return #vim.api.nvim_tabpage_list_wins(0)"), 2, "windows after q")
h.eq(child.lua([[
	local win = require("dwpvim.layout").edit_windows()[1]
	return { vim.fs.basename(vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(win))), vim.wo[win].wrap, vim.wo[win].scrollbind }
]]), { "c.txt", true, false }, "the edit window after q")

-- 3. Stage, by key and by name: a file named *.txt is one file.
stand_on("*.txt")
child.keys("s")
is(LIST .. "[4]", "  R new.txt", "the list after s")
h.eq(cached(), { "*.txt", "b.txt", "new.txt", "old.txt" }, "the index after staging *.txt")
stand_on("gone.txt")
child.keys("s")
is(LIST .. "[4]", "  D gone.txt", "a deletion is staged")
stand_on("src/fresh.txt")
child.keys("s")
is(LIST .. "[6]", "  A src/fresh.txt", "a new file is staged")
h.eq(cached(), { "*.txt", "b.txt", "gone.txt", "new.txt", "old.txt", "src/fresh.txt" }, "the index after three more")

-- Unstage, also a rename, which is two paths.
for _, name in ipairs({ "*.txt", "gone.txt", "src/fresh.txt", "new.txt" }) do
	stand_on(name, "Staged")
	child.keys("u")
	child.wait(("not vim.tbl_contains(notes, 'x') and vim.tbl_contains(notes, %q)"):format("Unstaged " .. name), 5000)
	child.wait("false", 100)
end
is(LIST .. "[1]", "Staged (1)", "the list after u")
h.eq(cached(), { "b.txt" }, "the index after u")
h.eq(repo.read("*.txt"), { "another star" }, "the working file after u")

-- 4. Discard asks; Keep changes nothing, Discard restores one file.
stand_on("*.txt")
child.lua("asked = {}")
child.keys("d")
h.eq(child.lua("return asked"), { { "Discard changes in *.txt?", "Keep", "Discard" } }, "the question")
child.wait("false", 150)
h.eq(repo.read("*.txt"), { "another star" }, "the file after Keep")
child.lua("pick = 2")
child.keys("d")
h.check(child.wait('vim.tbl_contains(notes, "Discarded changes in *.txt")', 5000), "no word about the discard")
h.eq(repo.read("*.txt"), { "star" }, "the file after Discard")
h.eq(repo.read("a.txt"), edited, "another file after Discard")
h.eq(repo.read("safe.txt"), { "also changed" }, "a third file after Discard")
stand_on("src/fresh.txt")
child.lua("pick = 1")
child.keys("d")
child.wait("false", 150)
h.eq(repo.read("src/fresh.txt"), { "fresh", "file" }, "an untracked file after Keep")
child.lua("pick = 2 asked = {}")
child.keys("d")
h.check(h.wait(function()
	return repo.read("src/fresh.txt") == nil
end, 5000), "an untracked file stays after Discard")
h.eq(child.lua("return asked[1][1]"), "Discard src/fresh.txt? Git has no copy of it.", "the question for an untracked file")

-- What is refused: a staged file, a file with unsaved changes, a repository
-- inside this one, a conflict.
child.wait("false", 200)
child.lua("notes, asked = {}, {}")
stand_on("b.txt", "Staged")
child.keys("d")
h.eq(child.lua("return notes"), { "b.txt is staged: unstage it first" }, "the discard of a staged file")
child.lua([[
	vim.cmd("badd a.txt")
	vim.fn.bufload("a.txt")
	vim.api.nvim_buf_set_lines(vim.fn.bufnr("a.txt"), 0, 1, false, { "typed" })
	notes = {}
]])
stand_on("a.txt")
child.keys("d")
child.keys("s")
local unsaved = "a.txt has unsaved changes: save or undo them first"
h.eq(child.lua("return notes"), { unsaved, unsaved }, "a file with unsaved changes")
child.lua('vim.cmd("bwipeout! a.txt")')
vim.fn.mkdir(repo.dir .. "/nested")
vim.system({ "git", "init", "-q" }, { cwd = repo.dir .. "/nested" }):wait()
repo.write("nested/precious.txt", { "precious" })
child.keys("R")
h.check(child.wait(("vim.tbl_contains(%s, %q)"):format(LIST, "  ? nested/"), 5000), "a repository inside this one is not listed")
child.lua("notes = {}")
stand_on("nested/")
child.keys("d")
h.eq(child.lua("return #notes"), 1, "the message for a repository inside this one")
h.eq(repo.read("nested/precious.txt"), { "precious" }, "a repository inside this one after d")
h.eq(child.lua("return asked"), {}, "questions for what is refused")
vim.fn.delete(repo.dir .. "/nested", "rf")

-- 5. A buffer follows a discard, and the diff follows the repository.
child.lua('require("dwpvim.layout").open_file("safe.txt")')
stand_on("safe.txt")
child.keys("d")
h.check(child.wait('vim.fn.getbufline("safe.txt", 1)[1] == "safe"', 5000), "the buffer kept what was discarded")
stand_on("a.txt")
child.keys("<CR>")
h.check(child.wait('vim.fn.bufname() == "dwpvim://b/a.txt"'), "the diff did not open again")
repo.write("a.txt", vim.list_extend({ "from outside" }, edited))
h.check(child.wait('vim.fn.getbufline("dwpvim://b/a.txt", 1)[1] == "from outside"', 5000), "a change outside is not in the diff")
-- An addition above the first line: its filler is above it too.
child.keys("q")
child.keys("<CR>")
child.wait('vim.fn.bufname() == "dwpvim://b/a.txt"')
child.keys("Ggg")
h.eq(sides(2), { "line 1", "line 1" }, "the second row below an addition at the top")
repo.git("add", "a.txt")
h.check(child.wait('vim.bo.filetype == "dwpvim-review"', 5000), "the diff stays after its file was staged outside")
h.eq(child.lua("return #vim.api.nvim_tabpage_list_wins(0)"), 2, "windows after that")

-- A staged diff compares HEAD with the index.
stand_on("b.txt", "Staged")
child.keys("<CR>")
h.check(child.wait('vim.fn.bufname() == "dwpvim://b/b.txt"'), "no diff of a staged file")
h.eq(child.lua([[return {
	vim.api.nvim_buf_get_lines(vim.fn.bufnr("dwpvim://a/b.txt"), 0, -1, false),
	vim.api.nvim_buf_get_lines(0, 0, -1, false),
}]]), { { "one", "two" }, { "one", "two", "three" } }, "the two sides of a staged file")

-- A file opened meanwhile takes the edit window and not a side of the diff.
child.lua('require("dwpvim.layout").open_file("c.txt")')
h.eq(child.lua("return { vim.fn.bufname(), #vim.api.nvim_tabpage_list_wins(0) }"), { "c.txt", 2 }, "a file opened from a diff")

-- Closing one side with :q closes the other.
stand_on("b.txt", "Staged")
child.keys("<CR>")
child.wait('vim.fn.bufname() == "dwpvim://b/b.txt"')
child.lua('vim.cmd("quit")')
h.check(child.wait("#vim.api.nvim_tabpage_list_wins(0) == 2"), "a side of the diff stays alone")
h.eq(child.lua([[
	local win = require("dwpvim.layout").edit_windows()[1]
	return { vim.fn.bufname(vim.api.nvim_win_get_buf(win)), vim.wo[win].scrollbind }
]]), { "c.txt", false }, "the edit window after :q in a diff")

-- 6. SPC e takes the dock, SPC g s takes it back, q returns the explorer.
child.keys("<Space>e")
h.check(child.wait('require("dwpvim.explorer").is_open() and not require("dwpvim.git.review").is_open()'), "SPC e in the panel")
child.keys("<Space>gs")
h.check(child.wait('require("dwpvim.git.review").is_open() and not require("dwpvim.explorer").is_open()'), "SPC g s again")
child.keys("q")
h.check(child.wait('require("dwpvim.explorer").is_open() and not require("dwpvim.git.review").is_open()'), "q in the panel")
h.eq(child.lua("return vim.fn.bufname()"), "c.txt", "the focus after q")
child.keys("<Space>gd")
h.check(child.wait('vim.fn.bufname():find("^dwpvim://b/") ~= nil'), "SPC g d shows no diff")
h.eq(child.lua("return vim.fn.bufname()"), "dwpvim://b/a.txt", "SPC g d shows the first changed file")
-- A refresh that ends while another diff is being read does not undo the choice.
child.lua([[
	local current = require("dwpvim.git").current
	require("dwpvim.git.diff").show(current.files["b.txt"], true, { root = current.root })
	vim.api.nvim_exec_autocmds("User", { pattern = "DwpvimGitChanged", modeline = false })
]])
h.check(child.wait('vim.fn.bufname() == "dwpvim://b/b.txt"'), "a refresh dropped the diff that was asked for")
-- One whose file is gone before it was read leaves the open diff alone.
child.lua([[
	local git = require("dwpvim.git")
	local current, entry = git.current, git.current.files["a.txt"]
	require("dwpvim.git.diff").show(entry, false, { root = current.root })
	current.files["a.txt"] = nil
	vim.api.nvim_exec_autocmds("User", { pattern = "DwpvimGitChanged", modeline = false })
	current.files["a.txt"] = entry
]])
h.check(child.wait('require("dwpvim.git.diff").latest() == require("dwpvim.git.diff").current()'), "a diff is still being read")
h.eq(child.lua('return (require("dwpvim.git.diff").current() or { entry = {} }).entry.path'), "b.txt", "the open diff after another was gone")
child.keys("<Space>gs")
child.wait('vim.bo.filetype == "dwpvim-review"')
child.lua('vim.api.nvim_set_current_win(require("dwpvim.layout").edit_window())')
h.eq(child.messages():find("E%d+:"), nil, "an error message: " .. child.messages())
child.stop()

-- 7. Before the first commit; a binary file; an empty list; no repository.
local young = h.repository()
young.write("first.txt", { "first" })
young.git("add", "first.txt")
vim.fn.writefile({ "a\nb" }, young.dir .. "/blob.bin")
child = h.child({ cwd = young.dir })
child.keys("<Space>gs")
is(LIST, { "Staged (1)", "  A first.txt", "Untracked (1)", "  ? blob.bin" }, "the panel before the first commit")
stand_on("first.txt")
child.keys("u")
is(LIST, { "Untracked (2)", "  ? blob.bin", "  ? first.txt" }, "u before the first commit")
h.eq(young.read("first.txt"), { "first" }, "the file after that")
stand_on("blob.bin")
child.keys("<CR>")
h.check(child.wait('vim.fn.getline(1):find("binary", 1, true) ~= nil'), "the diff of a binary file")
child.keys("q")
young.git("add", "-A")
young.git("commit", "-q", "-m", "all")
is(LIST, { "No changes" }, "the panel with nothing changed")
child.keys("<CR>sud")
h.eq(child.messages():find("E%d+:"), nil, "keys on an empty list: " .. child.messages())
h.check(child.exits('vim.cmd("wincmd l") vim.cmd("quit")'), ":q in the last edit window does not leave the editor")

child = h.child({})
child.keys("<Space>gs")
h.check(child.wait('vim.api.nvim_exec2("messages", { output = true }).output:find("Not in a git repository", 1, true) ~= nil'), "SPC g s outside a repository")
h.check(not child.lua('return require("dwpvim.git.review").is_open()'), "a panel outside a repository")
child.stop()

h.done()
