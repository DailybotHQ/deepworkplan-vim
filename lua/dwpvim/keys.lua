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
--   expr  true when the callback returns the keys to type, as an operator does

local keys = {}

-- Loads this module on the first press, like every callback of a row.
local function open_index()
	require("dwpvim.keys").index()
end

-- A callback that loads a module on the first press and calls one of its
-- functions.
local function on(module, action, ...)
	local arguments = { ... }
	return function()
		return require("dwpvim." .. module)[action](unpack(arguments))
	end
end

--- The table: every global mapping of the editor.
keys.rows = {
	{ mode = "n", keys = "<Space>hh", desc = "Help: open the mapping index", callback = open_index },
	{ mode = "n", keys = "<Space>?", desc = "Help: open the mapping index", callback = open_index },
	{ mode = "n", keys = "<Space>e", desc = "Toggle the file explorer", callback = on("explorer", "toggle") },
	{ mode = "n", keys = "<Space>ff", desc = "Find a file by name", callback = on("find", "files") },
	{ mode = "n", keys = "<C-p>", desc = "Find a file by name", callback = on("find", "files") },
	{ mode = "n", keys = "<Space>fo", desc = "Open a recent file", callback = on("find", "recent") },
	{ mode = "n", keys = "<Space>fw", desc = "Search the project text", callback = on("find", "grep") },
	{ mode = "n", keys = "<Space>/", desc = "Search the project text", callback = on("find", "grep") },
	{ mode = "n", keys = "<Space>fb", desc = "Find an open buffer", callback = on("find", "buffers") },
	{ mode = "n", keys = "<Space>fh", desc = "Search the help tags", callback = on("find", "help") },
	{ mode = "n", keys = "<Space>bb", desc = "Switch to an open buffer", callback = on("find", "buffers") },
	{ mode = "n", keys = "<Space>bd", desc = "Close the current buffer", callback = on("buffers", "close") },
	{ mode = "n", keys = "<Space>bo", desc = "Close the other buffers (modified ones stay)", callback = on("buffers", "others") },
	{ mode = "n", keys = "<Space>s", desc = "Save the file", callback = on("buffers", "save") },
	{ mode = "n", keys = "<Space>qq", desc = "Quit the editor (stays when a change is unsaved)", callback = on("buffers", "quit") },
	{ mode = "n", keys = "<Space>qw", desc = "Save every file and quit the editor", callback = on("buffers", "save_and_quit") },
	{ mode = "n", keys = "<Space><Tab>", desc = "Jump to the alternate file", callback = on("buffers", "alternate") },
	{ mode = "n", keys = "[b", desc = "Go to the previous listed buffer", callback = on("buffers", "step", -1) },
	{ mode = "n", keys = "]b", desc = "Go to the next listed buffer", callback = on("buffers", "step", 1) },
	{ mode = "n", keys = "<Space>wh", desc = "Move to the window on the left", callback = on("windows", "move", "h") },
	{ mode = "n", keys = "<Space>wj", desc = "Move to the window below", callback = on("windows", "move", "j") },
	{ mode = "n", keys = "<Space>wk", desc = "Move to the window above", callback = on("windows", "move", "k") },
	{ mode = "n", keys = "<Space>wl", desc = "Move to the window on the right", callback = on("windows", "move", "l") },
	{ mode = "n", keys = "<C-h>", desc = "Move to the window on the left", callback = on("windows", "move", "h") },
	{ mode = "n", keys = "<C-j>", desc = "Move to the window below", callback = on("windows", "move", "j") },
	{ mode = "n", keys = "<C-k>", desc = "Move to the window above", callback = on("windows", "move", "k") },
	{ mode = "n", keys = "<C-l>", desc = "Move to the window on the right", callback = on("windows", "move", "l") },
	{ mode = "n", keys = "<Space>wv", desc = "Split vertically", callback = on("windows", "split", "vsplit") },
	{ mode = "n", keys = "<Space>ws", desc = "Split horizontally", callback = on("windows", "split", "split") },
	{ mode = "n", keys = "<Space>wc", desc = "Close the window", callback = on("windows", "close") },
	{ mode = "n", keys = "<Space>wo", desc = "Close the other windows (the left dock stays)", callback = on("windows", "others") },
	{ mode = "n", keys = "<Space>w=", desc = "Equalize the window sizes", callback = on("windows", "equalize") },
	{ mode = "n", keys = "<Space>wz", desc = "Toggle the zoom of the current window", callback = on("windows", "zoom") },
	{ mode = "n", keys = "<Space>w<lt>", desc = "Make the window narrower", callback = on("windows", "resize", "width", -4) },
	{ mode = "n", keys = "<Space>w>", desc = "Make the window wider", callback = on("windows", "resize", "width", 4) },
	{ mode = "n", keys = "<Space>w-", desc = "Make the window shorter", callback = on("windows", "resize", "height", -2) },
	{ mode = "n", keys = "<Space>w+", desc = "Make the window taller", callback = on("windows", "resize", "height", 2) },
	{ mode = "n", keys = "<Space>tt", desc = "Toggle a terminal in a split below", callback = on("terminal", "toggle", "split") },
	{ mode = "n", keys = "<Space>tf", desc = "Toggle a floating terminal", callback = on("terminal", "toggle", "float") },
	{ mode = "n", keys = "<Space>tn", desc = "Toggle line numbers", callback = on("edit", "toggle", "number") },
	{ mode = "n", keys = "<Space>tr", desc = "Toggle relative line numbers", callback = on("edit", "toggle", "relativenumber") },
	{ mode = "n", keys = "<Space>tw", desc = "Toggle line wrap", callback = on("edit", "toggle", "wrap") },
	{ mode = "n", keys = "<Space>ts", desc = "Toggle spell checking", callback = on("edit", "toggle", "spell") },
	{ mode = "n", keys = "<Space>ti", desc = "Toggle inlay hints", callback = on("edit", "toggle_hints") },
	{ mode = "n", keys = "<Space>td", desc = "Toggle diagnostic virtual text", callback = on("edit", "toggle_diagnostic_text") },
	{ mode = "n", keys = "<Space>tc", desc = "Toggle the color column", callback = on("edit", "toggle_column") },
	{ mode = "n", keys = "gcc", desc = "Toggle a comment on the current line", callback = on("edit", "comment", "_"), expr = true },
	{ mode = "n", keys = "gc", desc = "Toggle a comment over a motion", callback = on("edit", "comment"), expr = true },
	{ mode = "v", keys = "gc", desc = "Toggle a comment on the selection", callback = on("edit", "comment"), expr = true },
	{ mode = "n v", keys = "<Space>y", desc = "Yank to the system clipboard", callback = on("edit", "yank"), expr = true },
	{ mode = "v", keys = "<Space>c", desc = "Copy the selection to the system clipboard", callback = on("edit", "yank"), expr = true },
	{ mode = "n v", keys = "<Space>v", desc = "Paste from the system clipboard", callback = on("edit", "paste"), expr = true },
	{ mode = "n", keys = "<Space>z", desc = "Undo the last change", callback = on("edit", "undo") },
	{ mode = "n", keys = "<C-a>", desc = "Select all", callback = on("edit", "select_all"), expr = true },
	{ mode = "n", keys = "<Space>=", desc = "Format the buffer through the LSP client", callback = on("edit", "format") },
	{ mode = "n", keys = "<Space>gs", desc = "Open the review panel", callback = on("git.review", "open") },
	{
		mode = "n", keys = "<Space>gd", desc = "Open the review panel on the first changed file",
		callback = on("git.review", "open", true),
	},
	{ mode = "n", keys = "<Space>ghs", desc = "Stage the hunk under the cursor", callback = on("git.hunks", "stage") },
	{
		mode = "n", keys = "<Space>ghr", desc = "Discard the hunk under the cursor (asks first)",
		callback = on("git.hunks", "discard"),
	},
	{ mode = "n", keys = "<Space>gc", desc = "Commit the staged files", callback = on("git.commit", "open") },
	{ mode = "n", keys = "<Space>gC", desc = "Amend the last commit", callback = on("git.commit", "open", true) },
	{ mode = "n", keys = "<Space>gl", desc = "Browse the commit log", callback = on("git.log", "open") },
	{ mode = "n", keys = "<Space>gb", desc = "Show the blame of the current line", callback = on("git.blame", "show") },
	{ mode = "n", keys = "<Space>gf", desc = "Pull, fast-forward only", callback = on("git.remote", "pull") },
	{ mode = "n", keys = "<Space>gP", desc = "Push the current branch", callback = on("git.remote", "push") },
	{ mode = "n", keys = "]c", desc = "Jump to the next hunk", callback = on("git.signs", "jump", 1) },
	{ mode = "n", keys = "[c", desc = "Jump to the previous hunk", callback = on("git.signs", "jump", -1) },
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

-- A key as the document writes it: Ctrl with a letter in lower case (<C-P> is
-- <C-p>, <C-S-A> is <C-S-a>), and <lt> as the character it is.
local function documented(key)
	if key == "<lt>" then
		return "<"
	end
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
		return documented(table.concat(parts))
	end
	local out = { "SPC" }
	for i = 2, #parts do
		out[#out + 1] = documented(parts[i])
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
		vim.keymap.set(vim.split(row.mode, "%s+"), row.keys, row.callback, { desc = row.desc, expr = row.expr })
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
				lhs = map.lhsraw,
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

--- Open the mapping index: every global mapping of the editor with its
--- description, through the picker, built from the live mappings so that it
--- cannot drift. Choosing a mapping of the normal mode runs it.
function keys.index()
	local rows = keys.registered()
	local width = 0
	for _, row in ipairs(rows) do
		width = math.max(width, #row.keys)
	end
	local format = "%-" .. width .. "s  %-2s %s"
	require("dwpvim.picker").pick({
		items = rows,
		prompt = "Keys",
		format = function(row)
			return format:format(row.keys, row.mode, row.desc)
		end,
		on_choice = function(row)
			if row.mode == "n" then
				vim.api.nvim_feedkeys(row.lhs, "m", false)
			end
		end,
	})
end

return keys
