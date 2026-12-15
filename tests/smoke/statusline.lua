-- Status line: every segment from a table of facts, the live line on the
-- screen grid, and no process and no file read while it renders.

local h = dofile("tests/smoke/harness.lua")

local loaded, statusline = pcall(require, "dwpvim.statusline")
h.check(loaded, "the status line module is missing")
if not loaded then
	h.done()
end

-- 1. The render, over given facts. The markup is stripped to compare text.
local function text(view)
	return (statusline.render(view):gsub("%%#%w+#", ""):gsub("%%<", ""):gsub("%%=", "|"):gsub("%%%%", "%%"))
end
h.eq(text({ active = true, mode = "NORMAL", path = "a.lua" }), " NORMAL  a.lua | %l:%c  %P ", "the plain line")
h.eq(
	text({
		active = true, mode = "INSERT", branch = "main", path = "src/a.lua", modified = true, readonly = true,
		errors = 2, warnings = 1, search = { 3, 7 },
	}),
	" INSERT  main  src/a.lua + - | E2  W1  3/7  %l:%c  %P ",
	"every segment, in order"
)
h.eq(text({ active = false, mode = "NORMAL", path = "a.lua" }), " a.lua | %l:%c  %P ", "an inactive line has no mode")
h.eq(text({ active = true, path = "a", errors = 0, warnings = 0 }), " a | %l:%c  %P ", "zero diagnostics are not drawn")
h.eq(text({ active = true, path = "explorer", surface = true }), " explorer |  ", "a surface of ours has no position")
h.check(statusline.render({ active = true, path = "100%.md" }):find("100%%.md", 1, true) ~= nil, "a % is not escaped")
h.check(statusline.render({ active = true, branch = "x" }):find("%#Directory#x", 1, true) ~= nil, "the branch group")
h.check(statusline.render({ active = false, branch = "x" }):find("Directory", 1, true) == nil, "an inactive branch is painted")
local view = { active = true, mode = "NORMAL", path = "a" }
local before = vim.deepcopy(view)
h.eq(statusline.render(view), statusline.render(view), "two renders of the same facts")
h.eq(view, before, "the facts after a render")

-- 2. The live line of a started editor.
local dir = h.scratch()
vim.fn.mkdir(dir .. "/src")
vim.fn.writefile({ "alpha", "beta alpha", "gamma", "alpha" }, dir .. "/src/a.txt")
local child = h.child({ cwd = dir, args = { "src/a.txt" } })
local function line()
	local rows = child.screen()
	for i = #rows, 1, -1 do
		if rows[i]:find("%d+:%d+") then
			return rows[i]
		end
	end
	return ""
end
h.check(line():find("NORMAL  src/a.txt", 1, true) ~= nil, "the mode and the relative path: %s", line())
h.check(line():find("1:1", 1, true) ~= nil, "line and column: %s", line())
child.lua('require("dwpvim.statusline").set({ branch = "topic" })')
h.check(line():find("NORMAL  topic  src/a.txt", 1, true) ~= nil, "the branch: %s", line())
child.lua('require("dwpvim.statusline").set({ branch = vim.NIL })')
h.check(line():find("topic", 1, true) == nil, "a cleared branch is still drawn: %s", line())
child.keys("xj")
h.check(line():find("src/a.txt +", 1, true) ~= nil, "the modified flag: %s", line())
h.check(line():find("2:1", 1, true) ~= nil, "line and column after a move: %s", line())
child.lua([[
	local severity = vim.diagnostic.severity
	vim.diagnostic.set(vim.api.nvim_create_namespace("smoke"), 0, {
		{ lnum = 0, col = 0, message = "one", severity = severity.ERROR },
		{ lnum = 1, col = 0, message = "two", severity = severity.WARN },
		{ lnum = 2, col = 0, message = "three", severity = severity.WARN },
	})
]])
h.check(line():find("E1  W2", 1, true) ~= nil, "the diagnostics: %s", line())
child.lua([[vim.diagnostic.reset()]])
h.check(line():find("E1", 1, true) == nil, "the diagnostics after a reset: %s", line())
-- v:hlsearch is restored when a function returns, so the search runs as typed.
child.lua([[vim.fn.setreg("/", "alpha"); vim.v.hlsearch = 1]])
child.keys("gg/alpha<CR>")
h.check(
	child.wait('require("dwpvim.statusline").state.search ~= nil'),
	"the search count never arrived"
)
h.eq(child.lua('return require("dwpvim.statusline").state.search'), { 1, 2 }, "the search count")
h.eq(child.messages():find("E%d+:"), nil, "an error message")

-- The branch keeps the background of the line: its group has none of its own.
local cells = child.lua([[
	require("dwpvim.statusline").set({ branch = "topic" })
	vim.cmd("set termguicolors")
	vim.cmd("redraw!")
	local at = nil
	for row = vim.o.lines, 1, -1 do
		local text = {}
		for column = 1, vim.o.columns do text[column] = vim.fn.screenstring(row, column) end
		at = table.concat(text):find("topic", 1, true)
		if at then
			-- Only the first read after a redraw reports the colors.
			local function background(column)
				vim.cmd("redraw!")
				return vim.api.nvim__inspect_cell(1, row - 1, column - 1)[2].background
			end
			local want = vim.api.nvim_get_hl(0, { name = "StatusLine" }).bg
			return { background(at), background(at - 1), want }
		end
	end
]])
h.check(cells ~= nil and cells[1] == cells[3] and cells[2] == cells[3], "the background of the line: %s", vim.inspect(cells))

-- 3. A render starts no process and reads no file.
local calls = child.lua([[
	local calls, restore = {}, {}
	local function spy(owner, name)
		local original = owner[name]
		restore[#restore + 1] = function() owner[name] = original end
		owner[name] = function(...)
			calls[#calls + 1] = name
			return original(...)
		end
	end
	for _, name in ipairs({ "system", "systemlist", "jobstart", "readfile", "glob", "searchcount" }) do
		spy(vim.fn, name)
	end
	for _, name in ipairs({ "spawn", "fs_open", "fs_stat", "fs_scandir" }) do
		spy(vim.uv, name)
	end
	spy(vim, "system")
	spy(io, "open")
	spy(io, "popen")
	for _ = 1, 5 do
		vim.cmd("redrawstatus!")
		vim.cmd("redraw!")
		vim.g.statusline_winid = vim.api.nvim_get_current_win()
		require("dwpvim.statusline").line()
	end
	for _, undo in ipairs(restore) do undo() end
	return calls
]])
h.eq(calls, {}, "what a redraw called")

h.done()
