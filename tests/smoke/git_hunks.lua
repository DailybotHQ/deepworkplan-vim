-- Git hunks: one change staged or discarded exactly, from the buffer and from
-- the review diff, and every case in which nothing may change.

local h = dofile("tests/smoke/harness.lua")

h.check(pcall(require, "dwpvim.git.hunks"), "the hunks module is missing")
if not package.loaded["dwpvim.git.hunks"] then
	h.done()
end

local function numbered(changes, count)
	local out = {}
	for i = 1, count or 40 do
		local change = changes and changes[i]
		if change == nil then
			out[#out + 1] = "line " .. i
		elseif type(change) == "table" then
			vim.list_extend(out, change)
		end -- false removes the line
	end
	return out
end

-- 1. Cutting a diff: the ranges of a change, a deletion, an addition.
local hunks = require("dwpvim.git.hunks")
local parsed = hunks.parse(table.concat({
	"diff --git a/f b/f", "old mode 100644", "new mode 100755", "index 1..2", "--- a/f", "+++ b/f",
	"@@ -1,4 +1,4 @@ context", "-a", "+A", " b", "-c", " d", "+e", "@@ -9 +8,0 @@", "-i", "\\ No newline at end of file", "",
}, "\n"))
h.eq(parsed.header, "diff --git a/f b/f\nindex 1..2\n--- a/f\n+++ b/f\n", "the header without the mode")
h.eq(#parsed.hunks, 2, "the hunks")
h.eq(vim.tbl_map(function(change)
	return { change.old, change.new }
end, parsed.hunks[1].changes), {
	{ { 1, 1 }, { 1, 1 } }, { { 3, 1 }, { 2, 0 } }, { { 4, 0 }, { 4, 1 } },
}, "the changes of the first hunk")
h.eq(parsed.hunks[2].changes[1].new, { 8, 0 }, "a hunk without new lines")
h.eq(parsed.hunks[2].text, "@@ -9 +8,0 @@\n-i\n\\ No newline at end of file\n", "the text of a hunk")

-- 2. Three hunks in a real file.
local repo = h.repository({
	["a.txt"] = numbered(), ["near.txt"] = numbered(), ["cut.txt"] = numbered(), ["*.txt"] = numbered(),
	["end.txt"] = { "one", "two" }, ["dos.txt"] = { "one\r", "two\r", "three\r" },
})
local three = { [5] = { "line FIVE" }, [20] = { "line 20", "added" }, [35] = false }
repo.write("a.txt", numbered(three))
local child = h.child({ cwd = repo.dir, args = { "a.txt" } })
child.lua([[
	_G.notes, _G.asked, _G.pick = {}, {}, 1
	vim.notify = function(message) notes[#notes + 1] = message end
	vim.ui.select = function(items, opts, done)
		asked[#asked + 1] = opts.prompt
		done(items[pick])
	end
]])
local function index(path)
	return vim.split((repo.git("show", ":0:" .. path):gsub("\n$", "")), "\n")
end
-- Press a chord on a line and wait for the message it ends with.
local function press(chord, line, want, label)
	child.wait("not vim.bo.modified")
	child.lua("notes = {} vim.api.nvim_win_set_cursor(0, { ..., 0 })", line)
	child.keys(chord)
	child.wait("#notes > 0", 5000)
	h.eq(child.lua("return notes"), { want }, label)
end
local STAGE, DISCARD = "<Space>ghs", "<Space>ghr"

press(STAGE, 21, "Staged the hunk in a.txt", "staging the middle hunk")
h.eq(index("a.txt"), numbered({ [20] = three[20] }), "the index holds the middle hunk and nothing else")
h.eq(repo.read("a.txt"), numbered(three), "the working file after staging")

press(STAGE, 10, "No hunk under the cursor", "a line without a hunk")
press(STAGE, 21, "No hunk under the cursor", "a hunk that is staged already")

-- Discard asks; Keep changes nothing.
child.lua("asked, notes = {}, {}")
child.lua("vim.api.nvim_win_set_cursor(0, { 5, 0 })")
child.keys(DISCARD)
h.check(child.wait("#asked == 1", 5000), "no question before a discard")
h.eq(child.lua("return asked"), { "Discard the hunk at line 5 of a.txt?" }, "the question")
child.wait("false", 150)
h.eq(repo.read("a.txt"), numbered(three), "the working file after Keep")
child.lua("pick = 2")
press(DISCARD, 5, "Discarded the hunk in a.txt", "discarding the first hunk")
h.eq(repo.read("a.txt"), numbered({ [20] = three[20], [35] = false }), "the working file after the discard")
h.check(child.wait('vim.fn.getline(5) == "line 5"', 5000), "the buffer still shows the discarded hunk")
h.eq(index("a.txt"), numbered({ [20] = three[20] }), "the index after the discard")

-- A pure deletion: its sign is on the line above it.
press(STAGE, 35, "Staged the hunk in a.txt", "staging a deletion")
h.eq(index("a.txt"), numbered({ [20] = three[20], [35] = false }), "the index without the deleted line")

-- 3. Neighbors. With four lines between them less context parts them; with
-- one line between them they cannot be parted, and nothing changes.
repo.write("near.txt", numbered({ [10] = { "TEN" }, [15] = { "FIFTEEN" }, [30] = { "THIRTY" }, [32] = { "THIRTY-TWO" } }))
child.lua('vim.cmd("edit near.txt")')
press(STAGE, 10, "Staged the hunk in near.txt", "a hunk four lines from the next")
h.eq(index("near.txt"), numbered({ [10] = { "TEN" } }), "the index holds only that one")
local before = repo.git("diff", "--cached") .. repo.git("diff")
local cannot = "This hunk cannot be separated from the next one: nothing was changed"
press(STAGE, 30, cannot, "staging a hunk one line from the next")
press(DISCARD, 32, cannot, "discarding a hunk one line from the previous")
h.eq(repo.git("diff", "--cached") .. repo.git("diff"), before, "the repository after both")

-- 4. Other shapes: a deletion of the first line, a file whose name is a
-- pattern, a last line without a newline, CRLF.
repo.write("cut.txt", numbered({ [1] = false }))
child.lua('vim.cmd("edit cut.txt")')
press(STAGE, 1, "Staged the hunk in cut.txt", "staging a deletion above the first line")
h.eq(index("cut.txt"), numbered({ [1] = false }), "the index without the first line")
repo.write("*.txt", numbered({ [3] = { "THREE" } }))
repo.write("cut.txt", numbered({ [1] = false, [3] = { "THREE" } }))
child.lua([[vim.cmd("edit " .. vim.fn.fnameescape("*.txt"))]])
press(DISCARD, 3, "Discarded the hunk in *.txt", "a file named *.txt")
h.eq(repo.read("*.txt"), numbered(), "the file named *.txt")
h.eq(repo.read("cut.txt"), numbered({ [1] = false, [3] = { "THREE" } }), "another file after that")
vim.fn.writefile({ "one", "2" }, repo.dir .. "/end.txt", "b")
child.lua('vim.cmd("edit end.txt")')
press(STAGE, 2, "Staged the hunk in end.txt", "a last line without a newline")
h.eq(repo.git("show", ":0:end.txt"), "one\n2", "the index without a last newline")
repo.write("dos.txt", { "one\r", "TWO\r", "three\r" })
child.lua('vim.cmd("edit dos.txt")')
h.eq(child.lua("return vim.bo.fileformat"), "dos", "the format of the fixture")
press(STAGE, 2, "Staged the hunk in dos.txt", "a file with CRLF")
h.eq(index("dos.txt"), { "one\r", "TWO\r", "three\r" }, "the index of a file with CRLF")

-- 5. A new file: staged whole, never discarded here.
repo.write("new.txt", { "a", "b" })
child.lua('vim.cmd("edit new.txt")')
press(DISCARD, 1, "Git has no copy of new.txt: discard the file in the review panel", "discarding in a new file")
h.eq(repo.git("status", "--porcelain", "--", "new.txt"), "?? new.txt\n", "a new file after that")
press(STAGE, 1, "Staged new.txt, a new file", "staging a new file")
h.eq(index("new.txt"), { "a", "b" }, "the index of a new file")

-- 6. What is refused: unsaved changes, a buffer older than its file, a
-- failure of git, no repository.
repo.write("a.txt", numbered({ [20] = three[20], [35] = false, [8] = { "EIGHT" } }))
child.lua('vim.cmd("edit a.txt") vim.fn.setline(1, "typed") notes = {}')
child.keys(STAGE)
child.keys(DISCARD)
local unsaved = "The file has unsaved changes: save or undo them first"
h.eq(child.lua("return notes"), { unsaved, unsaved }, "a buffer with unsaved changes")
child.lua('vim.cmd("edit!") vim.o.autoread = false')
repo.write("a.txt", numbered({ [20] = three[20], [35] = false, [8] = { "another eight" } }))
before = repo.git("diff", "--cached") .. repo.git("diff")
press(STAGE, 8, "The file changed on disk: read it again first (:edit)", "a buffer older than its file")
child.lua('vim.cmd("edit!")')
repo.write(".git/index.lock", {})
child.lua("notes = {} vim.api.nvim_win_set_cursor(0, { 8, 0 })")
child.keys(STAGE)
h.check(child.wait("#notes > 0", 5000), "no message when git fails")
local failure = child.lua("return notes[1]")
h.check(
	failure:find("^Could not stage the hunk in a.txt: ") ~= nil and failure:find("index.lock", 1, true) ~= nil,
	"the message of git: %s",
	failure
)
vim.fn.delete(repo.dir .. "/.git/index.lock")
h.eq(repo.git("diff", "--cached") .. repo.git("diff"), before, "the repository after what was refused")

-- 7. In the review diff, on either side, and back out of the index.
repo.git("reset", "-q", "--hard")
repo.write("a.txt", numbered(three))
child.lua('vim.cmd("enew") require("dwpvim.git.review").open(true)')
h.check(child.wait('vim.fn.bufname() == "dwpvim://b/a.txt"', 5000), "no review diff")
press(STAGE, 5, "Staged the hunk in a.txt", "staging in the diff")
h.eq(index("a.txt"), numbered({ [5] = three[5] }), "the index after staging in the diff")
h.check(child.wait('vim.fn.getbufline("dwpvim://a/a.txt", 5)[1] == "line FIVE"', 5000), "the diff did not follow")
child.lua('vim.api.nvim_set_current_win(vim.fn.win_findbuf(vim.fn.bufnr("dwpvim://a/a.txt"))[1])')
press(DISCARD, 35, "Discarded the hunk in a.txt", "discarding on the left side of the diff")
h.eq(repo.read("a.txt"), numbered({ [5] = three[5], [20] = three[20] }), "the working file after that")
child.lua([[
	local now = require("dwpvim.git").current.files["a.txt"]
	require("dwpvim.git.diff").show(now, true, { root = require("dwpvim.git").current.root })
]])
h.check(child.wait('vim.fn.getbufline("dwpvim://a/a.txt", 5)[1] == "line 5"', 5000), "no diff of the staged file")
child.lua('vim.api.nvim_set_current_win(vim.fn.win_findbuf(vim.fn.bufnr("dwpvim://b/a.txt"))[1])')
press(DISCARD, 5, "The hunk is staged: unstage it first", "discarding a staged hunk")
press(STAGE, 5, "Unstaged the hunk in a.txt", "the chord on a staged hunk")
h.eq(repo.git("diff", "--cached"), "", "the index after that")
h.eq(repo.read("a.txt"), numbered({ [5] = three[5], [20] = three[20] }), "the working file after that")
h.eq(child.messages():find("E%d+:"), nil, "an error message: " .. child.messages())
child.stop()

local outside = h.scratch()
vim.fn.writefile({ "a" }, outside .. "/a.txt")
child = h.child({ cwd = outside, args = { "a.txt" } })
child.lua("_G.notes = {} vim.notify = function(message) notes[#notes + 1] = message end")
press(STAGE, 1, "Not in a git repository", "staging outside a repository")
child.stop()

h.done()
