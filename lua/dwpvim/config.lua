-- The configuration of DeepWorkPlan Vim: the built-in defaults, the two JSON
-- files and the merge. A later layer wins: the defaults, then dwpvim.json in
-- the editor directory (the Neovim configuration directory), then
-- .dwpvim.json in the project (the working directory Neovim started in).
--
-- Tables merge key by key at every depth; a list, a string, a number or a
-- boolean replaces the value above it as a whole. A key whose name starts
-- with "$" is documentation and is ignored. A file that does not exist,
-- cannot be read or does not hold a JSON object is skipped; the layers below
-- and above it still apply, so nothing in a configuration file can stop the
-- editor from starting.
--
-- The schema, with the meaning of every key, is docs/CONFIGURATION.md.

local config = {}

--- The built-in defaults: every key of the schema at its default value.
config.defaults = {
	explorer = {
		auto_open = "always",
		width = 32,
		ignore = {},
		show_hidden = false,
		follow = true,
	},
	theme = { variant = "dark" },
	picker = { preview = true, max_results = 200, recent_size = 100 },
	lsp = {
		-- Every server of the registry (lua/dwpvim/lsp/servers.lua).
		servers = {
			"lua_ls", "ts_ls", "jsonls", "yamlls", "taplo",
			"marksman", "dockerls", "rust_analyzer", "jedi_language_server",
		},
		diagnostics = { signs = true, virtual_text = true, underline = true },
	},
	git = { signs = true },
	terminal = { shell = "" },
}

-- The schema: for every key what it takes, in words, and the test.
local function one_of(...)
	local choices = { ... }
	return {
		words = "one of " .. table.concat(choices, ", "),
		test = function(value)
			return vim.tbl_contains(choices, value)
		end,
	}
end
local function whole(from, to)
	return {
		words = ("a whole number from %d to %d"):format(from, to),
		test = function(value)
			return type(value) == "number" and value % 1 == 0 and value >= from and value <= to
		end,
	}
end
local switch = {
	words = "true or false",
	test = function(value)
		return type(value) == "boolean"
	end,
}
local text = {
	words = "a text",
	test = function(value)
		return type(value) == "string"
	end,
}
-- A list of texts; `known` limits them, and a stranger is dropped on its own.
local function list(known)
	return {
		words = "a list of texts",
		known = known,
		test = function(value)
			return vim.islist(value) and getmetatable(value) == nil and vim.iter(value):all(function(item)
				return type(item) == "string"
			end)
		end,
	}
end
local schema = {
	["explorer.auto_open"] = one_of("always", "no_args", "never"),
	["explorer.width"] = whole(20, 120),
	["explorer.ignore"] = list(),
	["explorer.show_hidden"] = switch,
	["explorer.follow"] = switch,
	["theme.variant"] = one_of("dark", "light"),
	["picker.preview"] = switch,
	["picker.max_results"] = whole(10, 1000),
	["picker.recent_size"] = whole(10, 1000),
	["lsp.servers"] = list(config.defaults.lsp.servers),
	["lsp.diagnostics.signs"] = switch,
	["lsp.diagnostics.virtual_text"] = switch,
	["lsp.diagnostics.underline"] = switch,
	["git.signs"] = switch,
	["terminal.shell"] = text,
}

-- What a project may not set. Its file comes with the repository, so a key
-- that names a program to run is for the person at the keyboard only.
local personal = { ["terminal.shell"] = true }

--- The values in effect: the defaults until the first load(), then their
--- merge with the files that were read.
config.values = config.defaults

--- The files of the last load(): `editor` and `project` hold the path of a
--- file that was read, or nil.
config.files = {}

--- Where a value comes from: dotted key -> "editor" or "project"; a key that
--- is not here has its default.
config.sources = {}

--- The warnings of the last load(), one line per file.
config.warnings = {}

--- The project: the working directory Neovim started in.
config.project = nil

local function short(value)
	local shown = vim.inspect(value, { newline = " ", indent = "" })
	return #shown > 60 and shown:sub(1, 57) .. "..." or shown
end

