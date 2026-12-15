-- Git status: the parser over real repositories, the marks of the explorer,
-- the change signs and the jumps between hunks, the branch of the status
-- line, changes made outside the editor, and the quiet outside a repository.

local h = dofile("tests/smoke/harness.lua")

h.check(pcall(require, "dwpvim.git.status"), "the git status module is missing")
if not package.loaded["dwpvim.git.status"] then
	h.done()
end
local status = require("dwpvim.git.status")

-- 1. The parser.
local function brief(entry)
	if not entry then
		return nil
	end
	local states = {}
	for _, name in ipairs({ "staged", "unstaged", "untracked", "conflict" }) do
		if entry[name] then
			states[#states + 1] = name
		end
	end
	return entry.index .. entry.worktree .. " " .. table.concat(states, ",") .. (entry.from and " from " .. entry.from or "")
end
local ODD = "with space/ñandú → 1.txt"
local numbers = {}
for i = 1, 30 do
	numbers[i] = "line " .. i
end
local repo = h.repository({
	["both.txt"] = { "a" }, ["changed.txt"] = numbers, ["gone.txt"] = { "a" }, ["old name.txt"] = numbers,
	["same.txt"] = { "a" }, ["staged gone.txt"] = { "b" }, ["staged.txt"] = { "a" }, [ODD] = { "a" },
	["src/deep/inner.txt"] = { "a" }, ["*.txt"] = { "a star" },
})
repo.write("both.txt", { "b" })
repo.git("add", "both.txt")
repo.write("both.txt", { "c" })
repo.write("staged.txt", { "b" })
repo.git("add", "staged.txt")
repo.git("mv", "old name.txt", "new name.txt")
repo.git("rm", "-q", "staged gone.txt")
vim.fn.delete(repo.dir .. "/gone.txt")
repo.write(ODD, { "b" })
repo.write("fresh/one.txt", { "a" })
repo.write("added.txt", { "a" })
repo.git("add", "added.txt")
repo.write("src/deep/inner.txt", { "b" })
local changed = vim.deepcopy(numbers)
changed[2] = "line two"
table.remove(changed, 10)
table.insert(changed, 20, "a new line")
changed[#changed] = "the last"
changed[#changed + 1] = "and one more"
repo.write("changed.txt", changed)

local read = nil
status.read(repo.dir, function(files, branch)
	read = { files = files, branch = branch }
end)
h.check(h.wait(function()
	return read ~= nil
end, 10000), "git status did not answer")
read = read or { files = {} }
h.eq(read.branch, "main", "the branch")
local briefs = {}
for path, entry in pairs(read.files) do
	briefs[path] = brief(entry)
end
h.eq(briefs, {
	["added.txt"] = "A  staged",
	["both.txt"] = "MM staged,unstaged",
	["changed.txt"] = " M unstaged",
	["fresh/one.txt"] = "?? untracked",
	["gone.txt"] = " D unstaged",
	["new name.txt"] = "R  staged from old name.txt",
	["src/deep/inner.txt"] = " M unstaged",
	["staged gone.txt"] = "D  staged",
	["staged.txt"] = "M  staged",
	[ODD] = " M unstaged",
}, "the changed files")
for header, want in pairs({
	["## main"] = "main", ["## a/b...origin/a/b [ahead 1, behind 2]"] = "a/b", ["## No commits yet on new"] = "new",
}) do
	h.eq(select(2, status.parse(header .. "\0")), want, "the branch of " .. header)
end
h.eq(select(2, status.parse("## HEAD (no branch)\0")), nil, "the branch of a detached head")
for _, code in ipairs({ "UU", "AA", "DU" }) do
	h.eq(brief(status.parse(code .. " a.txt\0")["a.txt"]), code .. " unstaged,conflict", "a conflict")
end
h.eq(status.parse(""), {}, "nothing changed")

-- 2. The marks of the explorer.
local child = h.child({ cwd = repo.dir, args = { "changed.txt" } })
local READY = 'package.loaded["dwpvim.git"] ~= nil and require("dwpvim.git").current ~= nil'
h.check(child.wait(READY, 10000), "the editor did not read the repository")
local function row_of(name)
	return ([[(function()
		local buf = vim.fn.bufnr("dwpvim://explorer")
		for i, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
			if vim.endswith(line, %q) then
				for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, -1, { i - 1, 0 }, { i - 1, -1 }, { details = true })) do
					local group = mark[4].hl_group
					if type(group) == "string" and group:find("^ExplorerMark") then
						return line:sub(mark[3] + 1, mark[4].end_col) .. " " .. group:sub(13)
					end
				end
				return ""
			end
		end
	end)()]]):format(" " .. name)
end
local function marked(name, want)
	child.wait(("%s == %q"):format(row_of(name), want), 5000)
	h.eq(child.lua("return " .. row_of(name)), want, "the mark of " .. name)
end
marked("changed.txt", "M Changed")
marked("both.txt", "M Changed")
marked("staged.txt", "M Staged")
marked("added.txt", "A Staged")
marked("new name.txt", "R Staged")
marked("same.txt", "")
marked("src", "* Changed")
marked("fresh", "* Changed")
marked("with space", "* Changed")

-- 3. The branch.
h.eq(child.lua('return require("dwpvim.statusline").state.branch'), "main", "the branch of the status line")
h.check(child.screen()[39]:find("main", 1, true) ~= nil, "the status line on screen: %s", child.screen()[39])

-- 4. The signs: changed, removed and added lines.
local SIGNS = [[(function()
	local out = {}
	local space = vim.api.nvim_get_namespaces().dwpvim_signs
	for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(0, space, 0, -1, { details = true })) do
		out[#out + 1] = (mark[2] + 1) .. vim.trim(mark[4].sign_text) .. mark[4].sign_hl_group:sub(8)
	end
	return out
end)()]]
local function signs(want, label)
	child.wait(("vim.deep_equal(%s, %s)"):format(SIGNS, vim.inspect(want, { newline = " ", indent = "" })), 5000)
	h.eq(child.lua("return " .. SIGNS), want, label)
end
signs({ "2~Change", "9_Delete", "20+Add", "30~Change", "31+Add" }, "the signs of changed.txt")

-- The jumps, with a count, and after an edit that was not saved.
local function line()
	return child.lua("return vim.api.nvim_win_get_cursor(0)[1]")
end
child.keys("gg]c")
h.eq(line(), 2, "]c from the top")
child.keys("2]c")
h.eq(line(), 20, "2]c")
child.keys("]c]c")
h.eq(line(), 30, "]c stays at the last hunk")
h.check(child.messages():find("No hunk below", 1, true) ~= nil, "no message below the last hunk")
child.keys("[c")
h.eq(line(), 20, "[c")
child.keys("ggOnew<Esc>gg]c")
h.eq(line(), 3, "]c after an unsaved edit")
child.keys("ggdd")

-- A save refreshes the signs and the marks; `git add` in another terminal
-- does too, through the watcher.
child.lua([[vim.api.nvim_buf_set_lines(0, 0, -1, false, ...) vim.cmd("silent write")]], numbers)
signs({}, "the signs after the change was taken back")
marked("changed.txt", "")
child.lua('vim.fn.setline(5, "five") vim.cmd("silent write")')
signs({ "5~Change" }, "the signs after a save")
marked("changed.txt", "M Changed")
repo.git("add", "changed.txt")
signs({}, "the signs after git add outside")
marked("changed.txt", "M Staged")
repo.write("same.txt", { "changed outside" })
marked("same.txt", "M Changed")
repo.git("checkout", "-q", "-b", "other")
h.check(child.wait('require("dwpvim.statusline").state.branch == "other"', 5000), "a switch of the branch outside")
repo.git("stash", "-q")
repo.git("checkout", "-q", "--detach")
local id = vim.trim(repo.git("rev-parse", "--short", "HEAD"))
h.check(child.wait(('require("dwpvim.statusline").state.branch == %q'):format(id), 5000), "a detached head")

-- A file git does not track, and one whose name is a pattern.
child.lua('vim.cmd("edit fresh/one.txt")')
signs({}, "the signs of an untracked file")
repo.write("*.txt", { "another star" })
child.lua([[vim.cmd("edit " .. vim.fn.fnameescape("*.txt"))]])
signs({ "1~Change" }, "the signs of a file named *.txt")
h.eq(child.messages():find("E%d+:"), nil, "an error message: " .. child.messages())
child.stop()

-- 5. The setting turns the signs off and keeps the marks.
child = h.child({ cwd = repo.dir, args = { "*.txt" }, project = { git = { signs = false } } })
child.wait(READY, 10000)
marked("*.txt", "M Changed")
child.wait("false", 200)
h.eq(child.lua("return " .. SIGNS), {}, "the signs turned off by the setting")
child.stop()

-- 6. Outside a repository, and without git, nothing is marked or said.
local outside = h.scratch()
vim.fn.writefile({ "a" }, outside .. "/a.txt")
for _, case in ipairs({ { vim.empty_dict(), "outside a repository" }, { { PATH = h.scratch() }, "without git" } }) do
	child = h.child({ cwd = outside, args = { "a.txt" }, env = case[1] })
	child.wait('package.loaded["dwpvim.git"] ~= nil')
	child.wait("false", 300)
	h.eq(child.lua('return require("dwpvim.git").current == nil'), true, "a repository " .. case[2])
	h.eq(child.lua("return " .. SIGNS), {}, "signs " .. case[2])
	child.lua('vim.cmd("silent write")')
	child.wait("false", 200)
	h.eq(child.messages(), "", "messages " .. case[2])
	child.stop()
end

-- 7. A file of a repository while the working directory is in none.
child = h.child({ cwd = outside, args = { repo.dir .. "/*.txt" } })
h.check(child.wait(READY, 10000), "the repository of the file was not found")
h.eq(child.lua('return require("dwpvim.git").current.root'), repo.dir, "the repository of the file")
signs({ "1~Change" }, "the signs of a file elsewhere")
child.stop()

h.done()
