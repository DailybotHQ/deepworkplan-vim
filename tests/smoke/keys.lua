-- Keys: the Live table of docs/KEYBINDINGS.md and the live global mappings of
-- the editor are the same, and the mapping index lists them. The editor was
-- booted by tests/smoke/run.sh before this file ran.

local h = dofile("tests/smoke/harness.lua")

local keys = package.loaded["dwpvim.keys"]
h.check(keys ~= nil, "dwpvim.keys is not loaded: the boot chain did not register the mappings")
if not keys then
	h.done()
end

-- A key sequence in one comparable form: no spaces between the keys, SPC as
-- <Space>, and lower-case inside every <...>, so that `SPC h h`, <Space>hh,
-- <C-p> and <C-P> agree.
local function norm(notation)
	local compact = notation:gsub("%s+", ""):gsub("<lt>", "<")
	return (compact:gsub("^SPC", "<Space>"):gsub("<([^<>]*)>", function(inner)
		return "<" .. inner:lower() .. ">"
	end))
end

-- The mode of a live mapping as the document writes it.
local function document_mode(mode)
	if mode == "x" or mode == "s" or mode == "v" then
		return "v"
	end
	return mode
end

-- The rows of the Live table of the document.
local function live_rows()
	local file = assert(io.open("docs/KEYBINDINGS.md", "r"))
	local text = file:read("*a")
	file:close()
	local section = text:match("## Live mappings\n(.-)\n## ")
	h.check(section ~= nil, "no `## Live mappings` section in docs/KEYBINDINGS.md")
	local rows = {}
	for line in (section or ""):gmatch("[^\n]+") do
		local mode, notated, action = line:match("^| ([%w ]+) | `([^`]+)` | (.-) | [%w%.]+ |$")
		if notated then
			rows[#rows + 1] = { mode = mode, keys = notated, desc = action }
		elseif line:match("^| [%w ]+ | `") then
			h.check(false, "a row of the Live table does not parse: %s", line)
		end
	end
	return rows
end

-- The live global mappings with a description that the editor registered:
-- keyed by "mode|keys" in the notation of the document.
local function editor_mappings()
	local out = {}
	for _, map in ipairs(vim.api.nvim_get_keymap("")) do
		local desc = map.desc
		local own = type(desc) == "string" and desc ~= "" and not keys.builtin[map.mode .. "\0" .. map.lhsraw .. "\0" .. desc]
		if own then
			local key = document_mode(map.mode) .. "|" .. norm(vim.fn.keytrans(map.lhsraw))
			out[key] = { desc = desc, callback = map.callback }
		end
	end
	return out
end

local rows = live_rows()
local live = editor_mappings()
h.check(#rows > 0, "the Live table of docs/KEYBINDINGS.md has no row")
h.check(next(live) ~= nil, "the editor registered no global mapping with a description")

-- 1. Every row of the Live table is a live global mapping, in each of its
-- modes, with exactly that description.
local wanted = {} -- "mode|keys" -> description
for _, row in ipairs(rows) do
	for mode in row.mode:gmatch("%S+") do
		local key = mode .. "|" .. norm(row.keys)
		wanted[key] = row.desc
		local map = live[key]
		h.check(map ~= nil, "the row `%s` of the Live table is not a live mapping in mode %s", row.keys, mode)
		if map then
			h.eq(map.desc, row.desc, "the description of `" .. row.keys .. "` in mode " .. mode)
		end
	end
end

-- 2. Every live global mapping of the editor with a description is a row of
-- the Live table. The mappings Neovim ships with are not rows; the
-- buffer-local mappings of a surface are not rows either.
for key, map in pairs(live) do
	h.check(wanted[key] ~= nil, "a live global mapping is not a row of the Live table: %s", key)
	if wanted[key] then
		h.eq(map.desc, wanted[key], "the description of the live mapping " .. key)
	end
end

-- 3. The keys table holds the same rows, and each live mapping is the
-- callback of its row: every chord is registered from the table.
local table_rows = {} -- "mode|keys" -> row
for _, row in ipairs(keys.rows) do
	h.check(type(row.desc) == "string" and row.desc ~= "", "a row of the keys table has no description")
	h.check(type(row.callback) == "function", "a row of the keys table has no callback")
	for mode in row.mode:gmatch("%S+") do
		table_rows[mode .. "|" .. norm(row.keys)] = row
	end
end
for key in pairs(wanted) do
	h.check(table_rows[key] ~= nil, "the row %s of the Live table is not in the keys table", key)
end
for key, row in pairs(table_rows) do
	h.check(wanted[key] ~= nil, "the keys table has a row that is not in the Live table: %s", key)
	if wanted[key] then
		h.eq(row.desc, wanted[key], "the description of the keys table row " .. key)
	end
end
for key, map in pairs(live) do
	local row = table_rows[key]
	h.check(row ~= nil and row.callback == map.callback, "the live mapping %s is not registered through the keys table", key)
end

-- 4. The mapping index: SPC h h and SPC ? list every live mapping through the
-- picker, and choosing one runs it.
for _, chord in ipairs({ "<Space>hh", "<Space>?" }) do
	-- The picker starts insert mode, which a synchronous feedkeys() would wait
	-- in for ever: call what the chord is mapped to.
	vim.fn.maparg(chord, "n", false, true).callback()
	local open = package.loaded["dwpvim.picker"] and package.loaded["dwpvim.picker"].current
	h.check(open ~= nil, "%s did not open the mapping index", chord)
	if open then
		local lines = vim.tbl_map(open.format, open.items)
		h.eq(#lines, #vim.tbl_keys(live), "the rows of the mapping index")
		for _, row in ipairs(rows) do
			for mode in row.mode:gmatch("%S+") do
				local found = vim.iter(lines):any(function(line)
					return vim.startswith(line, row.keys .. " ")
						and vim.endswith(line, " " .. row.desc)
						and line:find(" " .. mode .. " ", #row.keys, true) ~= nil
				end)
				h.check(found, "the mapping index has no line for `%s` in mode %s", row.keys, mode)
			end
		end
		open:close()
	end
end
local theme = require("dwpvim.theme")
local variant = theme.variant
keys.index()
local index = require("dwpvim.picker").current
for i, match in ipairs(index.matches) do
	if index.items[match.index].desc == "Toggle the theme variant" then
		index.index = i
	end
end
index:choose("edit")
vim.api.nvim_feedkeys("", "x", false)
h.check(theme.variant ~= variant, "choosing a mapping in the index did not run it")

h.done()
