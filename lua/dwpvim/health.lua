-- :checkhealth dwpvim - the report of DeepWorkPlan Vim on the editor it runs
-- in: the runtime paths (there must be none besides the own runtime of
-- Neovim and the configuration directory, and nothing may come from a pack
-- directory), the tools it can reach, and the configuration in effect.

local config = require("dwpvim.config")

local health = {}

-- The tools the editor reaches for, and what it does without them.
local tools = {
	{ name = "git", need = "the git review needs it" },
	{ name = "rg", need = "without it the project search and the file listing use the built-in walk" },
	{ name = "fd", need = "without it the file listing uses the built-in walk" },
}

-- Is `path` the directory `root`, or below it?
local function under(path, root)
	return path == root or path:sub(1, #root + 1) == root .. "/"
end

-- Is `path` below any of the roots?
local function below_any(path, roots)
	return vim.iter(roots):any(function(root)
		return root ~= nil and under(path, root)
	end)
end

-- The directory from which this Neovim loads the tree-sitter parsers it
-- ships with: next to its runtime, outside $VIMRUNTIME.
function health.parser_dir()
	local runtime = vim.env.VIMRUNTIME
	if not runtime or runtime == "" then
		return nil
	end
	return vim.fn.fnamemodify(runtime, ":h:h:h") .. "/lib/nvim"
end

-- The directories Neovim lists by itself besides its runtime and the
-- configuration: the site directory of the user, and the directories that
-- come from $XDG_CONFIG_DIRS and $XDG_DATA_DIRS.
local function default_dirs()
	local dirs = {}
	local data = vim.fn.stdpath("data")
	if data ~= "" then
		dirs[#dirs + 1] = data .. "/site"
	end
	for _, dir in ipairs(vim.fn.stdpath("config_dirs") or {}) do
		dirs[#dirs + 1] = dir
	end
	for _, dir in ipairs(vim.fn.stdpath("data_dirs") or {}) do
		dirs[#dirs + 1] = dir .. "/site"
	end
	return dirs
end

--- The runtime paths outside the own runtime of Neovim, the configuration
--- directory and the directories Neovim lists by itself.
---@return string[]
function health.foreign_paths()
	local own = { vim.env.VIMRUNTIME, health.parser_dir() }
	local config_dir = vim.fn.stdpath("config")
	local out = {}
	for _, path in ipairs(vim.api.nvim_list_runtime_paths()) do
		local inside = below_any(path, own) or under(path, config_dir) or below_any(path, default_dirs())
		if not inside then
			out[#out + 1] = path
		end
	end
	return out
end

--- The directories Neovim lists by itself that exist on disk: a system or a
--- terminal may ship runtime files there.
---@return string[]
function health.default_paths()
	local out = {}
	for _, path in ipairs(vim.api.nvim_list_runtime_paths()) do
		if vim.fn.isdirectory(path) == 1 and below_any(path, default_dirs()) then
			out[#out + 1] = path
		end
	end
	return out
end

-- The files sourced so far: the paths of :scriptnames.
local function sourced()
	local out = {}
	local output = vim.api.nvim_exec2("scriptnames", { output = true }).output
	for path in output:gmatch("%d+: ([^\n]+)") do
		out[#out + 1] = vim.fn.expand(path)
	end
	return out
end

--- The files sourced from a directory under a `pack/` path that is not the
--- own `pack/dist` of Neovim.
---@return string[]
function health.sourced_from_pack()
	local dist = vim.env.VIMRUNTIME .. "/pack/dist"
	local out = {}
	for _, path in ipairs(sourced()) do
		if path:find("/pack/", 1, true) and not under(path, dist) then
			out[#out + 1] = path
		end
	end
	return out
end

local function report_runtime()
	vim.health.start("runtime")
	local foreign = health.foreign_paths()
	if #foreign == 0 then
		vim.health.ok("runtime paths: the own runtime of Neovim and the configuration directory only")
	end
	for _, path in ipairs(foreign) do
		local exists = vim.fn.isdirectory(path) == 1
		vim.health.warn(
			("runtime path outside the own runtime of Neovim and the configuration directory: %s%s"):format(
				path,
				exists and "" or " (not on disk)"
			)
		)
	end
	for _, path in ipairs(health.default_paths()) do
		vim.health.info(("runtime directory of the system or the terminal: %s"):format(path))
	end
	local pack = health.sourced_from_pack()
	if #pack == 0 then
		vim.health.ok("nothing sourced from a pack directory")
	end
	for _, path in ipairs(pack) do
		vim.health.error(("sourced from a pack directory: %s"):format(path))
	end
end

local function report_tools()
	vim.health.start("tools")
	for _, tool in ipairs(tools) do
		local path = vim.fn.exepath(tool.name)
		if path == "" and tool.name == "fd" then
			path = vim.fn.exepath("fdfind") -- its name in Debian
		end
		if path ~= "" then
			vim.health.ok(("%s: %s"):format(tool.name, path))
		elseif tool.name == "git" then
			vim.health.error(("git not found; %s"):format(tool.need))
		else
			vim.health.warn(("%s not found; %s"):format(tool.name, tool.need))
		end
	end
end

local function report_servers()
	vim.health.start("language servers")
	for _, server in ipairs(require("dwpvim.lsp").status()) do
		local command = server.row.command[1]
		if server.found then
			vim.health.ok(("%s: %s"):format(server.name, vim.fn.exepath(command)))
		else
			vim.health.info(("%s: `%s` not found; install it with: %s"):format(server.name, command, server.row.install))
		end
	end
end

-- Every dotted key of a table of tables, with its value. A list is a leaf.
local function flatten(prefix, table_, out)
	local names = {}
	for name in pairs(table_) do
		names[#names + 1] = name
	end
	table.sort(names)
	for _, name in ipairs(names) do
		local path = prefix == "" and name or prefix .. "." .. name
		local value = table_[name]
		local nested = false
		if type(value) == "table" then
			for subkey in pairs(value) do
				if type(subkey) == "string" then
					nested = true
					break
				end
			end
		end
		if nested then
			flatten(path, value, out)
		else
			out[#out + 1] = { path = path, value = value }
		end
	end
end

local function report_config()
	vim.health.start("configuration")
	vim.health.info(("editor file: %s"):format(config.files.editor or "none"))
	vim.health.info(("project file: %s"):format(config.files.project or "none"))
	local flat = {}
	flatten("", config.all(), flat)
	for _, entry in ipairs(flat) do
		local shown = vim.inspect(entry.value, { newline = " ", indent = "" })
		vim.health.info(("%s = %s"):format(entry.path, shown))
	end
end

--- The report `:checkhealth dwpvim` shows.
function health.check()
	report_runtime()
	report_tools()
	report_servers()
	report_config()
end

-- What went wrong in this start: errors in the messages, errors in the report.
local function problems()
	local messages = vim.api.nvim_exec2("messages", { output = true }).output
	local found = vim.tbl_filter(function(line)
		return line:find("^E%d+:") ~= nil or line:find("^Error ") ~= nil or line:find("stack traceback", 1, true) ~= nil
	end, vim.split(messages, "\n"))
	vim.cmd("checkhealth dwpvim")
	local report = vim.api.nvim_buf_get_lines(0, 0, -1, false)
	if not vim.iter(report):any(function(line)
		return line:find("runtime paths", 1, true) ~= nil
	end) then
		found[#found + 1] = "the health report is empty"
	end
	for _, line in ipairs(report) do
		if line:find("ERROR", 1, true) then
			found[#found + 1] = vim.trim(line)
		end
	end
	return found
end

--- The check that closes an installation: let the editor start to its end,
--- then leave with status 0, or print what is wrong and leave with status 1.
--- It is called from the command line of a headless Neovim, before VimEnter.
function health.self_check()
	local function finish()
		local ok, found = pcall(problems)
		if not ok then
			found = { tostring(found) }
		end
		if #found == 0 then
			vim.cmd("qall!")
		end
		io.stderr:write(table.concat(found, "\n") .. "\n")
		vim.cmd("cquit 1")
	end
	-- The features that start after the first frame get a moment.
	local function started()
		vim.defer_fn(finish, 200)
	end
	local check = { once = true, desc = "Check this installation and leave", callback = started }
	vim.api.nvim_create_autocmd("VimEnter", check)
end

return health
