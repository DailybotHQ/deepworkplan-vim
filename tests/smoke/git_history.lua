-- Git history: commit and amend from a buffer, the log, the blame of a line,
-- pull and push. Nothing here reaches a network: the remote is a repository in
-- a scratch directory, and the arguments are read through a recording runner.

local h = dofile("tests/smoke/harness.lua")

for _, name in ipairs({ "commit", "log", "blame", "remote" }) do
	if not vim.uv.fs_stat("lua/dwpvim/git/" .. name .. ".lua") then
		h.check(false, "the module git/%s.lua is missing", name)
		h.done()
	end
end

local repo = h.repository({ ["a.txt"] = { "one", "two", "three" }, ["b.txt"] = { "b" } })
local function log(format)
	return vim.trim(repo.git("log", "--format=" .. (format or "%s")))
end
local child
local function start(args, dir)
	child = h.child({ cwd = dir or repo.dir, args = args })
	child.lua("_G.notes = {} vim.notify = function(message) notes[#notes + 1] = message end")
end
local function note(pattern, label)
	local found = child.wait(("vim.iter(notes):any(function(note) return note:find(%q) ~= nil end)"):format(pattern), 8000)
	h.check(found, "%s: %s", label, vim.inspect(child.lua("return notes")))
	child.lua("notes = {}")
end
local NORMAL = 'vim.api.nvim_get_mode().mode == "n"'
local IN_COMMIT = 'vim.fn.bufname() == "dwpvim://commit"'
local CLOSED = 'vim.fn.bufnr("dwpvim://commit") == -1'
start({ "a.txt" })

-- 1. Commit. Nothing staged: nothing opens.
child.keys("<Space>gc")
note("^Nothing is staged$", "SPC g c with nothing staged")
h.check(child.lua("return " .. CLOSED), "a commit buffer with nothing staged")

