-- Safety: what a hostile or an unusual repository must not do to the person who
-- opens it, and what no action may lose. Each case is a finding of the review
-- of version 2.

local h = dofile("tests/smoke/harness.lua")

local function start(dir, args, opts)
	local child = h.child(vim.tbl_extend("force", { cwd = dir, args = args }, opts or {}))
	child.lua([[
		_G.notes, _G.asked, _G.pick, _G.before_answer = {}, {}, 2, nil
		vim.notify = function(message) notes[#notes + 1] = message end
		vim.ui.select = function(items, options, done)
			asked[#asked + 1] = options.prompt
			if before_answer then before_answer() end
			done(items[pick])
		end
	]])
	return child
end
local function note(child, pattern, label)
	local found = child.wait(("vim.iter(notes):any(function(note) return note:find(%q) ~= nil end)"):format(pattern), 8000)
	h.check(found, "%s: %s", label, vim.inspect(child.lua("return notes")))
	child.lua("notes = {}")
end
local function there(path)
	return vim.uv.fs_lstat(path) ~= nil
end
local function read(path)
	local ok, lines = pcall(vim.fn.readfile, path)
	return ok and lines or nil
end
-- Put the cursor on a file of the review panel and press a key.
local function in_panel(child, name, key)
	child.lua("require('dwpvim.git.review').open()")
	child.wait(("vim.iter(vim.fn.getbufline('dwpvim://review', 1, '$')):any(function(l) return vim.endswith(l, %q) end)"):format(" " .. name), 8000)
	h.check(child.lua([[
		local buf = vim.fn.bufnr("dwpvim://review")
		for i, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
			if vim.endswith(line, " " .. ...) then
				vim.api.nvim_set_current_win(vim.fn.win_findbuf(buf)[1])
				vim.api.nvim_win_set_cursor(0, { i, 0 })
				return true
			end
		end
	]], name), "%s is not in the panel", name)
	child.keys(key)
end

-- 1. A file name is never a command.
local dir = vim.uv.fs_realpath(h.scratch())
local trap = "+call writefile(['x'],'PWNED')"
for _, name in ipairs({ trap, "+42", "++bin x", "x" }) do
	vim.fn.writefile({ "text of " .. name }, dir .. "/" .. name)
end
local child = start(dir)
for _, name in ipairs({ trap, "+42", "++bin x" }) do
	child.lua('require("dwpvim.layout").open_file(...)', dir .. "/" .. name)
	h.eq(child.lua("return vim.api.nvim_buf_get_lines(0, 0, -1, false)"), { "text of " .. name }, "the file " .. name)
	h.eq(child.lua("return vim.api.nvim_buf_get_name(0)"), dir .. "/" .. name, "the name of " .. name)
end
h.check(not there(dir .. "/PWNED"), "a file name ran as a command")
child.stop()

-- 2. Looking at a repository runs nothing that its settings name.
local repo = h.repository({ ["a.txt"] = { "one" }, [".gitattributes"] = { "*.txt diff=x" } })
local ran = dir .. "/ran"
local program = dir .. "/program"
vim.fn.writefile({ "#!/bin/sh", ("echo run >> '%s'"):format(ran), "exit 1" }, program)
vim.uv.fs_chmod(program, 493)
for key, value in pairs({
	["core.fsmonitor"] = program, ["diff.external"] = program, ["diff.x.textconv"] = program,
	["gpg.program"] = program, ["log.showSignature"] = "true",
}) do
	repo.git("config", key, value)
end
repo.write("a.txt", { "two" })
child = start(repo.dir, { "a.txt" })
in_panel(child, "a.txt", "<CR>")
child.wait('vim.fn.bufname() == "dwpvim://b/a.txt"', 8000)
child.keys("q")
local id = vim.trim(repo.git("-c", "core.fsmonitor=false", "-c", "log.showSignature=false", "rev-parse", "HEAD"))
child.lua('require("dwpvim.git.log").show(...)', repo.dir, id)
h.check(child.wait(('vim.fn.bufname():find(%q, 1, true) ~= nil'):format(id), 8000), "the commit does not open")
child.stop()
-- Nor is a missing object fetched, from where the settings say.
local object = vim.trim(repo.git("-c", "core.fsmonitor=false", "rev-parse", "HEAD:a.txt"))
vim.fn.delete(("%s/.git/objects/%s/%s"):format(repo.dir, object:sub(1, 2), object:sub(3)))
for key, value in pairs({
	["core.repositoryformatversion"] = "1", ["extensions.partialClone"] = "origin",
	["remote.origin.url"] = repo.dir, ["remote.origin.promisor"] = "true", ["remote.origin.uploadpack"] = program,
}) do
	repo.git("config", key, value)
end
child = start(repo.dir, { "a.txt" })
child.lua("_G.read = false; require('dwpvim.git.signs').update(0, function() read = true end)")
h.check(child.wait("read", 8000), "the signs never settle without the object")
child.stop()
-- A clone can hide a bare repository with settings of its own in a folder.
local inner = repo.dir .. "/docs"
vim.system({ "git", "init", "-q", "--bare", inner }):wait()
vim.fn.mkdir(inner .. "/wt", "p")
vim.fn.writefile({ "x" }, inner .. "/wt/notes.txt")
vim.fn.writefile({ "[core]", "bare = false", "worktree = wt", ('fsmonitor = "%s"'):format(program) }, inner .. "/config")
child = start(inner, { "wt/notes.txt" })
child.lua("_G.read = false; require('dwpvim.git').refresh(function() read = true end)")
h.check(child.wait("read", 8000), "git is not read in the folder")
h.check(not there(ran), "a program of the repository ran")
child.stop()

-- 3. A settings file that is no file does not stop the start.
local odd = h.scratch()
vim.uv.fs_symlink("/dev/zero", odd .. "/.dwpvim.json")
child = h.child({ cwd = odd })
h.eq(child.lua("return #vim.api.nvim_get_keymap('n') > 50"), true, "the keys with a device as settings")
h.check(child.lua('return require("dwpvim.config").warnings[1] or ""'):find("not a settings file", 1, true) ~= nil, "no warning about the device")
child.stop()

-- 4. The review panel acts on the file it names, and on nothing else.
repo = h.repository({ ["a"] = { "a" }, ["old"] = { "one", "two", "three", "four", "five" }, ["c.txt"] = { "base" } })
vim.fn.delete(repo.dir .. "/a")
repo.write("a/b", { "only here" })
repo.write("a/c", { "only here" })
vim.uv.fs_rename(repo.dir .. "/old", repo.dir .. "/new")
repo.write("new", { "one", "two", "three", "four", "five", "more" })
repo.git("add", "-N", "new")
child = start(repo.dir, { "c.txt" })
in_panel(child, "a", "d")
note(child, "^a is a folder", "discarding a file that became a folder")
h.eq(read(repo.dir .. "/a/b"), { "only here" }, "a/b after that")
in_panel(child, "a", "s")
note(child, "^a is a folder now", "staging a file that became a folder")
h.check(not repo.git("diff", "--cached", "--name-only"):find("a/b", 1, true), "staging a took a/b along")
in_panel(child, "new", "d")
note(child, "git has no copy", "discarding a rename git has no copy of")
h.eq(#read(repo.dir .. "/new"), 6, "the lines of new after that")
h.eq(child.lua("return #asked"), 0, "questions about what is refused")
child.stop()

-- The other way round: a file stands where a folder was.
repo = h.repository({ ["a/b"] = { "b" }, ["a/z"] = { "z" }, ["c.txt"] = { "base" } })
vim.fn.delete(repo.dir .. "/a", "rf")
repo.write("a", { "only here" })
child = start(repo.dir, { "c.txt" })
in_panel(child, "a/b", "d")
note(child, "^a/b is in a folder that is a file now", "discarding below a file")
h.eq(read(repo.dir .. "/a"), { "only here" }, "the file after that")
in_panel(child, "a", "s")
note(child, "^a is a file where a folder was", "staging a file where a folder was")
h.eq(repo.git("diff", "--cached", "--name-only"), "", "what that staged")
child.lua('require("dwpvim.layout").open_file(...) require("dwpvim.git.hunks").stage()', repo.dir .. "/a")
note(child, "^a is a file where a folder was", "staging a hunk there")
h.eq(repo.git("diff", "--cached", "--name-only"), "", "what that hunk staged")
child.stop()

-- A submodule, also when git is told to go into them.
local sub = h.repository({ ["x"] = { "x" } })
repo = h.repository({ ["c.txt"] = { "base" } })
repo.git("-c", "protocol.file.allow=always", "submodule", "--quiet", "add", sub.dir, "sub")
repo.git("commit", "-q", "-m", "a submodule")
repo.git("config", "submodule.recurse", "true")
repo.write("sub/x", { "work" })
child = start(repo.dir, { "c.txt" })
in_panel(child, "sub", "d")
note(child, "^sub is a folder", "discarding a submodule")
h.eq(read(repo.dir .. "/sub/x"), { "work" }, "the work in the submodule")
child.stop()

-- A conflict is not staged with its markers, and is once they are gone.
repo = h.repository({ ["c.txt"] = { "base" } })
repo.git("switch", "-q", "-c", "other")
repo.write("c.txt", { "theirs" })
repo.git("commit", "-q", "-am", "theirs")
repo.git("switch", "-q", "main")
repo.write("c.txt", { "ours" })
repo.git("commit", "-q", "-am", "ours")
vim.system({ "git", "merge", "-q", "other" }, { cwd = repo.dir }):wait()
child = start(repo.dir)
in_panel(child, "c.txt", "s")
note(child, "has a conflict", "staging a conflict")
h.check(repo.git("ls-files", "--unmerged") ~= "", "the conflict was staged")
repo.write("c.txt", { "both" })
in_panel(child, "c.txt", "s")
note(child, "^Staged c.txt", "staging what was resolved")
child.stop()

-- 5. The hunk that is discarded is the one the question was about.
local rows = {}
for i = 1, 40 do
	rows[i] = i % 10 == 0 and "end" or "same"
end
repo = h.repository({ ["h.txt"] = rows })
local two = vim.deepcopy(rows)
table.insert(two, 5, "dbg")
table.insert(two, 26, "dbg")
repo.write("h.txt", two)
child = start(repo.dir, { "h.txt" })
child.lua([[
	local path = ...
	vim.api.nvim_win_set_cursor(0, { 5, 0 })
	before_answer = function()
		local lines = vim.fn.readfile(path)
		table.remove(lines, 5)
		vim.fn.writefile(lines, path)
	end
	require("dwpvim.git.hunks").discard()
]], repo.dir .. "/h.txt")
note(child, "^No hunk under the cursor$", "a file that changes while the question is open")
local left = read(repo.dir .. "/h.txt")
h.eq(vim.iter(left):filter(function(line) return line == "dbg" end):totable(), { "dbg" }, "the other hunk")
child.stop()
repo.write("h.txt", rows)
child = start(repo.dir, { "h.txt" })
local gone = vim.deepcopy(rows)
table.remove(gone, 10)
repo.write("h.txt", gone)
child.lua('vim.api.nvim_win_set_cursor(0, { 9, 0 }) require("dwpvim.git.hunks").discard()')
note(child, "changed on disk", "a deletion the buffer does not show")
h.eq(#read(repo.dir .. "/h.txt"), 39, "the lines after that")
child.stop()

-- The name of a file does not decide whether its hunks can be staged: accents in
-- two pieces, as macOS may keep them, and what git quotes.
for _, name in ipairs({ "cafe\204\129.txt", 'a "b" c.txt', "sub dir/x.txt" }) do
	repo = h.repository({ [name] = { "one" } })
	repo.write(name, { "two" })
	child = start(repo.dir, { name })
	child.lua('require("dwpvim.git.hunks").stage()')
	note(child, "^Staged the hunk", "staging a hunk of " .. name)
	child.stop()
end

-- 6. The explorer: a replaced file that is open, a folder that cannot be read.
dir = vim.uv.fs_realpath(h.scratch())
vim.fn.writefile({ "a" }, dir .. "/a.txt")
vim.fn.writefile({ "b" }, dir .. "/b.txt")
child = start(dir, { "b.txt" })
child.lua([[
	vim.cmd.edit("a.txt")
	vim.ui.input = function(_, done) done("b.txt") end
	vim.bo[vim.fn.bufnr("b.txt")].modified = true
	require("dwpvim.explorer.actions").rename(..., function() end)
]], dir .. "/a.txt")
note(child, "unsaved changes", "replacing a file with unsaved changes")
h.check(there(dir .. "/a.txt"), "the rename went on over unsaved changes")
child.lua([[
	vim.bo[vim.fn.bufnr("b.txt")].modified = false
	require("dwpvim.explorer.actions").rename(..., function() end)
	vim.cmd("silent write!")
]], dir .. "/a.txt")
h.check(not there(dir .. "/a.txt"), "a save brought the old file back")
h.eq(read(dir .. "/b.txt"), { "a" }, "the replaced file")
-- A new file that was never written has nothing on disk and text to lose.
child.lua([[
	vim.cmd.edit("new.txt")
	vim.api.nvim_buf_set_lines(0, 0, -1, false, { "typed" })
	vim.ui.input = function(_, done) done("new.txt") end
	require("dwpvim.explorer.actions").rename(..., function() end)
]], dir .. "/b.txt")
note(child, "unsaved changes", "renaming to a file that is not written yet")
h.eq(child.lua('return vim.fn.getbufline("new.txt", 1, "$")'), { "typed" }, "its text")
child.lua('vim.cmd("edit! b.txt | bwipeout! new.txt")')
for path, text in pairs({ ["src/p/secret/x"] = "x", ["dst/p/keep"] = "keep" }) do
	vim.fn.mkdir(vim.fs.dirname(dir .. "/" .. path), "p")
	vim.fn.writefile({ text }, dir .. "/" .. path)
end
vim.uv.fs_chmod(dir .. "/src/p/secret", 0)
if vim.uv.fs_scandir(dir .. "/src/p/secret") then
	print("skipped: this user reads every folder")
else
	child.lua([[
		local actions, dir = require("dwpvim.explorer.actions"), ...
		actions.take(dir .. "/src/p", false)
		actions.paste(dir .. "/dst", function() end)
	]], dir)
	note(child, "^Could not paste", "copying a folder that cannot be read")
	h.eq(read(dir .. "/dst/p/keep"), { "keep" }, "what the copy would have replaced")
end
vim.uv.fs_chmod(dir .. "/src/p/secret", 448)

-- 7. A terminal does not end without a question.
child.lua('vim.cmd("terminal sh") vim.cmd("edit b.txt") require("dwpvim.buffers").others()')
note(child, "^Terminals, still open", "SPC b o with a terminal")
h.eq(child.lua('return #vim.fn.getbufinfo({ buflisted = 1 })'), 2, "the buffers after SPC b o")
-- And a buffer that cannot change says so.
child.lua('vim.bo.modifiable = false require("dwpvim.edit").toggle_comment(1, 1)')
note(child, "cannot be changed", "a comment in a fixed buffer")
child.stop()

-- 8. A commit that a hook refuses while the editor leaves keeps its message.
repo = h.repository({ ["a.txt"] = { "one" } })
local hook = repo.dir .. "/.git/hooks/pre-commit"
vim.fn.mkdir(vim.fs.dirname(hook), "p")
vim.fn.writefile({ "#!/bin/sh", "exit 1" }, hook)
vim.uv.fs_chmod(hook, 493)
repo.write("a.txt", { "two" })
repo.git("add", "a.txt")
local state = { env = { XDG_STATE_HOME = h.scratch() } }
local OPEN = 'vim.fn.bufname() == "dwpvim://commit"'
child = start(repo.dir, { "a.txt" }, state)
child.lua('require("dwpvim.git.commit").open()')
child.wait(OPEN, 8000)
h.check(child.exits('vim.api.nvim_buf_set_lines(0, 0, 1, false, { "a message" }) vim.cmd("wqa")'), ":wqa does not leave")
child = start(repo.dir, { "a.txt" }, state)
child.lua('require("dwpvim.git.commit").open()')
child.wait(OPEN, 8000)
h.eq(child.lua("return vim.fn.getline(1)"), "a message", "the message after a refused :wqa")
child.stop()
-- Also when the editor leaves while the hook runs; and the hook gets git as it
-- is in a terminal.
child = start(repo.dir, { "a.txt" }, state)
vim.fn.writefile({ "#!/bin/sh", ("env > '%s/hook'"):format(dir), "sleep 1", "exit 1" }, hook)
child.lua('require("dwpvim.git.commit").open()')
child.wait(OPEN, 8000)
child.lua('vim.api.nvim_buf_set_lines(0, 0, 1, false, { "another message" }) vim.cmd("wq")')
h.wait(function() return there(dir .. "/hook") end, 8000)
child.exits('vim.cmd("qa!")')
h.check(not table.concat(read(dir .. "/hook") or { "GIT_LITERAL_PATHSPECS" }, "\n"):find("GIT_LITERAL_PATHSPECS", 1, true), "the hook gets literal path names")
child = start(repo.dir, { "a.txt" }, state)
child.lua('require("dwpvim.git.commit").open()')
child.wait(OPEN, 8000)
h.eq(child.lua("return vim.fn.getline(1)"), "another message", "the message after leaving during the hook")
child.stop()
-- An amend replaces the commit it was opened on.
vim.fn.delete(hook)
child = start(repo.dir, { "a.txt" })
child.lua('require("dwpvim.git.commit").open(true)')
child.wait(OPEN, 8000)
repo.git("commit", "-q", "-m", "from elsewhere")
child.lua('vim.api.nvim_buf_set_lines(0, 0, 1, false, { "amended" }) vim.cmd("wq")')
note(child, "nothing was amended", "an amend after another commit")
h.eq(vim.trim(repo.git("log", "-1", "--format=%s")), "from elsewhere", "the last commit")
-- What was typed for the other commit is not offered for this one.
child.lua('require("dwpvim.git.commit").open(true)')
child.wait(OPEN, 8000)
h.eq(child.lua("return vim.fn.getline(1)"), "from elsewhere", "the message of an amend after that")
child.lua('vim.cmd("quit!")')
child.wait('vim.fn.bufnr("dwpvim://commit") == -1')
-- A message can be thrown away, and one that was committed does not return.
local function reopened(lines, close)
	repo.write("a.txt", { tostring(vim.uv.hrtime()) })
	repo.git("add", "a.txt")
	child.lua('require("dwpvim.git.commit").open()')
	child.wait(OPEN, 8000)
	child.lua('vim.cmd("stopinsert") vim.api.nvim_buf_set_lines(0, 0, vim.fn.search("^# ---", "nw") - 1, false, ...)', lines)
	close()
	child.wait('vim.fn.bufnr("dwpvim://commit") == -1')
	child.lua('require("dwpvim.git.commit").open()')
	child.wait(OPEN, 8000)
	local first = child.lua("return vim.fn.getline(1)")
	child.lua('vim.cmd("quit!")')
	child.wait('vim.fn.bufnr("dwpvim://commit") == -1')
	return first
end
local function leave()
	child.lua('vim.cmd("quit!")')
end
h.eq(reopened({ "half a message" }, leave), "half a message", "a message that was left")
h.eq(reopened({ "" }, leave), "", "a message that was emptied")
h.eq(reopened({ "done  ", "", "", "the body" }, function()
	leave()
	child.wait('vim.fn.bufnr("dwpvim://commit") == -1')
	repo.git("commit", "-q", "-m", "done\n\nthe body")
	repo.write("a.txt", { "again" })
	repo.git("add", "a.txt")
end), "", "a message that is in the last commit")

-- 9. A branch that follows a local one is pushed to the remote.
local bare = h.scratch()
vim.system({ "git", "init", "-q", "--bare", bare }):wait()
repo.git("remote", "add", "origin", bare)
repo.git("checkout", "-q", "--track", "-b", "feat", "main")
child.lua('require("dwpvim.git.remote").push()')
note(child, "^Pushed feat to origin", "pushing a branch with a local upstream")
child.stop()

-- 10. A link has no signs of its own, and no state directory is no error.
repo = h.repository({ ["real.md"] = { "one", "two" } })
vim.uv.fs_symlink("real.md", repo.dir .. "/link.md")
repo.git("add", "-A")
repo.git("commit", "-q", "-m", "a link")
local blocked = h.scratch() .. "/file"
vim.fn.writefile({}, blocked)
child = start(repo.dir, { "link.md" }, { env = { XDG_STATE_HOME = blocked } })
child.lua("_G.read = false; require('dwpvim.git.signs').update(0, function() read = true end)")
child.wait("read", 8000)
h.eq(child.lua([[
	local space = vim.api.nvim_get_namespaces().dwpvim_signs
	return space and #vim.api.nvim_buf_get_extmarks(0, space, 0, -1, {}) or 0
]]), 0, "signs on a link")
vim.wait(1500)
h.check(not child.messages():find("E739", 1, true), "the recent files report a state directory they cannot write")
child.stop()

h.done()
