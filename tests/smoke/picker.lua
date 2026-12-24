-- Picker: the ranking, the windows, the keys, every way to open a choice,
-- the quickfix list, the preview and the close.

local h = dofile("tests/smoke/harness.lua")

local loaded, picker = pcall(require, "dwpvim.picker")
h.check(loaded, "the picker module is missing")
if not loaded then
	h.done()
end

-- 1. The ranking.
local function ranked(query, texts, limit)
	local best, count = picker.rank(query, texts, limit)
	return vim.tbl_map(function(i)
		return texts[i]
	end, best), count
end
local function first(query, texts, want, why)
	h.eq(ranked(query, texts)[1], want, ("%s: the first match of %q"):format(why, query))
end
h.eq({ ranked("", { "b", "a" }) }, { { "b", "a" }, 2 }, "an empty query keeps the order")
h.eq({ ranked("xyz", { "a", "b" }) }, { {}, 0 }, "no match")
h.eq({ ranked("a", {}) }, { {}, 0 }, "no candidate")
h.eq(ranked("ac", { "ca", "abc", "cba" }), { "abc" }, "the characters must be in order")
first("init", { "lua/window/finite.lua", "lua/init.lua" }, "lua/init.lua", "the file name wins")
first("main", { "src/domain.lua", "src/main.lua" }, "src/main.lua", "a word start wins")
first("fb", { "src/fab.lua", "src/foo_bar.lua" }, "src/foo_bar.lua", "word starts win over the middle")
first("gc", { "src/magic.lua", "src/gitCommit.lua" }, "src/gitCommit.lua", "a capital starts a word")
first("util", { "util/a/b/c/other.lua", "src/util.lua" }, "src/util.lua", "the name wins over a folder")
first("abc", { "a_x_b_x_c", "xabcx" }, "xabcx", "consecutive characters win")
h.eq(ranked("src main", { "src/other.lua", "main.lua", "src/main.lua" }), { "src/main.lua" }, "every term must match")
h.eq(ranked("main src", { "src/main.lua" }), { "src/main.lua" }, "the terms match in any order")
h.eq(ranked("readme", { "README.md" }), { "README.md" }, "a small letter matches a capital")
h.eq(ranked("READ", { "readme.md", "README.md" }), { "README.md" }, "a capital letter respects the case")
h.eq(ranked("ñandú", { "docs/ÑANDÚ.md", "nandu.md" }), { "docs/ÑANDÚ.md" }, "letters beyond ASCII")
h.eq(ranked("a.b", { "aXb", "a.b" }), { "a.b" }, "a query is text, not a pattern")
h.eq(ranked("ab", { "ab2", "ab1", "ab" }), { "ab", "ab1", "ab2" }, "ties: the shorter text, then the text")
local many = {}
for i = 1, 3000 do
	many[i] = ("dir%d/file%d.lua"):format(i % 7, i)
