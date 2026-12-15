-- Configuration: the defaults, the sample, the merge of the two files, every
-- warning, the report, the edit and the reload. The editor directory of this
-- smoke is a scratch one whose dwpvim.json is written here.

local h = dofile("tests/smoke/harness.lua")

local config = require("dwpvim.config")
h.check(type(config.reload) == "function", "the configuration cannot be reloaded")
if not config.reload then
	h.done()
end

-- An editor directory of its own: links to the repository, and its own file.
local root = vim.uv.fs_realpath(h.scratch())
local editor_dir, project_dir = root .. "/config/nvim", root .. "/project"
vim.fn.mkdir(editor_dir, "p")
vim.fn.mkdir(project_dir .. "/src", "p")
for _, name in ipairs({ "init.lua", "lua", "colors", "docs" }) do
	vim.uv.fs_symlink(vim.uv.cwd() .. "/" .. name, editor_dir .. "/" .. name)
end
vim.fn.writefile({ "x" }, project_dir .. "/a.txt")
local function put(path, content)
	if content == nil then
		vim.fn.delete(path)
	else
		vim.fn.writefile(vim.split(type(content) == "string" and content or vim.json.encode(content), "\n"), path)
	end
end
local function files(editor, project)
	put(editor_dir .. "/dwpvim.json", editor)
	put(project_dir .. "/.dwpvim.json", project)
end
local function start(args)
	return h.child({ cwd = project_dir, args = args or { "a.txt" }, env = { XDG_CONFIG_HOME = root .. "/config" } })
end
local function get(child, path)
	return child.lua('return require("dwpvim.config").get(...)', path)
end

-- 1. The defaults, and the sample at the root of the repository.
files(nil, nil)
local child = start()
h.eq(child.lua('return require("dwpvim.config").all()'), config.defaults, "the values without a file")
h.eq(child.messages(), "", "the messages without a file")
child.stop()
local sample = vim.json.decode(table.concat(vim.fn.readfile("dwpvim.json"), "\n"))
sample["$comment"] = nil
h.eq(sample, config.defaults, "the sample at the root of the repository")
files(table.concat(vim.fn.readfile("dwpvim.json"), "\n"), nil)
child = start()
h.eq(child.messages(), "", "the messages with the sample")
child.stop()

