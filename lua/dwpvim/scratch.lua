-- The scratch buffers of the editor (docs/DESIGN.md): never listed, never
-- written to disk, and not modifiable besides through write().

local scratch = {}

local function set(buf, values)
	for name, value in pairs(values) do
		vim.api.nvim_set_option_value(name, value, { buf = buf })
	end
end

--- A new scratch buffer. `opts` holds surface (its name becomes
--- dwpvim://<surface>), filetype, keep (it survives without a window) and
--- typed (the user writes in it).
---@param opts? table
---@return integer
function scratch.new(opts)
	local given = opts or {}
	local buf = vim.api.nvim_create_buf(false, true)
	if given.surface then
		pcall(vim.api.nvim_buf_set_name, buf, "dwpvim://" .. given.surface)
	end
	set(buf, { bufhidden = given.keep and "hide" or "wipe", modifiable = given.typed or false })
	if given.filetype then
		set(buf, { filetype = given.filetype })
	end
	return buf
end

local namespace = vim.api.nvim_create_namespace("dwpvim_scratch")

--- Replace the text of a scratch buffer. `parts` holds for each line a list
--- of { group, start, end }, in bytes from 0: what is painted.
---@param buf integer
---@param lines string[]
---@param parts? table[]
function scratch.write(buf, lines, parts)
	set(buf, { modifiable = true })
	vim.api.nvim_buf_set_lines(buf, 0, vim.api.nvim_buf_line_count(buf), false, lines)
	set(buf, { modifiable = false, modified = false })
	vim.api.nvim_buf_clear_namespace(buf, namespace, 0, -1)
	for i, spans in ipairs(parts or {}) do
		for _, span in ipairs(spans) do
			vim.api.nvim_buf_set_extmark(buf, namespace, i - 1, span[2], { end_col = span[3], hl_group = span[1] })
		end
	end
end

--- Shorten a text to a number of cells: at its end, or at its start for a
--- path, with a ~ where something is missing.
function scratch.fit(text, cells, keep_end)
	if vim.fn.strdisplaywidth(text) <= cells then
		return text
	end
	local count = vim.fn.strchars(text)
	while count > 0 do
		count = count - 1
		local part = keep_end and vim.fn.strcharpart(text, vim.fn.strchars(text) - count) or vim.fn.strcharpart(text, 0, count)
		if vim.fn.strdisplaywidth(part) < cells then
			return keep_end and ("~" .. part) or (part .. "~")
		end
	end
	return ""
end

return scratch