end
local best, count = ranked("file", many, 200)
h.eq({ #best, count }, { 200, 3000 }, "only the limit is returned, every match is counted")
h.eq(best, (ranked("file", many, 200)), "the same query ranks the same twice")
local all = ranked("file1", many)
h.eq(vim.list_slice(all, 1, 50), (ranked("file1", many, 50)), "a limit returns the head of the whole ranking")

-- 2. The window, in a started editor.
local dir = h.scratch()
local child = h.child({ cwd = dir, project = { explorer = { auto_open = "never" } } })
child.lua([[
	_G.picked, _G.previewed = {}, {}
	function _G.open(items, extra)
		return require("dwpvim.picker").pick(vim.tbl_extend("force", {
			items = items,
			prompt = "Things",
			on_choice = function(item, how) picked[#picked + 1] = { item, how } end,
		}, extra or {}))
	end
	function _G.state()
		local now = require("dwpvim.picker").current
		if not now then return {} end
		return {
			query = now.query,
			selected = now:selected(),
			lines = vim.api.nvim_buf_get_lines(now.list_buf, 1, -1, false),
		}
	end
]])
local function is(expression, want, label)
	child.wait(("vim.deep_equal(%s, %s)"):format(expression, vim.inspect(want, { newline = " ", indent = "" })), 2000)
	h.eq(child.lua("return " .. expression), want, label)
end
local closed = 'require("dwpvim.picker").current == nil'
local items = { "alpha", "beta", "gamma", "delta" }
child.lua("open(...) return nil", items)
is("state().lines", { "  alpha", "  beta", "  gamma", "  delta" }, "the rows")
is("state().selected", "alpha", "the first row is selected")
local grid = table.concat(child.screen(), "\n")
h.check(grid:find(" Things > ", 1, true) ~= nil, "the prompt on the grid")
h.check(grid:find("4/4", 1, true) ~= nil, "the counter on the grid")
h.check(grid:find("> alpha", 1, true) ~= nil, "the marker of the selected row on the grid")
h.eq(child.lua("return vim.api.nvim_get_mode().mode"), "i", "the mode of the prompt")
h.eq(#child.lua("return vim.api.nvim_tabpage_list_wins(0)"), 3, "windows without a preview")

child.type("et")
is("state().lines", { "  beta", "  delta" }, "the rows for et")
h.check(table.concat(child.screen(), "\n"):find("2/4", 1, true) ~= nil, "the counter after typing")
local painted = child.lua([[
	local now = require("dwpvim.picker").current
	local space = vim.api.nvim_get_namespaces().dwpvim_picker
	local out = {}
	for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(now.list_buf, space, { 1, 0 }, { 1, -1 }, { details = true })) do
		if mark[4].hl_group == "PickerMatch" then out[#out + 1] = mark[3] end
	end
	return out
]])
h.eq(painted, { 3, 4 }, "the matched characters of beta")
child.type("<C-n>")
is("state().selected", "delta", "C-n")
child.type("<C-n>")
is("state().selected", "beta", "C-n wraps around")
child.type("<C-p>")
is("state().selected", "delta", "C-p wraps around")
child.type("<BS><BS>")
is("state().selected", "alpha", "the selection after the query changed")
child.type("zzz")
is("state().lines", { "  No match" }, "the state without a match")
child.type("<CR>")
is("#picked", 0, "Enter without a match chooses nothing")
child.type("<Esc>")
h.check(child.wait(closed), "Esc does not close")
h.eq(#child.lua("return vim.api.nvim_tabpage_list_wins(0)"), 1, "windows after the close")
h.check(child.wait('vim.api.nvim_get_mode().mode == "n"'), "insert mode stays after the close")

-- The cursor of the window behind stays where it was.
child.lua([[
	vim.cmd("enew")
	vim.api.nvim_buf_set_lines(0, 0, -1, false, { "some words here" })
	vim.api.nvim_win_set_cursor(0, { 1, 5 })
]])
for _, keys in ipairs({ "<Esc>", "gam<CR>", "<C-c>" }) do
	child.lua("open(...) return nil", items)
	child.wait('vim.api.nvim_get_mode().mode == "i"')
	child.type(keys)
	h.check(child.wait(closed .. ' and vim.api.nvim_get_mode().mode == "n"'), "%s does not close", keys)
	h.eq(child.lua("return vim.api.nvim_win_get_cursor(0)"), { 1, 5 }, "the cursor after " .. keys)
end

-- Scrolling by half a page stops at the ends.
local numbers = {}
for i = 1, 100 do
	numbers[i] = ("item %03d"):format(i)
end
child.lua("open(...) return nil", numbers)
child.type("<C-d>")
h.check(child.wait('state().selected ~= "item 001"'), "C-d does not move")
local half = tonumber(child.lua("return state().selected"):match("%d+"))
h.check(half > 5 and half < 30, "C-d moved to item %d", half)
child.type("<C-u><C-u>")
is("state().selected", "item 001", "C-u stops at the first item")
h.check(table.concat(child.screen(), "\n"):find("> item 001", 1, true) ~= nil, "the first item is hidden by the prompt")
child.type(("<C-d>"):rep(20))
is("state().selected", "item 100", "C-d stops at the last item")
h.check(table.concat(child.screen(), "\n"):find("> item 100", 1, true) ~= nil, "the last item is not on the grid")
child.type("<Esc>")
h.check(child.wait(closed), "Esc does not close a long list")

-- Every way to open.
for key, how in pairs({ ["<CR>"] = "edit", ["<C-v>"] = "vsplit", ["<C-s>"] = "split", ["<C-t>"] = "tab" }) do
	child.lua("picked = {} open(...) return nil", items)
	child.type("gam" .. key)
	is("picked", { { "gamma", how } }, "the choice of " .. key)
	h.check(child.wait(closed), "%s does not close", key)
end

-- The quickfix list holds what is listed.
child.lua("open(...) return nil", items)
child.type("et")
is("#state().lines", 2, "the rows before the export")
child.type("<C-q>")
is("vim.tbl_map(function(e) return e.text end, vim.fn.getqflist())", { "beta", "delta" }, "the quickfix list")
is("vim.bo.buftype", "quickfix", "the window in focus after the export")
h.eq(child.lua("return vim.fn.getqflist({ title = 1 }).title"), "Things", "the title of the quickfix list")
child.lua([[
	vim.cmd("cclose")
	open({ { path = "a.txt", line = 3 } }, {
		format = function(item) return item.path end,
		quickfix = function(item) return { filename = item.path, lnum = item.line, text = "here" } end,
	})
	return nil
]])
child.type("<C-q>")
is("vim.fn.getqflist()[1] and vim.fn.getqflist()[1].lnum", 3, "an entry made by the source")
child.lua('vim.cmd("cclose")')

-- The preview: debounced, and a failing one is a text.
child.lua([[
	open({ "one", "two", "three" }, { preview = function(item, buf)
		previewed[#previewed + 1] = item
		if item == "three" then error("boom") end
		vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "about " .. item })
	end })
	return nil
]])
local text = [[vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(
	require("dwpvim.picker").current.preview_win), 0, -1, false)[1] ]]
is(text, "about one", "the preview of the first item")
child.type("<C-n><C-n><C-p>")
is(text, "about two", "the preview after moving")
h.eq(child.lua("return previewed"), { "one", "two" }, "a burst of moves renders one preview")
child.type("<C-n>")
h.check(child.wait(text .. ':find("No preview", 1, true)'), "a failing preview")
child.type("<Esc>")
child.wait(closed)
child.lua([[
	require("dwpvim.config").values.picker.preview = false
	open({ "one" }, { preview = function() previewed = { "called" } end })
	return nil
]])
h.eq(child.lua('return require("dwpvim.picker").current.preview_win == nil'), true, "a preview although picker.preview is off")
child.type("<Esc>")
child.wait(closed)

-- Items that arrive later, an empty source, the limit, and the focus.
child.lua('_G.late = open(nil) require("dwpvim.config").values.picker.max_results = 10 return nil')
child.lua("late.waiting = true late:render(0)")
is("state().lines", { "  Searching" }, "the state while waiting")
child.lua("late:set_items({})")
is("state().lines", { "  Nothing to choose from" }, "the state without items")
child.lua("late:set_items(...)", numbers)
is("#state().lines", 10, "at most picker.max_results rows")
child.lua('vim.cmd("wincmd p")')
h.check(child.wait(closed), "the picker stays after it lost the focus")
h.eq(#child.lua("return vim.api.nvim_tabpage_list_wins(0)"), 1, "windows after the focus was lost")
child.lua("late:set_items({ 'too late' })")
child.lua("open({ 'a' }) open({ 'b' }) return nil")
is("state().selected", "b", "a second picker replaces the first")
h.eq(#child.lua("return vim.api.nvim_tabpage_list_wins(0)"), 3, "windows of two pickers")
child.type("<Esc>")
child.wait(closed)

-- A query typed in one go with Enter chooses among its own matches.
child.lua("picked = {} open(...) return nil", numbers)
child.type("item 04<C-n><CR>")
is("picked[1] and picked[1][1]", "item 041", "keys typed in one go")
h.eq(child.messages():find("E%d+:"), nil, "an error message: " .. child.messages())

-- A long list is searched in slices, and the last query wins.
child.lua([[
	local big = {}
	for i = 1, 60000 do big[i] = "folder" .. i % 97 .. "/module" .. i .. "/index.lua" end
	big[#big + 1] = "unique/needle.txt"
	require("dwpvim.config").values.picker.max_results = 200
	open(big)
	return nil
]])
child.type("index<BS><BS><BS><BS><BS>needle")
is("state().lines", { "  unique/needle.txt" }, "the result of the last query")

h.done()
