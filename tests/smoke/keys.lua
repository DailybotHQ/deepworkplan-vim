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
	local compact = notation:gsub("%s+", "")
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

-- 4. The mapping index: SPC h h opens a scratch, unlisted, read-only buffer
-- with one line per mapping, and q closes its window.
local index = "dwpvim://mappings"
local windows = #vim.api.nvim_tabpage_list_wins(0)
vim.api.nvim_feedkeys(" hh", "xt", false)
local buf = vim.fn.bufnr("^" .. vim.pesc(index) .. "$")
h.check(buf > 0, "SPC h h did not open the buffer %s", index)
if buf > 0 then
	h.eq(vim.bo[buf].buftype, "nofile", "buftype of the mapping index")
	h.eq(vim.fn.buflisted(buf), 0, "the mapping index is listed")
	h.eq(vim.bo[buf].modifiable, false, "modifiable of the mapping index")
	h.eq(vim.api.nvim_win_get_buf(vim.api.nvim_get_current_win()), buf, "the window in focus")
	h.eq(#vim.api.nvim_tabpage_list_wins(0), windows + 1, "windows after SPC h h")
	local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
	h.check(
		#lines == 1 + #vim.tbl_keys(live),
		"the mapping index has %d rows; the editor has %d mappings",
		#lines - 1,
		#vim.tbl_keys(live)
	)
	h.check(lines[1]:sub(1, 4) == "Mode" and lines[1]:sub(-6) == "Action", "the header of the mapping index: %s", lines[1])
	for _, row in ipairs(rows) do
		for mode in row.mode:gmatch("%S+") do
			local prefix = string.format("%-4s  %s", mode, row.keys)
			local found = false
			for _, line in ipairs(lines) do
				if line:sub(1, #prefix) == prefix and line:sub(-#row.desc) == row.desc then
					found = true
				end
			end
			h.check(found, "the mapping index has no line `%s  %s  %s`", mode, row.keys, row.desc)
		end
	end
	local close = vim.fn.maparg("q", "n", false, true)
	h.check(close.buffer == 1, "q of the mapping index is not buffer-local")
	h.check(type(close.desc) == "string" and close.desc ~= "", "q of the mapping index has no description")
	vim.api.nvim_feedkeys("q", "xt", false)
	h.eq(#vim.api.nvim_tabpage_list_wins(0), windows, "windows after q")
	h.eq(vim.fn.bufwinnr(buf), -1, "the window of the mapping index after q")
	vim.api.nvim_feedkeys(" ?", "xt", false)
	h.check(vim.fn.bufwinnr(buf) ~= -1, "SPC ? did not open the mapping index")
end

h.done()
