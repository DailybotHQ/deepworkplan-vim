-- Boot: the real configuration boots headless with nothing besides the own
-- runtime of Neovim, produces no error, and applies its options. The editor
-- was booted by tests/smoke/run.sh before this file ran.

local h = dofile("tests/smoke/harness.lua")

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

-- A stdpath list: a table, or a comma-separated string on older Neovim.
local function list(value)
	if type(value) == "string" then
		return vim.split(value, ",")
	end
	return type(value) == "table" and value or {}
end

-- Is `path` under a `pack/` directory other than the own pack/dist of Neovim?
local function foreign_pack(path, runtime)
	return path:find("/pack/", 1, true) ~= nil and not under(path, runtime .. "/pack/dist")
end

-- The run is hermetic: every stdpath directory lies under the scratch root
-- that tests/smoke/run.sh created, never in the user's own directories.
local root = vim.env.DWP_SMOKE_ROOT
h.check(
	type(root) == "string" and vim.fn.isdirectory(root) == 1,
	"DWP_SMOKE_ROOT is not a directory (%s): run this smoke through bash tests/smoke/run.sh",
	tostring(root)
)
local paths = {}
for _, name in ipairs({ "config", "data", "state", "cache", "log" }) do
	paths[name] = vim.fn.stdpath(name)
	h.check(under(paths[name], root), "stdpath(%s) is outside the scratch root: %s", name, paths[name])
end

-- The configuration directory is the repository.
h.check(vim.fn.filereadable(paths.config .. "/init.lua") == 1, "no init.lua in %s", paths.config)
h.eq(vim.fn.resolve(paths.config), vim.fn.resolve(vim.uv.cwd()), "the configuration directory")

