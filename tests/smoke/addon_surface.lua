-- addon/surface.json: every claim is checked against this tree.

local h = dofile("tests/smoke/harness.lua")

local function text(path)
	local there, lines = pcall(vim.fn.readfile, path)
	return there and table.concat(lines, "\n") or ""
end
local ok, surface = pcall(vim.json.decode, text("addon/surface.json"))
h.check(ok, "addon/surface.json is no JSON")
if not ok then
	h.done()
end
local install, detect = surface.install, surface.detect
local installer, uninstaller = text("install.sh"), text("uninstall.sh")

-- 1. One version, everywhere: the surface, the installer and the changelog.
local version = surface.version
h.check(version:match("^v%d+%.%d+%.%d+$") ~= nil, "not a release: %s", version)
h.eq(surface.interface, 2, "the interface")
h.eq(install.ref, version, "install.ref")
h.eq(installer:match('\nRELEASE_REF="([^"]+)"'), version, "RELEASE_REF of install.sh")
h.eq(installer:match("installer for release (v[%d.]+)%.\n"), version, "the release in the header of install.sh")
h.eq(text("CHANGELOG.md"):match("\n## %[(v[^%]]+)%] %- %d%d%d%d%-%d%d%-%d%d\n"), version, "the newest release of CHANGELOG.md")
for _, file in ipairs({ "install.sh", "addon/surface.json" }) do
	for found in text(file):gmatch("deepworkplan%-vim/releases/download/(v[%d.]+)/") do
		h.eq(found, version, "a release address in " .. file)
	end
	for found in text(file):gmatch("%-%-branch (v[%d.]+)") do
		h.eq(found, version, "a clone in " .. file)
	end
	for found in text(file):gmatch("bash install%.sh %-%-version ([%d.]+)") do
		h.eq("v" .. found, version, "a command in " .. file)
	end
end
h.check(install.script.url:find("/" .. version .. "/install.sh", 1, true) ~= nil, "script.url is another release")

-- It is never older than a release that exists, and at a tag it is that tag.
local function git(...)
	local run = vim.system({ "git", ... }, { text = true }):wait(10000)
	return run.code == 0 and vim.split(vim.trim(run.stdout), "\n", { trimempty = true }) or {}
end
for _, tag in ipairs(git("tag", "--merged", "HEAD", "--list", "v*")) do
	local released = tag:match("^v%d+%.%d+%.%d+$") and vim.version.parse(tag)
	h.check(not released or vim.version.le(released, version), "%s is released already", tag)
end
for _, tag in ipairs(git("tag", "--points-at", "HEAD", "--list", "v*")) do
	h.check(not tag:match("^v%d+%.%d+%.%d+$") or tag == version, "HEAD is %s", tag)
end

-- 2. The installer is the one the checksum is of. The bytes, not the lines.
local file = assert(io.open("install.sh", "rb"))
h.eq(vim.fn.sha256(file:read("*a")), install.script.sha256, "the sha256 of install.sh")
file:close()

-- 3. The detection is the one of the scripts.
h.check(#detect.identity_files >= 2, "no identity files")
for _, path in ipairs(detect.identity_files) do
	h.check(vim.uv.fs_stat(path) ~= nil, "an identity file that is not here: %s", path)
	h.check(installer:find('"$1/' .. path .. '"', 1, true) ~= nil, "install.sh does not look at %s", path)
end
for _, path in ipairs(detect.version_1_identity_files) do
	h.check(vim.uv.fs_stat(path) == nil, "a file of version 1 is here: %s", path)
	h.check(installer:find('"$1/' .. path .. '"', 1, true) ~= nil, "install.sh does not look at %s", path)
end
h.check(vim.uv.fs_stat(detect.surface_file) ~= nil, "surface_file is not here")
h.check(uninstaller:find(detect.config_dir.override_env, 1, true) ~= nil, "uninstall.sh ignores the override")

-- 4. Every option exists, with its environment twin, and none is missing.
for option, variable in pairs(install.options) do
	h.check(installer:find("\n  " .. option .. " ", 1, true) ~= nil, "the usage has no %s", option)
	h.check(installer:find("${" .. variable .. ":-", 1, true) ~= nil, "install.sh does not read %s", variable)
end
for option in installer:match("<<'USAGE'\n(.-)\nUSAGE"):gmatch("\n  (%-%-[%l-]+)") do
	h.check(install.options[option] ~= nil, "the surface does not name %s", option)
end
for option in install.container.command:gmatch("%-%-[%l-]+") do
	h.check(install.options[option] ~= nil, "the container command has an unknown option %s", option)
end
h.check(installer:find('BACKUP_DIR="' .. install.consent.backup_dir:gsub("^~", "$HOME") .. '"', 1, true) ~= nil, "another backup directory")
h.eq(install.uninstall:match("<config_dir>/(.+)$"), "uninstall.sh", "the uninstaller")
h.check(uninstaller ~= "", "uninstall.sh is not here")

-- 5. The license and the minimum of Neovim.
local license = { ["GPL-3.0"] = "GNU GENERAL PUBLIC LICENSE", ["MIT"] = "MIT License" }
h.check(text("LICENSE"):find(license[surface.license] or "\0", 1, true) ~= nil, "LICENSE is not %s", surface.license)
h.check(installer:find("version_gt " .. surface.requires.neovim:match("[%d.]+$") .. ".0 ", 1, true) ~= nil, "install.sh wants another Neovim")

-- 6. Every feature ships: its keys are mapped, its commands are defined.
local keys = {}
for _, row in ipairs(require("dwpvim.keys").rows) do
	keys[row.keys:gsub("<Space>", "<Leader>")] = true
end
local buffer_keys = text("lua/dwpvim/lsp.lua")
local commands = vim.api.nvim_get_commands({})
local named, ids = {}, {}
h.check(#surface.features > 0, "no features")
for _, feature in ipairs(surface.features) do
	h.check(not ids[feature.id], "a feature twice: %s", feature.id)
	ids[feature.id] = true
	h.check(feature.summary ~= "" and feature.since:match("^v%d+%.%d+%.%d+$") ~= nil, "%s has no summary or no version", feature.id)
	for _, key in ipairs(feature.keys) do
		local there = keys[key] or buffer_keys:find('"' .. key:gsub("<Leader>", "<Space>") .. '"', 1, true) ~= nil
		h.check(there, "%s: %s is not mapped", feature.id, key)
	end
	for _, command in ipairs(feature.commands) do
		named[command] = true
		h.check(commands[command] ~= nil, "%s: :%s is not defined", feature.id, command)
	end
end
for command in pairs(commands) do
	h.check(not command:match("^Dwp") or named[command], "no feature names :%s", command)
end

-- 7. Version 2 reads no plan.
h.eq(vim.tbl_count(surface.capabilities), 0, "capabilities")
h.check(not ids.plan_browser and not ids.orchestra_lanes, "a plan surface that does not ship")

h.done()
