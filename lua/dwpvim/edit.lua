-- The small editing helpers: the comment toggle, the toggles of the window
-- and of the language client, the clipboard, select all and the format on
-- demand. A callback that returns keys belongs to a mapping with `expr`.

local layout = require("dwpvim.layout")

local edit = {}

-- 1. Comments.

-- The comment string of a line: the one of the buffer, unless the line is in
-- another language than the buffer (a script inside a page has its own).
local function comment_string(line)
	local ok, parser = pcall(vim.treesitter.get_parser, 0, nil, { error = false })
	if not (ok and parser) then
		return vim.bo.commentstring
	end
	local column = math.max(0, vim.fn.indent(line + 1))
	pcall(parser.parse, parser, { line, line + 1 })
	local language = parser:language_for_range({ line, column, line, column + 1 }):lang()
	if language ~= parser:lang() then
		for _, filetype in ipairs(vim.treesitter.language.get_filetypes(language)) do
			local known, found = pcall(vim.filetype.get_option, filetype, "commentstring")
			if known and type(found) == "string" and found ~= "" then
				return found
			end
		end
	end
	return vim.bo.commentstring
end

-- The two halves of a comment string, trimmed: "/*" and "*/", or "--" and "".
local function halves(text)
	local open, close = text:match("^(.-)%%s(.*)$")
	return vim.trim(open or text), vim.trim(close or "")
end

-- The line without its comment, or nil when it is not one.
local function uncommented(line, open, close)
	local indent, rest = line:match("^(%s*)(.*)$")
	if not vim.startswith(rest, open) then
		return nil
	end
	rest = rest:sub(#open + 1)
	if close ~= "" then
		local body = rest:gsub("%s+$", "")
		if not vim.endswith(body, close) then
			return nil
		end
		rest = body:sub(1, #body - #close):gsub(" $", "")
	end
	rest = rest:gsub("^ ", "")
	return rest:find("%S") and indent .. rest or ""
end

-- The width of the common indent of the lines that have text, in characters
-- of the first one: every comment starts in the same column.
local function common_indent(lines)
	local shared = nil
	for _, line in ipairs(lines) do
		if line:find("%S") then
			local indent = line:match("^%s*")
			if not shared then
				shared = indent
			end
			while not vim.startswith(indent, shared) do
				shared = shared:sub(1, -2)
			end
		end
	end
	return shared or ""
end

--- Toggle the comment of the lines `first` to `last` (from 1). When every
--- line with text is a comment they all lose it, else they all get one.
--- Empty lines stay as they are.
function edit.toggle_comment(first, last)
	if not vim.bo.modifiable then
		return vim.notify("This buffer cannot be changed", vim.log.levels.WARN)
	end
	local lines = vim.api.nvim_buf_get_lines(0, first - 1, last, false)
	local at = first - 1
	while lines[at - first + 2] and not lines[at - first + 2]:find("%S") do
		at = at + 1
	end
	local open, close = halves(comment_string(math.min(at, last - 1)))
	if open == "" then
		vim.notify("No comment string for this filetype", vim.log.levels.WARN)
		return
	end
	local plain, all = {}, true
	for i, line in ipairs(lines) do
		if line:find("%S") then
			plain[i] = uncommented(line, open, close)
			all = all and plain[i] ~= nil
		end
	end
	local indent = common_indent(lines)
	for i, line in ipairs(lines) do
		if line:find("%S") then
			lines[i] = all and plain[i]
				or indent .. open .. " " .. line:sub(#indent + 1) .. (close ~= "" and " " .. close or "")
		end
	end
	vim.api.nvim_buf_set_lines(0, first - 1, last, false, lines)
end

--- What `g@` calls with the range of the motion.
function edit.comment_operator()
	edit.toggle_comment(vim.fn.line("'["), vim.fn.line("']"))
end

--- The keys of the comment chords: an operator, so a motion, a count and the
--- dot all work. `suffix` "_" makes it the current line.
function edit.comment(suffix)
	vim.o.operatorfunc = "v:lua.require'dwpvim.edit'.comment_operator"
	return "g@" .. (suffix or "")
end

-- 2. The toggles. Each says the new state.

local function say(name, on)
	vim.notify(("%s %s"):format(name, on and "on" or "off"), vim.log.levels.INFO)
end

local options = {
	number = "Line numbers",
	relativenumber = "Relative line numbers",
	wrap = "Line wrap",
	spell = "Spell checking",
}

--- Toggle an option of the edit window: "number", "relativenumber", "wrap" or
--- "spell". Windows opened later get the same value.
function edit.toggle(option)
	local on = not vim.wo[layout.edit_window()][option]
	vim.api.nvim_win_call(layout.edit_window(), function()
		vim.o[option] = on
	end)
	say(options[option], on)
end

--- Toggle the color column: after 'textwidth', or at column 100.
function edit.toggle_column()
	local on = vim.wo[layout.edit_window()].colorcolumn == ""
	vim.api.nvim_win_call(layout.edit_window(), function()
		vim.o.colorcolumn = on and (vim.bo.textwidth > 0 and "+1" or "100") or ""
	end)
	say("Color column", on)
end

--- Toggle the inlay hints of the current buffer.
function edit.toggle_hints()
	local on = not vim.lsp.inlay_hint.is_enabled({ bufnr = 0 })
	vim.lsp.inlay_hint.enable(on, { bufnr = 0 })
	say("Inlay hints", on)
end

--- Toggle the text of the diagnostics after their lines.
function edit.toggle_diagnostic_text()
	require("dwpvim.lsp") -- which applies the settings when it loads
	local on = not vim.diagnostic.config().virtual_text
	vim.diagnostic.config({ virtual_text = on })
	say("Diagnostic text", on)
end

-- 3. The rest.

--- The keys of an operator that yanks to the system clipboard.
function edit.yank()
	return '"+y'
end

--- The keys that paste from the system clipboard: after the cursor, or in place
--- of the selection.
function edit.paste()
	return vim.fn.mode():find("^[vV\22]") and '"+P' or '"+p'
end

--- Undo the last change of the edit window, or as many as the count says. In a
--- terminal there is nothing to undo, and no other window changes.
function edit.undo()
	local count = vim.v.count1
	local current = vim.api.nvim_get_current_win()
	vim.api.nvim_win_call(layout.is_edit(current) and current or layout.edit_window(), function()
		if not vim.bo.modifiable then
			return vim.notify("This buffer cannot be changed", vim.log.levels.WARN)
		end
		for _ = 1, count do
			vim.cmd.undo()
		end
	end)
end

--- The keys that select the whole buffer.
function edit.select_all()
	return "ggVG"
end

--- Format the buffer through the language server that can, or say that there
--- is none.
function edit.format()
	local clients = vim.lsp.get_clients({ bufnr = 0, method = "textDocument/formatting" })
	if #clients == 0 then
		vim.notify("No language server formats this buffer", vim.log.levels.WARN)
		return
	end
	vim.lsp.buf.format({ bufnr = 0, id = clients[1].id, timeout_ms = 3000 })
end

return edit