-- The document lists the same keys and the example in it has no problem.
local document = table.concat(vim.fn.readfile("docs/CONFIGURATION.md"), "\n")
local documented, reported = {}, {}
for key in document:gmatch("\n| `([%w_]+%.[%w_.]+)` |") do
	documented[#documented + 1] = key
end
for _, line in ipairs(config.report()) do
	reported[#reported + 1] = line:match("^(%l+%.[%w_.]+) ")
end
table.sort(documented)
h.eq(documented, reported, "the keys of docs/CONFIGURATION.md and of :DwpConfig")
files(document:match("```json\n(.-)```"), nil)
child = start()
h.eq(child.messages(), "", "the messages with the example of the document")
h.eq(get(child, "explorer.ignore"), { "*.min.js", ".DS_Store" }, "the example of the document")
child.stop()

-- 2. The merge: an object key by key at every depth, a list as a whole.
files({
	["$note"] = "documentation",
	explorer = { width = 40, ignore = { "a", "b" }, ["$why"] = 1 },
	lsp = { diagnostics = { signs = false, underline = false } },
	terminal = { shell = "/bin/sh" },
}, {
	explorer = { width = 50, ignore = { "c" } },
	lsp = { diagnostics = { underline = true } },
})
child = start()
h.eq({
	get(child, "explorer.width"), get(child, "explorer.ignore"), get(child, "explorer.follow"),
	get(child, "lsp.diagnostics"), get(child, "terminal.shell"),
}, {
	50, { "c" }, true, { signs = false, virtual_text = true, underline = true }, "/bin/sh",
}, "the merge of both files")
h.eq(child.messages(), "", "the messages of a merge")
h.eq(child.lua('return vim.api.nvim_win_get_width(require("dwpvim.layout").dock())'), 50, "the explorer with that width")
local report = table.concat(child.lua('return require("dwpvim.config").report()'), "\n")
for _, pattern in ipairs({
	"\nexplorer%.width +project +50\n", "\nlsp%.diagnostics%.signs +editor +false\n", "\npicker%.preview +default +true\n",
	'\nexplorer%.ignore +project +%["c"%]\n', "\neditor +[^\n]+/config/nvim/dwpvim%.json\n", "\nproject +[^\n]+/%.dwpvim%.json$",
}) do
	h.check(report:find(pattern) ~= nil, "the report has no line like %s:\n%s", pattern, report)
end
child.lua('vim.cmd("DwpConfig")')
h.eq(child.lua("return vim.api.nvim_win_get_config(0).relative"), "editor", ":DwpConfig is not a float")
child.keys("q")
h.eq(child.lua("return vim.fn.bufname()"), "a.txt", "q in :DwpConfig")
child.stop()

-- 3. Bad input: what is wrong leaves the value of the layer below, with one
-- line per file.
files({ explorer = { width = 40 }, theme = { variant = "light" } }, nil)
for _, case in ipairs({
	{ { explorer = { width = 500 } }, "explorer.width = 500 is not a whole number from 20 to 120" },
	{ { explorer = { width = 30.5 } }, "explorer.width = 30.5 is not a whole number from 20 to 120" },
	{ { explorer = { width = "40" } }, 'explorer.width = "40" is not a whole number from 20 to 120' },
	{ { theme = { variant = "pink" } }, 'theme.variant = "pink" is not one of dark, light' },
	{ { git = { signs = 1 } }, "git.signs = 1 is not true or false" },
	{ '{"git":{"signs":null}}', "git.signs = vim.NIL is not true or false" },
	{ { explorer = { ignore = "*.js" } }, 'explorer.ignore = "*.js" is not a list of texts' },
	{ { explorer = { ignore = { "a", 1 } } }, 'explorer.ignore = { "a", 1 } is not a list of texts' },
	{ '{"explorer":{"ignore":{}}}', "explorer.ignore = vim.empty_dict() is not a list of texts" },
	{ { explorer = 5 }, "explorer = 5 is not an object" },
	{ { explorer = { colour = 1 }, plugins = {} }, "explorer.colour is unknown; plugins is unknown" },
	{ { lsp = { servers = { "taplo", "nope" } } }, 'lsp.servers: "nope" is unknown' },
	{ { terminal = { shell = "./evil" } }, "terminal.shell is ignored in a project file" },
	{ "{ not json", "not valid JSON, the file is skipped" },
	{ "", "not valid JSON, the file is skipped" },
	{ "[1]", "not a JSON object, the file is skipped" },
	{ '"text"', "not a JSON object, the file is skipped" },
}) do
	put(project_dir .. "/.dwpvim.json", case[1])
	child = start()
	child.wait('vim.api.nvim_exec2("messages", { output = true }).output ~= ""')
	local said = child.messages()
	h.eq(said:gsub("^.-/%.dwpvim%.json: ", ""), case[2], "the warning")
	h.eq({ get(child, "explorer.width"), get(child, "theme.variant"), get(child, "terminal.shell"), get(child, "git.signs") }, {
		40, "light", "", true,
	}, "the values below: " .. case[2])
	if case[2]:find("nope", 1, true) then
		h.eq(get(child, "lsp.servers"), { "taplo" }, "the servers that are known")
	end
	child.stop()
end
files({ explorer = { width = 1 } }, { explorer = { width = 2 } })
child = start()
child.wait('vim.api.nvim_exec2("messages", { output = true }).output:find("project") ~= nil')
h.eq(#vim.split(child.messages(), "\n"), 2, "the warnings of two files")
h.eq(get(child, "explorer.width"), 32, "the default after two invalid values")
child.stop()

-- 4. The reload reaches what is on screen.
files({ explorer = { width = 40 } }, nil)
child = start()
child.lua("_G.notes = {} vim.notify = function(message) notes[#notes + 1] = message end")
files({ explorer = { width = 44 }, theme = { variant = "light" } }, nil)
child.lua('vim.cmd("cd src") vim.cmd("DwpConfig reload")')
h.eq(child.lua("return notes"), { "The configuration was read again" }, "the message of a reload")
h.eq(child.lua('return vim.api.nvim_win_get_width(require("dwpvim.layout").dock())'), 44, "the explorer after a reload")
h.eq(child.lua("return { vim.g.colors_name, vim.o.background }"), { "dwp-light", "light" }, "the theme after a reload")
files(nil, { explorer = { width = 24 } })
child.lua('vim.cmd("DwpConfig reload")')
h.eq(get(child, "explorer.width"), 24, "the project is the folder Neovim started in")
h.eq(get(child, "theme.variant"), "dark", "a value that left the files")
put(project_dir .. "/.dwpvim.json", "{ broken")
child.lua('notes = {} vim.cmd("DwpConfig reload")')
h.eq(#child.lua("return notes"), 1, "the messages of a reload with a broken file")
h.eq(get(child, "explorer.width"), 32, "the values after that")
h.check(child.lua('return require("dwpvim.config").report()')[19] ~= nil, "the report has no warning")
child.lua('notes = {} vim.cmd("DwpConfig nonsense")')
h.eq(#child.lua("return notes"), 1, "an unknown argument")

-- 5. Edit opens the file of the editor directory.
child.lua('vim.cmd("DwpConfig edit")')
h.eq(child.lua("return vim.uv.fs_realpath(vim.fs.dirname(vim.api.nvim_buf_get_name(0)))"), editor_dir, "the file of :DwpConfig edit")
h.eq(child.lua('return vim.fn.expand("%:t")'), "dwpvim.json", "its name")
h.eq(child.messages():find("E%d+:"), nil, "an error message: " .. child.messages())
child.stop()

h.done()
