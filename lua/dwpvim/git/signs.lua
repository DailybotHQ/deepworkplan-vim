-- The changed lines of a buffer, against the index: what `git diff` shows and
-- what staging a hunk would take. The text of the index is read when a file
-- appears, is saved, or the repository changed; the lines are compared in
-- memory.

local config = require("dwpvim.config")
local runner = require("dwpvim.git.runner")
local status = require("dwpvim.git.status")

local signs = {}

local namespace = vim.api.nvim_create_namespace("dwpvim_signs")
local base = {} -- buffer -> the text of the index, in UTF-8
local asked = {} -- buffer -> the number of its last request

-- A longer buffer has no signs: comparing it would be felt.
local MOST_LINES = 50000

-- The text a buffer would be in the file, with one newline per line.
local function text_of(buf)
	local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
	if #lines == 1 and lines[1] == "" and base[buf] == "" then
		return ""
	end
	return table.concat(lines, "\n") .. (vim.bo[buf].endofline and "\n" or "")
end

--- The hunks between two texts, as { old_start, old_count, new_start,
--- new_count }, the way git counts them.
---@param old string
---@param new string
---@return integer[][]
function signs.compare(old, new)
	return vim.text.diff(old, new, { result_type = "indices" })
end

--- The hunks of a buffer as it is now; none when it is not compared.
---@param buf integer
---@return integer[][]
function signs.hunks(buf)
	if not base[buf] then
		return {}
	end
	return signs.compare(base[buf], text_of(buf))
end

local function place(buf)
	vim.api.nvim_buf_clear_namespace(buf, namespace, 0, -1)
	if not config.get("git.signs") then
		return
	end
	local last = vim.api.nvim_buf_line_count(buf)
	local function sign(line, text, group)
		local row = math.max(0, math.min(line, last) - 1)
		vim.api.nvim_buf_set_extmark(buf, namespace, row, 0, { sign_text = text, sign_hl_group = group, priority = 6 })
	end
	for _, hunk in ipairs(signs.hunks(buf)) do
		local old, first, new = hunk[2], hunk[3], hunk[4]
		if new == 0 then
			sign(first, "_", "GitSignDelete") -- on the line above what is gone
		end
		for i = 0, new - 1 do
			if i < old then
				sign(first + i, "~", "GitSignChange")
			else
				sign(first + i, "+", "GitSignAdd")
			end
		end
	end
end

local function forget(buf)
	base[buf] = nil
	if vim.api.nvim_buf_is_valid(buf) then
		vim.api.nvim_buf_clear_namespace(buf, namespace, 0, -1)
	end
end

local function comparable(buf)
	return vim.api.nvim_buf_is_loaded(buf)
		and vim.bo[buf].buftype == ""
		and vim.api.nvim_buf_get_name(buf) ~= ""
		and vim.api.nvim_buf_line_count(buf) <= MOST_LINES
end

--- Read the text of the index for a buffer and draw its signs. A file that
--- git does not track has none.
---@param buf integer
---@param done? fun()
function signs.update(buf, done)
	local number = (asked[buf] or 0) + 1
	asked[buf] = number
	local function settle(text)
		if asked[buf] == number and vim.api.nvim_buf_is_valid(buf) then
			if text and comparable(buf) then
				base[buf] = text
				place(buf)
			else
				forget(buf)
			end
		end
		if done then
			done()
		end
	end
	if not comparable(buf) then
		return settle(nil)
	end
	local name = vim.api.nvim_buf_get_name(buf)
	-- Of a link git keeps the target, and the buffer has the text behind it.
	local stat = vim.uv.fs_lstat(name)
	if stat and stat.type == "link" then
		return settle(nil)
	end
	status.locate(vim.fs.dirname(name), function(repository)
		if not repository then
			return settle(nil)
		end
		local object = (":0:%s%s"):format(repository.prefix, vim.fs.basename(name))
		runner.run({ "cat-file", "blob", object }, { cwd = repository.root }, function(result)
			if not (result.ok and vim.api.nvim_buf_is_valid(buf)) then
				return settle(nil)
			end
			local text, encoding = result.out, vim.bo[buf].fileencoding
			if encoding ~= "" and encoding ~= "utf-8" then
				text = vim.iconv(text, encoding, "utf-8") or text
			end
			if vim.bo[buf].fileformat == "dos" then
				text = text:gsub("\r\n", "\n")
			end
			settle(text)
		end)
	end)
end

--- Update every buffer that is on screen.
function signs.update_visible()
	for _, info in ipairs(vim.fn.getbufinfo({ bufloaded = 1 })) do
		if #info.windows > 0 then
			signs.update(info.bufnr)
		end
	end
end

--- Drop what is kept about a buffer that is gone.
---@param buf integer
function signs.drop(buf)
	base[buf], asked[buf] = nil, nil
end

--- Go to the hunk `step` hunks away from the cursor. A window in the diff
--- mode of Neovim uses its own jump; a buffer may bring the lines of its
--- hunks in `b:dwpvim_hunks`.
---@param step integer
function signs.jump(step)
	local count = vim.v.count1
	if vim.wo.diff then
		vim.cmd(("normal! %d%s"):format(count, step > 0 and "]c" or "[c"))
		return
	end
	local buf, at, target = vim.fn.bufnr(), vim.fn.line("."), nil
	local lines = vim.b[buf].dwpvim_hunks
	if not lines then
		lines = vim.tbl_map(function(hunk)
			return math.max(1, hunk[3])
		end, signs.hunks(buf))
	end
	for i = step > 0 and 1 or #lines, step > 0 and #lines or 1, step do
		if (lines[i] - at) * step > 0 then
			target = lines[i]
			count = count - 1
			if count == 0 then
				break
			end
		end
	end
	if not target then
		vim.notify(step > 0 and "No hunk below" or "No hunk above", vim.log.levels.INFO)
		return
	end
	vim.cmd("normal! m'")
	vim.api.nvim_win_set_cursor(0, { math.min(target, vim.api.nvim_buf_line_count(buf)), 0 })
	vim.cmd("normal! zv")
end

signs.configure = signs.update_visible

return signs
