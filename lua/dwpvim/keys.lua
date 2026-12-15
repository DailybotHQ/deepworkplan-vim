-- The mapping table of DeepWorkPlan Vim. Every global mapping of the editor
-- is one row of `keys.rows`, registered at boot from the table, and
-- docs/KEYBINDINGS.md lists the same rows: tests/smoke/keys.lua proves that
-- the two are the same. A row is { mode, keys, desc, callback }, and the
-- callback loads its module on the first press, never before.
--
--   mode  one mode or several, as in the document: "n", "v", "n v"
--   keys  the left-hand side in the key notation of Neovim; the leader is
--         <Space>
--   desc  the description: a short verb phrase (docs/DESIGN.md)

local keys = {}

--- The scratch buffer of the mapping index.
local INDEX = "dwpvim://mappings"

-- Loads this module on the first press, like every callback of a row.
local function open_index()
	require("dwpvim.keys").index()
end

-- A callback that loads a module on the first press and calls one of its
-- functions.
local function on(module, action, ...)
	local arguments = { ... }
	return function()
		require("dwpvim." .. module)[action](unpack(arguments))
	end
end

--- The table: every global mapping of the editor.
keys.rows = {
	{ mode = "n", keys = "<Space>hh", desc = "Help: open the mapping index", callback = open_index },
	{ mode = "n", keys = "<Space>?", desc = "Help: open the mapping index", callback = open_index },
	{ mode = "n", keys = "<Space>e", desc = "Toggle the file explorer", callback = on("explorer", "toggle") },
	{ mode = "n", keys = "<Space>Tt", desc = "Toggle the theme variant", callback = on("theme", "toggle") },
}

--- The global mappings with a description that were live before the rows
--- were registered: the ones Neovim ships with. The index leaves them out.
keys.builtin = nil

local function identity(mode, lhs, desc)
	return mode .. "\0" .. lhs .. "\0" .. desc
end

-- The live global mappings that carry a description.
local function described()
	local out = {}
	for _, map in ipairs(vim.api.nvim_get_keymap("")) do
		if type(map.desc) == "string" and map.desc ~= "" then
			out[#out + 1] = map
		end
	end
	return out
end

-- The mode of a mapping as the document writes it: visual and select are "v".
local function document_mode(mode)
	if mode == "x" or mode == "s" or mode == "v" then
		return "v"
	end
	return mode
end

-- The left-hand side as a list of keys: <Tab> is one key, "a" is one key.
local function key_list(lhs)
	local trans = vim.fn.keytrans(lhs)
	local out, i = {}, 1
	while i <= #trans do
		local close = trans:find(">", i + 1, true)
		if trans:sub(i, i) == "<" and close then
			out[#out + 1] = trans:sub(i, close)
			i = close + 1
		else
			out[#out + 1] = trans:sub(i, i)
			i = i + 1
		end
	end
	return out
end

-- Ctrl with a letter in lower case, as the document writes it: <C-P> is <C-p>
-- and <C-S-A> is <C-S-a>.
local function lower_ctrl(key)
	return (key:gsub("<([^<>]-C%-[^<>]-)(%a)>", function(prefix, letter)
		return "<" .. prefix .. letter:lower() .. ">"
	end))
end

-- The left-hand side in the notation of docs/KEYBINDINGS.md: a chord under
-- the leader is SPC and then each key, separated by a space (SPC h h); any
-- other sequence is written as Neovim writes it (]c, gcc).
local function notation(lhs)
	local parts = key_list(lhs)
	if parts[1] ~= "<Space>" then
		return lower_ctrl(table.concat(parts))
	end
	local out = { "SPC" }
	for i = 2, #parts do
		out[#out + 1] = lower_ctrl(parts[i])
	end
	return table.concat(out, " ")
end

--- Register the rows. The mappings Neovim already carries are remembered
--- first, so that `registered()` can tell the rows of the editor from them.
function keys.register()
	if keys.builtin == nil then
		local builtin = {}
		for _, map in ipairs(described()) do
			builtin[identity(map.mode, map.lhsraw, map.desc)] = true
		end
		keys.builtin = builtin
	end
	for _, row in ipairs(keys.rows) do
		vim.keymap.set(vim.split(row.mode, "%s+"), row.keys, row.callback, { desc = row.desc })
	end
end

--- The mappings of the editor as they are live: for each of them its mode in
--- the notation of the document, its keys in the notation of the document
--- and its description, sorted by keys, then mode.
---@return table
function keys.registered()
	local out = {}
	if not keys.builtin then
		return out
	end
	for _, map in ipairs(described()) do
		if not keys.builtin[identity(map.mode, map.lhsraw, map.desc)] then
			out[#out + 1] = {
				mode = document_mode(map.mode),
				keys = notation(map.lhsraw),
				desc = map.desc,
			}
		end
	end
	table.sort(out, function(a, b)
		if a.keys ~= b.keys then
			return a.keys < b.keys
		end
		if a.mode ~= b.mode then
			return a.mode < b.mode
		end
		return a.desc < b.desc
	end)
	return out
end

-- The buffer of the index: the existing one, or a new scratch buffer.
local function index_buffer()
	local buf = vim.fn.bufnr("^" .. vim.pesc(INDEX) .. "$")
	if buf > 0 then
		return buf
	end
	buf = vim.api.nvim_create_buf(false, false)
	vim.api.nvim_buf_set_name(buf, INDEX)
	vim.api.nvim_set_option_value("buftype", "nofile", { buf = buf })
	vim.api.nvim_set_option_value("swapfile", false, { buf = buf })
	vim.api.nvim_set_option_value("filetype", "dwpvim-mappings", { buf = buf })
	vim.keymap.set("n", "q", function()
		-- Close the window; in the last window, leave an empty buffer instead.
		if #vim.api.nvim_tabpage_list_wins(0) > 1 then
			vim.cmd("close")
		else
			vim.cmd("enew!")
		end
	end, { buffer = buf, desc = "Close the mapping index" })
	return buf
end

--- Open the mapping index: every global mapping of the editor with its
--- description, in a scratch, unlisted, read-only buffer in a window below
--- the current one. An index that is already open gets the focus. `q`
--- closes its window.
function keys.index()
	local rows = keys.registered()
	local width = 0
	for _, row in ipairs(rows) do
		width = math.max(width, #row.keys)
	end
	local format = "%-4s  %-" .. width .. "s  %s"
	local lines = { string.format(format, "Mode", "Keys", "Action") }
	for _, row in ipairs(rows) do
		lines[#lines + 1] = string.format(format, row.mode, row.keys, row.desc)
	end

	local buf = index_buffer()
	-- A scratch buffer is not modifiable: open it for the write, close it after.
	vim.api.nvim_set_option_value("modifiable", true, { buf = buf })
	vim.api.nvim_buf_set_lines(buf, 0, vim.api.nvim_buf_line_count(buf), true, lines)
	vim.api.nvim_set_option_value("modifiable", false, { buf = buf })

	for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
		if vim.api.nvim_win_get_buf(win) == buf then
			vim.api.nvim_set_current_win(win)
			return
		end
	end
	local height = math.min(#lines, math.max(8, math.floor(vim.o.lines * 0.4)))
	vim.cmd("belowright " .. height .. "split")
	local win = vim.api.nvim_get_current_win()
	vim.api.nvim_win_set_buf(win, buf)
	vim.api.nvim_set_option_value("number", false, { win = win })
	vim.api.nvim_set_option_value("relativenumber", false, { win = win })
	vim.api.nvim_set_option_value("signcolumn", "no", { win = win })
	vim.api.nvim_win_set_cursor(win, { 1, 0 })
end

return keys
