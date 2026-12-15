-- Who changed the current line last, and why: in a float at the cursor. The
-- text of the buffer is what git looks at, so the line is right while the file
-- has unsaved changes.

local float = require("dwpvim.float")
local runner = require("dwpvim.git.runner")
local status = require("dwpvim.git.status")

local blame = {}

--- Read the answer of `git blame --porcelain` for one line.
---@param text string
---@return { id: string, author: string, time: integer, summary: string, committed: boolean }
function blame.parse(text)
	local id = text:match("^(%x+)") or ""
	local function field(name)
		return text:match("\n" .. name .. " ([^\n]*)") or ""
	end
	return {
		id = id,
		author = field("author"),
		time = tonumber(field("author%-time")) or 0,
		summary = field("summary"),
		committed = id:find("[^0]") ~= nil,
	}
end

--- Show the blame of the current line.
function blame.show()
	local buf, line = vim.fn.bufnr(), vim.fn.line(".")
	local name = vim.api.nvim_buf_get_name(buf)
	if vim.bo.buftype ~= "" or name == "" then
		return vim.notify("No file of a repository here", vim.log.levels.WARN)
	end
	status.locate(vim.fs.dirname(name), function(repository)
		if not repository then
			local found = vim.fn.executable("git") == 1
			return vim.notify(found and "Not in a git repository" or "git not found", vim.log.levels.WARN)
		end
		if vim.fn.bufnr() ~= buf then
			return -- the user went on
		end
		local ending = vim.bo[buf].fileformat == "dos" and "\r\n" or "\n"
		local text = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), ending) .. ending
		local path = repository.prefix .. vim.fs.basename(name)
		local ask = { "blame", "--porcelain", "--no-textconv", "-L", line .. "," .. line, "--contents", "-", "--", path }
		runner.run(ask, { cwd = repository.root, stdin = text }, function(result)
			if not result.ok then
				return runner.report("No blame", result)
			end
			if vim.fn.bufnr() ~= buf then
				return
			end
			local found = blame.parse(result.out)
			local lines = { "Not committed yet" }
			if found.committed then
				lines = {
					("%s  %s  %s"):format(found.id:sub(1, 8), vim.fn.strtrans(found.author), os.date("%Y-%m-%d", found.time)),
					vim.fn.strtrans(found.summary),
				}
			end
			float.open(lines, { title = ("Line %d"):format(line), name = "blame", relative = "cursor" })
		end)
	end)
end

return blame
