-- Language servers: the registry, which server starts and when, what
-- :DwpLsp and the health report say, and over a fake server that speaks the
-- protocol (tests/smoke/fixtures/lsp_server.py) the keys, the completion and
-- the diagnostics.

local h = dofile("tests/smoke/harness.lua")

h.check(pcall(require, "dwpvim.lsp"), "the lsp module is missing")
if not package.loaded["dwpvim.lsp"] then
	h.done()
end

-- 1. The registry: complete rows, and the names of the setting.
local registry = require("dwpvim.lsp.servers")
local names = vim.tbl_keys(registry)
local listed = vim.deepcopy(require("dwpvim.config").defaults.lsp.servers)
table.sort(names)
table.sort(listed)
h.eq(names, listed, "the registry and the default of lsp.servers")
for name, row in pairs(registry) do
	for _, field in ipairs({ "command", "filetypes", "roots" }) do
		h.check(type(row[field]) == "table" and #row[field] > 0, "%s has no %s", name, field)
	end
	h.check(type(row.install) == "string" and row.install ~= "", "%s has no install hint", name)
end

-- A scratch project, and a PATH with one language server in it: a script
-- that leaves a file when it starts.
local dir = vim.uv.fs_realpath(h.scratch())
vim.fn.mkdir(dir .. "/.git")
vim.fn.mkdir(dir .. "/src")
vim.fn.writefile({ "local word = 1", "word.x = 2", "word(3)" }, dir .. "/src/a.lua")
vim.fn.writefile({ "text" }, dir .. "/a.txt")
vim.fn.writefile({ "{}" }, dir .. "/a.json")
local function path_with(script)
	local bin = h.scratch()
	if script then
		vim.fn.writefile(script, bin .. "/lua-language-server")
		vim.uv.fs_chmod(bin .. "/lua-language-server", 493) -- 0755
	end
	return bin
end
local function editor(path, file, settings, env)
	return h.child({
		cwd = dir, args = { file },
		env = vim.tbl_extend("force", { PATH = path }, env or {}),
		project = vim.tbl_extend("force", { explorer = { auto_open = "never" } }, settings or {}),
	})
end
local CLIENTS = "#vim.lsp.get_clients({ _uninitialized = true })"
local started = h.scratch() .. "/started"
local silent = path_with({ "#!/bin/sh", ": > '" .. started .. "'", "exec /bin/cat > /dev/null" })

-- 2. The gating. Nothing starts without the command, for another filetype, or
-- when the setting leaves the server out; with all three it starts.
local function quiet(child, label)
	child.wait("false", 200)
	h.eq(child.lua("return " .. CLIENTS), 0, "clients " .. label)
	h.eq(child.messages(), "", "messages " .. label)
end
local child = editor(path_with(), "src/a.lua")
h.eq(child.lua("return vim.bo.filetype"), "lua", "the filetype of the fixture")
quiet(child, "without the command")
h.eq(child.lua('return vim.fn.maparg("gd", "n")'), "", "gd without a client")
local report = child.lua('return require("dwpvim.lsp").report()')
h.check(report[1]:find("^lua_ls%s+missing%s+lua$") ~= nil, "the report of a missing server: %s", report[1])
h.check(
	table.concat(report, "\n"):find("lua_ls%s+brew install lua%-language%-server") ~= nil,
	"the report does not say how to install a missing server"
)
child.lua('vim.cmd("checkhealth dwpvim")')
local health = table.concat(child.lua("return vim.api.nvim_buf_get_lines(0, 0, -1, false)"), "\n")
for name, row in pairs(registry) do
	h.check(
		health:find(("%s: `%s` not found; install it with: %s"):format(name, row.command[1], row.install), 1, true) ~= nil,
		"the health report does not explain the missing %s",
		name
	)
end
child.stop()

child = editor(silent, "a.txt")
quiet(child, "for a text file")
child.lua('vim.cmd("edit a.json")')
quiet(child, "for a filetype whose server is missing")
h.eq(vim.uv.fs_stat(started), nil, "the server started without one of its files")
child.lua('vim.cmd("edit src/a.lua")')
h.check(child.wait(CLIENTS .. " == 1"), "the server did not start for its filetype")
h.eq(
	child.lua("local client = vim.lsp.get_clients({ _uninitialized = true })[1] return { client.name, client.config.root_dir }"),
	{ "lua_ls", dir },
	"the client and its root"
)
child.lua('vim.cmd("edit src/b.lua")')
child.wait("false", 100)
h.eq(child.lua("return " .. CLIENTS), 1, "clients after a second file of the project")
h.check(
	h.wait(function()
		return vim.uv.fs_stat(started) ~= nil
	end, 5000),
	"the command of the server did not run"
)
child.stop()

child = editor(silent, "src/a.lua", { lsp = { servers = { "taplo" } } })
quiet(child, "when the setting leaves the server out")
child.lua('vim.cmd("DwpLsp")')
h.eq(#child.lua("return vim.api.nvim_buf_get_lines(0, 0, -1, false)"), 4, "the lines of :DwpLsp with one server")
h.check(child.lua("return vim.api.nvim_win_get_config(0).relative") == "editor", ":DwpLsp is not a float")
child.stop()

-- 3. A server that answers.
local python = vim.fn.exepath("python3")
if python == "" then
	print("lsp: skipped the fake language server, python3 is not installed")
	h.done()
end
local log = h.scratch() .. "/methods"
local answering = path_with({ "#!/bin/sh", ("exec '%s' '%s'"):format(python, vim.uv.cwd() .. "/tests/smoke/fixtures/lsp_server.py") })
child = editor(answering, "src/a.lua", nil, { DWP_LSP_LOG = log })
h.check(child.wait("#vim.lsp.get_clients({ bufnr = 0 }) == 1"), "the client did not attach")

-- The keys of the buffer are the rows of the document.
local file = assert(io.open("docs/KEYBINDINGS.md", "r"))
local section = file:read("*a"):match("## Language server keys\n(.-)\n## ")
file:close()
h.check(section ~= nil, "no `## Language server keys` section in docs/KEYBINDINGS.md")
local documented = {}
for mode, keys, action in (section or ""):gmatch("| (%a) | `([^`]+)` | ([^|]-) |") do
	documented[mode .. " " .. keys:gsub("^SPC", "<Space>"):gsub(" ", "")] = action
end
local live = child.lua([[
	local out = {}
	for _, mode in ipairs({ "n", "i", "x" }) do
		for _, map in ipairs(vim.api.nvim_buf_get_keymap(0, mode)) do
			local keys = vim.fn.keytrans(map.lhsraw):gsub("<C%-S>", "<C-s>")
			out[mode .. " " .. keys] = map.desc or ""
		end
	end
	return out
]])
h.eq(live, documented, "the keys of a buffer with a client and the document")

-- Navigation.
local function cursor()
	return child.lua("return vim.api.nvim_win_get_cursor(0)")
end
local function at(line, column, label)
	child.wait(("vim.deep_equal(vim.api.nvim_win_get_cursor(0), { %d, %d })"):format(line, column))
	h.eq(cursor(), { line, column }, label)
end
child.keys("Ggd")
at(1, 6, "gd")
child.keys("gi")
at(2, 0, "gi")
child.keys("gr")
h.check(child.wait('vim.bo.buftype == "quickfix"'), "gr did not open the list")
h.eq(child.lua("return #vim.fn.getqflist()"), 2, "the references")
child.lua('vim.cmd("cclose")')
local function float_shows(text)
	return child.wait(([[vim.iter(vim.api.nvim_list_wins()):any(function(win)
		local config = vim.api.nvim_win_get_config(win)
		local lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false)
		return config.relative ~= "" and type(config.border) == "table"
			and table.concat(lines, "\n"):find(%q, 1, true) ~= nil
	end)]]):format(text))
end
-- The cursor leaves the place, so that the float closes: the same key twice
-- would move into it.
local function away()
	child.lua('vim.cmd("fclose!") vim.api.nvim_win_set_cursor(0, { 1, 0 })')
end
child.keys("ggK")
h.check(float_shows("the hover text"), "K shows no hover")
away()
child.keys("gK")
h.check(float_shows("call(first, second)"), "gK shows no signature")
away()
child.type("i<C-s>")
h.check(float_shows("call(first, second)"), "Ctrl-s shows no signature in insert mode")
child.type("<Esc>")
child.wait('vim.api.nvim_get_mode().mode == "n"')
away()

-- The diagnostics: signs with letters, text, the jumps and the float.
h.eq(child.lua("return #vim.diagnostic.get(0)"), 2, "the diagnostics")
h.check(child.lua("return vim.diagnostic.config().virtual_text"), "no text after a diagnostic")
child.lua("vim.diagnostic.show()")
local screen = table.concat(vim.iter({ child.screen() }):flatten():totable(), "\n")
h.check(screen:find("E ", 1, true) ~= nil and screen:find("the first problem", 1, true) ~= nil, "the screen:\n%s", screen)
child.keys("gg]d")
at(2, 0, "]d")
child.keys("]d")
at(3, 0, "]d again")
child.keys("gl")
h.check(float_shows("the second problem"), "gl shows no diagnostic")
child.lua('vim.cmd("fclose!")')
child.keys("[d")
at(2, 0, "[d")
h.check(child.lua('return require("dwpvim.statusline").state.diagnostics[vim.api.nvim_get_current_buf()] ~= nil'), "the counts of the status line")

-- Rename and format change the buffer.
child.lua('vim.ui.input = function(_, done) done("name") end')
child.keys("gg<Space>cr")
h.check(child.wait('vim.fn.getline(1) == "local name = 1"'), "SPC c r did not rename")
child.keys("<Space>=")
h.check(child.wait('vim.fn.getline(2) == "  word.x = 2"'), "SPC = did not format")
child.keys("<Space>ca")
h.check(child.wait([[(function()
	local file = io.open(vim.env.DWP_LSP_LOG)
	return file ~= nil and file:read("*a"):find("codeAction", 1, true) ~= nil
end)()]]), "SPC c a asked nothing")

-- Completion: it comes up on a trigger of the server and on a word, nothing is
-- selected by itself, and a snippet expands.
child.type("Goname.")
h.check(child.wait("vim.fn.pumvisible() == 1"), "no completion after the trigger of the server")
h.eq(child.lua('return vim.fn.complete_info({ "selected" }).selected'), -1, "the selected entry")
child.type("<C-e><CR>n")
h.check(child.wait("vim.fn.pumvisible() == 1"), "no completion while a word is typed")
child.type("<C-n><C-n><C-y>")
h.check(child.wait('vim.fn.getline(".") == "needle_two(arg)"'), "the snippet: %s", child.lua('return vim.fn.getline(".")'))
h.check(child.lua("return vim.snippet.active()"), "the snippet has no active field")
child.type("<Esc>")

-- The report, and the keys go with the client.
h.check(
	child.lua('return require("dwpvim.lsp").report()')[1]:find("running, 1 buffer", 1, true) ~= nil,
	"the report of a running server"
)
child.lua("vim.lsp.get_clients()[1]:stop()")
h.check(child.wait('vim.fn.maparg("gd", "n") == ""'), "the keys stay after the client stopped")
h.eq(child.messages():find("E%d+:"), nil, "an error message: " .. child.messages())
child.stop()

-- The settings of the diagnostics.
child = editor(answering, "src/a.lua", {
	lsp = { diagnostics = { signs = false, virtual_text = false, underline = false } },
}, { DWP_LSP_LOG = log })
child.wait("#vim.lsp.get_clients({ bufnr = 0 }) == 1")
h.eq(
	child.lua("local now = vim.diagnostic.config() return { now.signs, now.virtual_text, now.underline }"),
	{ false, false, false },
	"the diagnostics turned off by the settings"
)
child.stop()

h.done()