-- 1. The runtime path. What Neovim calls its own is allowed: $VIMRUNTIME (with
-- its pack/dist), the directory of its bundled tree-sitter parsers (next to
-- the runtime), and the directories it lists by itself from $XDG_CONFIG_DIRS
-- and $XDG_DATA_DIRS. Then the configuration directory and the scratch
-- stdpath directories. Nothing else may be there.
local runtime = vim.env.VIMRUNTIME
h.check(type(runtime) == "string" and runtime ~= "", "$VIMRUNTIME is not set")
runtime = runtime or ""
local own = { runtime, vim.fn.fnamemodify(runtime, ":h:h:h") .. "/lib/nvim" }
local defaults = { paths.data .. "/site" }
vim.list_extend(defaults, list(vim.fn.stdpath("config_dirs")))
for _, dir in ipairs(list(vim.fn.stdpath("data_dirs"))) do
	defaults[#defaults + 1] = dir .. "/site"
end
local roots = { paths.config, vim.fn.resolve(paths.config), paths.data, paths.state, paths.cache }
vim.list_extend(roots, own)
vim.list_extend(roots, defaults)

local rtp = vim.opt.runtimepath:get()
h.check(#rtp > 0, "the runtime path is empty")
local saw_runtime, saw_config = false, false
for _, path in ipairs(rtp) do
	saw_runtime = saw_runtime or under(path, runtime)
	saw_config = saw_config or under(path, paths.config)
	h.check(
		below_any(path, roots),
		"runtime path outside the own runtime of Neovim, the configuration directory and the scratch directories: %s",
		path
	)
	h.check(not foreign_pack(path, runtime), "runtime path under a pack directory: %s", path)
end
h.check(saw_runtime, "the own runtime of Neovim is not on the runtime path")
h.check(saw_config, "the configuration directory is not on the runtime path")

-- 2. What was sourced: nothing outside the same roots, and nothing from a
-- pack directory other than the own pack/dist of Neovim.
local sourced = 0
for _, line in ipairs(vim.split(vim.api.nvim_exec2("scriptnames", { output = true }).output, "\n", { plain = true })) do
	local path = line:match("^%s*%d+: (.+)$")
	if path then
		path = vim.fn.expand(path) -- :scriptnames shortens the home directory to ~
		sourced = sourced + 1
		h.check(below_any(path, roots), "sourced from outside the own runtime and the configuration: %s", path)
		h.check(not foreign_pack(path, runtime), "sourced from a pack directory: %s", path)
	end
end
h.check(sourced > 0, "nothing was sourced")

-- 3. No error message was produced. Read before anything is printed, so
-- that only the messages of the boot are seen.
local errors = 0
for line in vim.api.nvim_exec2("messages", { output = true }).output:gmatch("[^\n]+") do
	if line:match("^E%d+:") or line:match("^Error in ") or line:find("stack traceback", 1, true) then
		errors = errors + 1
		h.check(false, "error message after boot: %s", line)
	end
end
h.check(errors == 0, "%d error message(s) after boot", errors)

-- 4. The options are applied (the list mirrors lua/dwpvim/options.lua).
local options = {
	number = true,
	splitbelow = true,
	splitright = true,
	ignorecase = true,
	smartcase = true,
	swapfile = false,
	writebackup = false,
	statusline = "%!v:lua.require'dwpvim.statusline'.line()",
	tabline = "%!v:lua.require'dwpvim.tabline'.line()",
	showtabline = 0,
	showmode = false,
	signcolumn = "yes"
}
for name, want in pairs(options) do
	h.eq(vim.o[name], want, "option " .. name)
end
for _, name in ipairs({ "number", "signcolumn" }) do
	h.eq(vim.wo[name], options[name], "option " .. name .. " of the current window")
end
h.eq(vim.bo.swapfile, false, "swapfile of the current buffer")

-- 5. Nothing beyond the boot chain was loaded: no feature module of the
-- editor, and no Lua module outside Neovim, its standard library and dwpvim.
local boot_chain = {
	dwpvim = true,
	["dwpvim.options"] = true,
	["dwpvim.config"] = true,
	["dwpvim.keys"] = true,
	["dwpvim.theme"] = true,
	["dwpvim.palette"] = true,
}
local standard = {
	_G = true,
	bit = true,
	coroutine = true,
	debug = true,
	io = true,
	jit = true,
	["jit.opt"] = true,
	lpeg = true,
	luv = true,
	math = true,
	mpack = true,
	os = true,
	package = true,
	string = true,
	["string.buffer"] = true,
	table = true,
}
for name in pairs(package.loaded) do
	if name:sub(1, 6) == "dwpvim" then
		h.check(boot_chain[name] == true, "a module beyond the boot chain is loaded at boot: %s", name)
	elseif name ~= "vim" and name:sub(1, 4) ~= "vim." and not standard[name] then
		h.check(false, "a module outside Neovim and dwpvim is loaded at boot: %s", name)
	end
end
for name in pairs(boot_chain) do
	h.check(package.loaded[name] ~= nil, "the boot chain did not load %s", name)
end
h.eq(
	package.loaded["dwpvim.config"].files.editor,
	paths.config .. "/dwpvim.json",
	"the configuration file of the editor directory"
)

-- 6. The health module agrees on the two facts it reports.
local health = require("dwpvim.health")
h.eq(health.foreign_paths(), {}, "runtime paths the health module reports as outside")
h.eq(health.sourced_from_pack(), {}, "files the health module reports as sourced from a pack directory")

-- 7. A package that another setup left in the data directory does not start:
-- version 1 kept its plugins there.
local data = h.scratch()
vim.fn.mkdir(data .. "/nvim/site/pack/pckr/start/old/plugin", "p")
vim.fn.writefile({ "let g:old_package = 1" }, data .. "/nvim/site/pack/pckr/start/old/plugin/old.vim")
local child = h.child({ cwd = h.scratch(), env = { XDG_DATA_HOME = data } })
h.check(child.lua("return vim.g.old_package == nil"), "a package of the data directory started")
child.stop()

-- 8. The check that closes an installation, in the same words as install.sh.
local CHECK = [[lua if not pcall(function() require("dwpvim.health").self_check() end) then vim.cmd("cquit 1") end]]
h.check(table.concat(vim.fn.readfile("install.sh"), "\n"):find(CHECK, 1, true) ~= nil, "install.sh runs another check")
local function self_check(...)
	local command = { vim.v.progpath, "--headless", ... }
	vim.list_extend(command, { "-c", CHECK })
	return vim.system(command, { cwd = h.scratch(), text = true }):wait(20000)
end
h.eq(self_check().code, 0, "the status of the self-check: " .. self_check().stderr)
local broken = self_check("--cmd", "lua package.preload['dwpvim.tabline'] = function() error('planted') end")
h.eq(broken.code, 1, "the status of the self-check with a broken module")
h.check(broken.stderr:find("planted", 1, true) ~= nil, "the self-check does not say what broke: %s", broken.stderr)

h.done()
