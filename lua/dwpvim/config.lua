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

--- The values in effect: the defaults until the first load(), then their
--- merge with the files that were read.
config.values = config.defaults

--- The files of the last load(): `editor` and `project` hold the path of a
--- file that was read, or nil.
config.files = {}

--- The project of the last load(): the working directory Neovim started in.
config.project = nil

-- Does the table hold a JSON object: keys are strings, and no array part?
local function is_object(value)
	local object = type(value) == "table" and #value == 0
	if object then
		for key in pairs(value) do
			if type(key) ~= "string" then
				object = false
				break
			end
		end
	end
	return object
end

-- Merge `layer` into `base`, key by key at every depth. A list replaces the
-- list below it; it is never merged item by item. Returns `base`.
local function merge(base, layer)
	for key, value in pairs(layer) do
		if type(key) == "string" and key:sub(1, 1) ~= "$" then
			if is_object(value) and is_object(base[key]) then
				merge(base[key], value)
			else
				base[key] = value
			end
		end
	end
	return base
end

-- Read one layer: the table of the file at `path`, or nil when there is no
-- such file or it holds no JSON object.
local function read(path)
	local file = io.open(path, "r")
	if not file then
		return nil
	end
	local text = file:read("*a")
	file:close()
	local ok, object = pcall(vim.json.decode, text)
	if not ok or not is_object(object) then
		return nil
	end
	return object
end

-- Merge one file into the values in effect and remember it.
local function load_file(name, path)
	local layer = read(path)
	if layer then
		merge(config.values, layer)
		config.files[name] = path
	end
end

--- Read the layers and leave their merge in `config.values`.
function config.load()
	config.values = vim.deepcopy(config.defaults)
	config.files = {}
	config.project = vim.uv.cwd()
	local editor = vim.fn.stdpath("config")
	load_file("editor", editor .. "/dwpvim.json")
	if config.project then
		load_file("project", config.project .. "/.dwpvim.json")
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

return config
