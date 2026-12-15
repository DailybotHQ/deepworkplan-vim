-- The commit log through the picker, and one commit in a buffer.

local git = require("dwpvim.git")
local layout = require("dwpvim.layout")
local picker = require("dwpvim.picker")
local runner = require("dwpvim.git.runner")
local scratch = require("dwpvim.scratch")

local log = {}

local MOST_COMMITS = 2000
local MOST_LINES = 20000

-- Put the text of a commit in a buffer.
local function fill(buf, root, id, extra, done)
	local ask = vim.list_extend({ "show", "--no-color", "--no-ext-diff", "--no-textconv", "--format=fuller", "--stat" }, extra)
	ask[#ask + 1] = id
	runner.run(ask, { cwd = root, timeout = 30000 }, function(result)
		if vim.fn.bufexists(buf) == 0 then
			return -- the picker went on to another commit
		end
		local lines = vim.split(vim.trim(result.ok and result.out or result.err), "\n", { plain = true })
		if #lines > MOST_LINES then
			lines = vim.list_slice(lines, 1, MOST_LINES)
			lines[#lines + 1] = ("(cut after %d lines)"):format(MOST_LINES)
		end
		scratch.write(buf, lines)
		if done then
			done()
		end
	end)
end

--- Show a commit, its message, its files and its patch, in a scratch buffer.
---@param root string
---@param id string
---@param how? "edit"|"vsplit"|"split"|"tab"
function log.show(root, id, how)
	local buf = scratch.new({ surface = "commit/" .. id, filetype = "git" })
	fill(buf, root, id, { "--patch" }, function()
		layout.show_buffer(buf, how)
		vim.api.nvim_win_set_cursor(0, { 1, 0 })
		vim.keymap.set("n", "q", function()
			require("dwpvim.buffers").close(buf)
		end, { buffer = buf, nowait = true, desc = "Close the commit" })
	end)
end

--- Browse the commits of the current branch.
function log.open()
	git.with(function(repository)
		local root = repository.root
		local list = picker.pick({
			prompt = "Commits",
			format = function(commit)
				return ("%s %s %s (%s)"):format(commit.id, commit.date, commit.subject, commit.author)
			end,
			preview = function(commit, buf)
				fill(buf, root, commit.id, {})
			end,
			on_choice = function(commit, how)
				log.show(root, commit.id, how)
			end,
		})
		local ask = { "log", "--max-count=" .. MOST_COMMITS, "--date=short", "--format=%h%x1f%ad%x1f%an%x1f%s" }
		runner.run(ask, { cwd = root, timeout = 30000 }, function(result)
			if not result.ok then
				list:close()
				return runner.report("No commits to show", result)
			end
			local commits = {}
			for line in result.out:gmatch("[^\n]+") do
				local id, date, author, subject = line:match("^(.-)\31(.-)\31(.-)\31(.*)$")
				if id then
					commits[#commits + 1] = { id = id, date = date, author = author, subject = subject }
				end
			end
			list:set_items(commits)
		end)
	end)
end

return log