-- Merge the object `layer` into the values at `prefix`. What does not fit the
-- schema goes to `problems`, in words.
local function merge(base, layer, prefix, name, problems)
	local keys = vim.tbl_filter(function(key)
		return key:sub(1, 1) ~= "$"
	end, vim.tbl_keys(layer))
	table.sort(keys)
	for _, key in ipairs(keys) do
		local path, value = prefix .. key, layer[key]
		local rule = schema[path]
		if rule then
			if personal[path] and name == "project" then
				problems[#problems + 1] = path .. " is ignored in a project file"
			elseif not rule.test(value) then
				problems[#problems + 1] = ("%s = %s is not %s"):format(path, short(value), rule.words)
			else
				if rule.known then
					value = vim.tbl_filter(function(item)
						local known = vim.tbl_contains(rule.known, item)
						if not known then
							problems[#problems + 1] = ("%s: %s is unknown"):format(path, short(item))
						end
						return known
					end, value)
				end
				base[key] = value
				config.sources[path] = name
			end
		elseif type(base[key]) ~= "table" then
			problems[#problems + 1] = path .. " is unknown"
		elseif type(value) ~= "table" or (vim.islist(value) and next(value) ~= nil) then
			problems[#problems + 1] = ("%s = %s is not an object"):format(path, short(value))
		else
			merge(base[key], value, path .. ".", name, problems)
		end
	end
end

local MOST_BYTES = 1024 * 1024

-- Merge one file into the values in effect and remember it.
local function load_file(name, path)
	local stat = vim.uv.fs_stat(path)
	if stat and (stat.type ~= "file" or stat.size > MOST_BYTES) then
		-- A device or a pipe would never end.
		config.warnings[#config.warnings + 1] = vim.fn.fnamemodify(path, ":~") .. ": not a settings file, it is skipped"
		return
	end
	local file = stat and io.open(path, "r")
	if not file then
		return
	end
	local content = file:read("*a")
	file:close()
	local ok, object = pcall(vim.json.decode, content or "")
	local problems = {}
	if not ok then
		problems[1] = "not valid JSON, the file is skipped"
	elseif type(object) ~= "table" or (vim.islist(object) and next(object) ~= nil) then
		problems[1] = "not a JSON object, the file is skipped"
	else
		config.files[name] = path
		merge(config.values, object, "", name, problems)
	end
	if #problems > 0 then
		config.warnings[#config.warnings + 1] = vim.fn.fnamemodify(path, ":~") .. ": " .. table.concat(problems, "; ")
	end
end

--- The file of the editor directory, whether it exists or not.
---@return string
function config.editor_file()
	return vim.fn.stdpath("config") .. "/dwpvim.json"
end

--- Read the layers and leave their merge in `config.values`.
function config.load()
	config.values = vim.deepcopy(config.defaults)
	config.files, config.sources, config.warnings = {}, {}, {}
	config.project = config.project or vim.uv.cwd()
	load_file("editor", config.editor_file())
	if config.project then
		load_file("project", config.project .. "/.dwpvim.json")
	end
end

--- Say the warnings of the last load(), one message per file.
function config.warn()
	for _, warning in ipairs(config.warnings) do
		vim.notify(warning, vim.log.levels.WARN)
	end
end

--- Read the files again and hand the values to every module that is loaded and
--- keeps something of them: its configure() is called.
function config.reload()
	config.load()
	config.warn()
	for name, module in pairs(package.loaded) do
		if vim.startswith(name, "dwpvim.") and type(module) == "table" and type(module.configure) == "function" then
			module.configure()
		end
	end
end

--- The value in effect at a dotted key, such as "explorer.width"; nil when
--- the key does not exist.
---@param path string
---@return any
function config.get(path)
	local node = config.values
	for key in path:gmatch("[^%.]+") do
		if type(node) ~= "table" then
			return nil
		end
		node = node[key]
	end
	return node
end

--- The table in effect: the defaults merged with the files that were read.
--- Read from it; never write into it.
---@return table
function config.all()
	return config.values
end

--- The lines of :DwpConfig: every value with its source, then the warnings.
---@return string[]
function config.report()
	local paths = vim.tbl_keys(schema)
	table.sort(paths)
	local lines = vim.tbl_map(function(path)
		local value = vim.json.encode(config.get(path))
		return ("%-28s %-9s %s"):format(path, config.sources[path] or "default", value)
	end, paths)
	lines[#lines + 1] = ""
	for _, name in ipairs({ "editor", "project" }) do
		local path = config.files[name]
		lines[#lines + 1] = ("%-9s %s"):format(name, path and vim.fn.fnamemodify(path, ":~") or "no file")
	end
	if #config.warnings > 0 then
		lines[#lines + 1] = ""
		vim.list_extend(lines, config.warnings)
	end
	return lines
end

--- What :DwpConfig does: show without an argument, or "edit" or "reload".
---@param action string
function config.command(action)
	if action == "" then
		require("dwpvim.float").open(config.report(), { title = "Configuration", name = "config" })
	elseif action == "edit" then
		require("dwpvim.layout").open_file(config.editor_file())
	elseif action == "reload" then
		config.reload()
		if #config.warnings == 0 then
			vim.notify("The configuration was read again", vim.log.levels.INFO)
		end
	else
		vim.notify("DwpConfig: edit, reload, or nothing to show the values", vim.log.levels.ERROR)
	end
end

return config
