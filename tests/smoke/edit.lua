-- Edit: the comment toggle over lines, motions and selections, the toggles,
-- the clipboard, select all, and the format on demand without and with a
-- language client.

local h = dofile("tests/smoke/harness.lua")

h.check(pcall(require, "dwpvim.edit"), "the edit module is missing")
if not package.loaded["dwpvim.edit"] then
	h.done()
end

local dir = h.scratch()
vim.fn.writefile({ "x" }, dir .. "/a.txt")
local child = h.child({ cwd = dir, args = { "a.txt" } })
child.lua([[
	_G.notes = {}
	vim.notify = function(message) notes[#notes + 1] = message end
	vim.g.clipboard = {
		name = "smoke",
		copy = { ["+"] = function(lines) _G.copied = lines end, ["*"] = function() end },
		paste = { ["+"] = function() return { copied or {}, "v" } end, ["*"] = function() return {} end },
	}
]])
local function set(filetype, lines)
	child.lua([[
		local filetype, lines = ...
		vim.bo.filetype = filetype
		vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
		vim.api.nvim_win_set_cursor(0, { 1, 0 })
	]], filetype, lines)
end
local function lines()
	return child.lua("return vim.api.nvim_buf_get_lines(0, 0, -1, false)")
end

-- 1. Comments.
for _, case in ipairs({
	{ "lua", "gcc", { "\tlocal a = 1" }, { "\t-- local a = 1" } },
	{ "sh", "gcc", { "  echo" }, { "  # echo" } },
	{ "css", "gcc", { "  a { }" }, { "  /* a { } */" } },
	{ "html", "gcc", { "<p>" }, { "<!-- <p> -->" } },
	{ "lua", "3gcc", { "a", "", "  b", "c" }, { "-- a", "", "--   b", "c" } },
	{ "lua", "gcj", { "  a", "    b", "c" }, { "  -- a", "  --   b", "c" } },
	{ "lua", "Vjgc", { "a", "b", "c" }, { "-- a", "-- b", "c" } },
	{ "css", "gcG", { "a", "b" }, { "/* a */", "/* b */" } },
}) do
	local filetype, keys, before, after = case[1], case[2], case[3], case[4]
	set(filetype, before)
	child.keys(keys)
	h.eq(lines(), after, ("%s in %s"):format(keys, filetype))
	child.keys("gg" .. keys)
	h.eq(lines(), before, ("%s in %s, twice"):format(keys, filetype))
end
set("lua", { "-- a", "b" })
child.keys("gcj")
h.eq(lines(), { "-- -- a", "-- b" }, "a range with one comment becomes a comment")
child.keys("gggcj")
h.eq(lines(), { "-- a", "b" }, "and comes back as it was")
set("lua", { "a", "b", "c" })
child.keys("gccj.")
h.eq(lines(), { "-- a", "-- b", "c" }, "the dot repeats the toggle")
child.keys("u")
h.eq(lines(), { "-- a", "b", "c" }, "one undo takes one toggle back")
set("lua", { "--a" })
child.keys("gcc")
h.eq(lines(), { "a" }, "a comment without a space")
set("lua", { "", "" })
child.keys("gcj")
h.eq(lines(), { "", "" }, "empty lines")
set("", { "text" })
child.lua('vim.bo.commentstring = "" notes = {}')
child.keys("gcc")
h.eq(lines(), { "text" }, "a filetype without a comment string")
h.eq(child.lua("return notes"), { "No comment string for this filetype" }, "its message")
-- Another language inside the file: the Lua of a Vim script, whose parsers
-- come with Neovim.
set("vim", { "lua << EOF", "local a = 1", "EOF", "let b = 2" })
child.lua('vim.treesitter.start(0, "vim")')
child.keys("jgccGgcc")
h.eq(lines(), { "lua << EOF", "-- local a = 1", "EOF", '" let b = 2' }, "the comment of an embedded language")

-- 2. The toggles: there, back, and each says the state.
for _, case in ipairs({
	{ "n", "vim.wo.number", true, "Line numbers" },
	{ "r", "vim.wo.relativenumber", false, "Relative line numbers" },
	{ "w", "vim.wo.wrap", true, "Line wrap" },
	{ "s", "vim.wo.spell", false, "Spell checking" },
	{ "c", "vim.wo.colorcolumn ~= ''", false, "Color column" },
	{ "i", "vim.lsp.inlay_hint.is_enabled({ bufnr = 0 })", false, "Inlay hints" },
}) do
	local chord, value, start, label = "<Space>t" .. case[1], "return " .. case[2], case[3], case[4]
	h.eq(child.lua(value), start, label .. " at the start")
	child.lua("notes = {}")
	child.keys(chord)
	h.eq(child.lua(value), not start, label .. " after " .. chord)
	child.keys(chord)
	h.eq(child.lua(value), start, label .. " after a second " .. chord)
	local words = start and { "off", "on" } or { "on", "off" }
	h.eq(child.lua("return notes"), { label .. " " .. words[1], label .. " " .. words[2] }, "the messages of " .. chord)
end
child.keys("<Space>td")
h.eq(child.lua("return vim.diagnostic.config().virtual_text"), false, "the diagnostic text after SPC t d")
child.keys("<Space>td")
h.eq(child.lua("return vim.diagnostic.config().virtual_text"), true, "the diagnostic text after a second SPC t d")
child.lua('vim.api.nvim_set_current_win(require("dwpvim.layout").dock())')
child.keys("<Space>tn")
h.eq(child.lua("return vim.wo.number"), false, "a toggle in the dock changed the dock")
h.eq(
	child.lua('return vim.wo[require("dwpvim.layout").edit_window()].number'),
	false,
	"a toggle in the dock is about the edit window"
)
child.keys("<C-l><Space>tn")

-- 3. The clipboard and select all.
set("", { "one two", "three" })
child.keys("<Space>yiw")
h.eq(child.lua("return copied"), { "one" }, "SPC y with a motion")
child.keys("Vj<Space>y")
h.eq(child.lua("return vim.list_slice(copied, 1, 2)"), { "one two", "three" }, "SPC y on a selection")
child.keys("G<C-a><Space>y")
h.eq(child.lua("return vim.list_slice(copied, 1, 2)"), { "one two", "three" }, "Ctrl-a selects everything")
set("", { "one two", "three" })
child.keys("viw<Space>c")
h.eq(child.lua("return copied"), { "one" }, "SPC c on a selection")
child.keys("$<Space>v")
h.eq(child.lua("return vim.fn.getline(1)"), "one twoone", "SPC v after the cursor")
child.keys("0viw<Space>v")
child.keys("jviw<Space>v")
h.eq(child.lua("return vim.fn.getline(1, 2)"), { "one twoone", "one" }, "SPC v over a selection, twice")
set("", { "start" })
child.keys("ccfirst<Esc>")
child.keys("ccsecond<Esc>")
child.keys("ccthird<Esc>")
child.keys("<Space>z")
h.eq(child.lua("return vim.fn.getline(1)"), "second", "SPC z")
child.keys("<C-r>")
h.eq(child.lua("return vim.fn.getline(1)"), "third", "Ctrl-r after SPC z")
child.keys("2<Space>z")
h.eq(child.lua("return vim.fn.getline(1)"), "first", "SPC z with a count")
child.keys("<C-r>")
child.lua('vim.api.nvim_set_current_win(require("dwpvim.layout").dock())')
child.keys("<Space>z")
child.keys("<C-l>")
h.eq(child.lua("return vim.fn.getline(1)"), "first", "SPC z in the dock")
child.keys("<C-r>")
child.lua([[
	notes, file = {}, vim.api.nvim_get_current_buf()
	vim.cmd("new")
	vim.fn.jobstart({ "sh" }, { term = true })
]])
child.keys("<Space>z")
h.eq(child.lua("return vim.api.nvim_buf_get_lines(file, 0, 1, false)"), { "second" }, "SPC z in a terminal changed a file")
h.eq(child.lua("return notes"), { "This buffer cannot be changed" }, "the message of SPC z in a terminal")
child.lua('vim.cmd("bwipeout!")')
set("", { "one two", "three" })

-- 4. Format: without a client a message, with one its edit.
child.lua("notes = {}")
child.keys("<Space>=")
h.eq(child.lua("return notes"), { "No language server formats this buffer" }, "SPC = without a client")
child.lua([[
	vim.lsp.start({
		name = "smoke",
		cmd = function()
			return {
				request = function(method, _, callback)
					if method == "initialize" then
						callback(nil, { capabilities = { documentFormattingProvider = true } })
					elseif method == "textDocument/formatting" then
						callback(nil, { {
							range = { start = { line = 0, character = 0 }, ["end"] = { line = 0, character = 3 } },
							newText = "ONE",
						} })
					end
					return true, 1
				end,
				notify = function() return true end,
				is_closing = function() return false end,
				terminate = function() end,
			}
		end,
	})
]])
h.check(child.wait('#vim.lsp.get_clients({ bufnr = 0, method = "textDocument/formatting" }) == 1'), "no client attached")
child.keys("<Space>=")
h.check(child.wait('vim.fn.getline(1) == "ONE two"'), "SPC = did not format: %s", lines()[1])
h.eq(child.messages():find("E%d+:"), nil, "an error message: " .. child.messages())

h.done()