repo.write("a.txt", { "one", "TWO", "three" })
repo.git("add", "a.txt")
repo.write("b.txt", { "not staged" })
child.type("<Space>gc")
h.check(child.wait(IN_COMMIT .. ' and vim.api.nvim_get_mode().mode == "i"', 8000), "SPC g c does not wait for the message")
local shown = child.lua("return vim.api.nvim_buf_get_lines(0, 0, -1, false)")
h.eq(vim.list_slice(shown, #shown - 2), { "# Branch: main", "# Staged:", "#   M a.txt" }, "the end of the commit buffer")

-- Closed without a message, nothing happens; written without one neither.
child.type("<Esc>")
child.wait(NORMAL)
child.lua('vim.cmd("quit")')
note("^Nothing was committed$", "closing the buffer without a message")
h.eq(log(), "the first commit", "the log after that")
child.keys("<Space>gc")
child.wait(IN_COMMIT, 8000)
child.type("<Esc>")
child.wait(NORMAL)
child.lua('vim.cmd("wq")')
note("^Nothing was committed$", "writing the buffer without a message")
h.eq(log(), "the first commit", "the log after an empty message")

-- A message that was typed and not written is kept.
child.type("<Space>gc")
child.wait(IN_COMMIT .. ' and vim.api.nvim_get_mode().mode == "i"', 8000)
child.type("Change two<CR><CR># a heading<CR>- ñandú<Esc>")
child.wait(NORMAL)
child.lua('vim.cmd("quit!")')
note("It is kept for the next time", "a message that was not written")
h.eq(log(), "the first commit", "the log after :q!")
child.type("<Space>gc")
h.check(child.wait(IN_COMMIT .. ' and vim.fn.getline(1) == "Change two"', 8000), "the message did not come back")
child.lua('vim.cmd("wq")')
note("^Committed %x+ Change two$", "the commit")
h.eq(log("%B"):gsub("\n+the first commit$", ""), "Change two\n\n# a heading\n- ñandú", "the message of the commit")
h.eq(vim.trim(repo.git("show", "--format=", "--name-only", "HEAD")), "a.txt", "the files of the commit")
h.eq(repo.git("status", "--porcelain"), " M b.txt\n", "what was not staged after the commit")
h.check(child.wait(CLOSED), "the commit buffer stays")
h.eq(child.lua("return vim.fn.bufname()"), "a.txt", "the window after the commit")
child.type("<Space>gc")
note("^Nothing is staged$", "SPC g c after the commit")

-- Amend: the message is there, and :x takes it as it is.
repo.git("add", "b.txt")
child.keys("<Space>gC")
h.check(child.wait(IN_COMMIT .. ' and vim.fn.getline(1) == "Change two"', 8000), "SPC g C without the last message")
-- Save all and quit is about files: it neither amends nor quits here.
local untouched = repo.git("rev-parse", "HEAD")
child.lua('vim.cmd("wincmd p")')
child.keys("<Space>qw")
note("^A commit message is open", "SPC q w with a commit buffer")
h.eq(repo.git("rev-parse", "HEAD"), untouched, "the last commit after SPC q w")
h.check(child.lua("return " .. IN_COMMIT), "SPC q w does not show the message")
child.lua('vim.cmd("xit")')
note("^Amended %x+ Change two$", "the amend")
h.eq(log(), "Change two\nthe first commit", "the log after the amend")
h.eq(vim.trim(repo.git("show", "--format=", "--name-only", "HEAD")), "a.txt\nb.txt", "the files after the amend")

-- A hook that refuses: its words, and the message for the next time.
vim.fn.writefile({ "#!/bin/sh", "echo 'the hook says no' >&2", "exit 1" }, repo.dir .. "/.git/hooks/pre-commit")
vim.uv.fs_chmod(repo.dir .. "/.git/hooks/pre-commit", 493)
repo.write("b.txt", { "again" })
repo.git("add", "b.txt")
child.type("<Space>gc")
child.wait(IN_COMMIT .. ' and vim.api.nvim_get_mode().mode == "i"', 8000)
child.type("Refused<Esc>")
child.wait(NORMAL)
child.lua('vim.cmd("wq")')
note("^Could not commit %(the message is kept%): the hook says no", "a hook that refuses")
vim.fn.delete(repo.dir .. "/.git/hooks/pre-commit")
child.keys("<Space>gc")
h.check(child.wait(IN_COMMIT .. ' and vim.fn.getline(1) == "Refused"', 8000), "the message after a hook refused")

-- :wqa commits before the editor is gone.
child.lua('vim.fn.setline(1, "On the way out")')
h.check(child.exits('vim.cmd("wqa")'), ":wqa with a commit buffer does not quit")
h.eq(log():match("^[^\n]+"), "On the way out", "the commit of :wqa")

-- 2. The log: newest first, a preview, and a commit in a buffer.
start({ "a.txt" })
child.type("<Space>gl")
local ROWS = [[(function()
	local now = require("dwpvim.picker").current
	return now and vim.tbl_map(function(match) return match.text end, now.matches) or {}
end)()]]
h.check(child.wait("#" .. ROWS .. " == 3", 8000), "the commits of SPC g l: %s", vim.inspect(child.lua("return " .. ROWS)))
h.check((child.lua("return " .. ROWS)[1] or ""):find("^%x+ %d+%-%d+%-%d+ On the way out %(Smoke%)$") ~= nil, "a row of the log")
h.check(child.wait([[vim.iter(vim.api.nvim_list_bufs()):any(function(buf)
	local text = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
	return text:find("b.txt | 2", 1, true) ~= nil
end)]], 5000), "no preview of a commit")
child.type("changetwo<CR>")
h.check(child.wait('vim.fn.bufname():find("^dwpvim://commit/%x+$") ~= nil', 8000), "Enter opens no commit")
local text = table.concat(child.lua("return vim.api.nvim_buf_get_lines(0, 0, -1, false)"), "\n")
h.check(text:find("Change two", 1, true) ~= nil and text:find("\n+TWO\n", 1, true) ~= nil, "the commit in the buffer:\n%s", text)
child.keys("q")
h.check(child.wait('vim.fn.bufname() == "a.txt"'), "q in a commit")

-- 3. The blame, also below unsaved lines, and of a line that is new.
local FLOAT = [[(function()
	return vim.fn.getbufline("dwpvim://blame", 1, "$")
end)()]]
local function blame(line, want, label)
	child.lua("vim.api.nvim_win_set_cursor(0, { ..., 0 })", line)
	child.keys("<Space>gb")
	child.wait("#" .. FLOAT .. " > 0", 5000)
	local lines = child.lua("return " .. FLOAT)
	h.eq((table.concat(lines, "\n"):gsub("%x%x%x%x%x%x%x%x  ", "ID ", 1):gsub("%d+%-%d+%-%d+", "DATE")), want, label)
	child.keys("q")
	child.wait("#" .. FLOAT .. " == 0")
end
blame(1, "ID Smoke  DATE\nthe first commit", "the blame of line 1")
blame(2, "ID Smoke  DATE\nChange two", "the blame of line 2")
child.keys("ggOnew<Esc>")
blame(1, "Not committed yet", "the blame of a new line")
blame(3, "ID Smoke  DATE\nChange two", "the blame below an unsaved line")
child.lua('vim.cmd("edit!")')

-- 4. Push and pull. The arguments first, through a recording runner.
child.lua([[
	_G.calls = {}
	local remote = require("dwpvim.git.remote")
	_G.real = remote.run
	remote.run = function(arguments, opts, done)
		calls[#calls + 1] = table.concat(arguments, " ") .. (opts.detach and "" or " (attached)")
		done({ ok = true, code = 0, out = "", err = "" })
	end
]])
child.keys("<Space>gP")
note("^There is no remote to push to$", "a push without a remote")
h.eq(child.lua("return calls"), {}, "what ran without a remote")
local bare = h.scratch()
vim.system({ "git", "init", "-q", "--bare", "-b", "main", bare }):wait()
repo.git("remote", "add", "origin", bare)
repo.git("config", "push.default", "matching")
child.keys("<Space>gP")
note("^Pushed main to origin$", "a push")
child.keys("<Space>gf")
note("^Pulled main$", "a pull")
h.eq(child.lua("return calls"), {
	"push --set-upstream origin refs/heads/main:refs/heads/main",
	"pull --ff-only --no-rebase",
}, "the arguments of a push and a pull")

-- Then for real, against the repository beside it.
child.lua('require("dwpvim.git.remote").run = real notes = {}')
child.keys("<Space>gP")
note("^Pushed main to origin$", "a real push")
local function head(dir)
	return vim.trim(vim.system({ "git", "rev-parse", "main" }, { cwd = dir }):wait().stdout)
end
h.eq(head(bare), head(repo.dir), "the remote after the push")
h.eq(vim.trim(repo.git("rev-parse", "--abbrev-ref", "main@{upstream}")), "origin/main", "the upstream after the push")
child.keys("<Space>gf")
note("^main is up to date$", "a pull with nothing new")

-- Another clone pushes: a pull brings it, and the buffer shows it.
local other = h.scratch() .. "/clone"
vim.system({ "git", "clone", "-q", bare, other }):wait()
vim.fn.writefile({ "one", "TWO", "from the clone" }, other .. "/a.txt")
vim.system({ "git", "commit", "-q", "-a", "-m", "from the clone" }, { cwd = other }):wait()
vim.system({ "git", "push", "-q" }, { cwd = other }):wait()
child.keys("<Space>gf")
note("^Pulled main$", "a real pull")
h.check(child.wait('vim.fn.getline(3) == "from the clone"', 5000), "the buffer after the pull")

-- Both sides moved: neither command changes anything, each says why.
vim.fn.writefile({ "from the clone" }, other .. "/b.txt")
vim.system({ "git", "commit", "-q", "-a", "-m", "again" }, { cwd = other }):wait()
vim.system({ "git", "push", "-q" }, { cwd = other }):wait()
repo.write("c.txt", { "c" })
repo.git("add", "c.txt")
repo.git("commit", "-q", "-m", "ours")
local mine, theirs = head(repo.dir), head(bare)
child.keys("<Space>gP")
note("^Could not push main: .*rejected", "a push that is behind")
child.keys("<Space>gf")
note("^Could not pull main: .*[Nn]ot possible to fast%-forward", "a pull that would merge")
h.eq({ head(repo.dir), head(bare) }, { mine, theirs }, "both sides after that")

-- An amend of a commit that others have says so.
repo.git("reset", "-q", "--hard", "origin/main")
repo.git("remote", "set-head", "origin", "main") -- a fetch of git 2.48 or newer does it
child.keys("<Space>gC")
child.wait(IN_COMMIT, 8000)
h.check(
	table.concat(child.lua("return vim.api.nvim_buf_get_lines(0, 0, -1, false)"), "\n")
		:find("This replaces the last commit, which is on origin/main already.", 1, true) ~= nil,
	"an amend of a pushed commit has no warning"
)
child.lua('vim.cmd("quit!")')
note("^Nothing was committed$", "an amend that was left")

-- Without a branch there is nothing to push or pull.
repo.git("checkout", "-q", "--detach")
child.keys("<Space>gP")
note("^No branch is checked out$", "a push without a branch")
h.eq(child.messages():find("E%d+:"), nil, "an error message: " .. child.messages())
child.stop()

-- 5. Outside a repository every chord is one message.
local outside = h.scratch()
vim.fn.writefile({ "a" }, outside .. "/a.txt")
start({ "a.txt" }, outside)
for _, chord in ipairs({ "gc", "gC", "gl", "gb", "gf", "gP" }) do
	child.keys("<Space>" .. chord)
	note("^Not in a git repository$", "SPC " .. chord .. " outside a repository")
end
child.stop()

h.done()
