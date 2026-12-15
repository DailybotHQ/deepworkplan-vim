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

--- Replace the text of a scratch buffer.
---@param buf integer
---@param lines string[]
function scratch.write(buf, lines)
	set(buf, { modifiable = true })
	vim.api.nvim_buf_set_lines(buf, 0, vim.api.nvim_buf_line_count(buf), false, lines)
	set(buf, { modifiable = false, modified = false })
end

return scratch
