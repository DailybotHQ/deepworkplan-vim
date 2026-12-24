-- Commit without leaving the editor: a buffer with the message on top and the
-- staged files below a line that is never part of it. Writing and closing it
-- commits what is staged; closing it without a message does nothing. A message
-- that git refused, or that was left half written, is there the next time.

local git = require("dwpvim.git")
local layout = require("dwpvim.layout")
local runner = require("dwpvim.git.runner")
local scratch = require("dwpvim.scratch")

local commit = {}

local CUT = "# ------------------------ >8 ------------------------"
-- The hooks of a repository may run its tests.
local PATIENCE = 10 * 60 * 1000

local open = nil -- { buf, amend, head, root, message }: the buffer on screen
local draft = {} -- the path of a kept message -> its lines, when it cannot be written

-- The message in the buffer: what is above the cut, without empty lines at
-- its ends; nil when nothing is left.
local function message_of(buf)
	local all = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
	local above = vim.list_slice(all, 1, vim.fn.index(all, CUT) >= 0 and vim.fn.index(all, CUT) or #all)
	local text = vim.trim(table.concat(above, "\n"))
	return text ~= "" and text or nil
end

local function arguments(amend)
	local out = { "commit", "--quiet", "--cleanup=whitespace", "--file=-" }
	if amend then
		out[#out + 1] = "--amend"
	end
	return out
end

-- A message that is not in a commit yet is kept in a file, one for each
-- repository and, for an amend, for the commit it is about (`head`), so it also
-- survives the end of the editor.
local function file_of(root, head)
	local name = ("%s-%s"):format(vim.fn.sha256(root):sub(1, 16), head and "amend-" .. head:sub(1, 16) or "commit")
	return vim.fn.stdpath("state") .. "/dwpvim/messages/" .. name
end
local function keep(root, head, text)
	local path = file_of(root, head)
	draft[path] = vim.split(text, "\n")
	pcall(vim.fn.mkdir, vim.fs.dirname(path), "p", "0o700")
	pcall(vim.fn.writefile, draft[path], path)
end
local function drop(root, head)
	local path = file_of(root, head)
	draft[path] = nil
	vim.fn.delete(path)
end
-- The kept lines, or nil. Not those of `last`: that commit came through after
-- the editor was gone, with the white space as git cleaned it.
local function kept(root, head, last)
	local function words(text)
		return vim.trim((text:gsub("%s+", " ")))
	end
	local path = file_of(root, head)
	local there, lines = pcall(vim.fn.readfile, path)
	lines = there and #lines > 0 and lines or draft[path]
	if lines and words(table.concat(lines, "\n")) == words(last or "") then
		drop(root, head)
		return nil
	end
	return lines
end

local send_now
local function send(now)
	keep(now.root, now.head, now.message) -- first: the editor may leave at any time
	if not now.head then
		return send_now(now)
	end
	-- An amend replaces the commit it was opened on, and no other.
	runner.run({ "rev-parse", "HEAD" }, { cwd = now.root }, function(result)
		if vim.trim(result.out) == now.head then
			return send_now(now)
		end
		vim.notify("The last commit is another one now: nothing was amended. The message is in "
			.. vim.fn.fnamemodify(file_of(now.root, now.head), ":~"), vim.log.levels.WARN)
	end)
end

function send_now(now)
	local options = { cwd = now.root, stdin = now.message .. "\n", timeout = PATIENCE, detach = true, plain = true }
	runner.run(arguments(now.amend), options, function(result)
		if not result.ok then
			runner.report("Could not commit (the message is kept)", result)
			return git.refresh()
		end
		drop(now.root, now.head)
		runner.run({ "log", "-1", "--format=%h %s" }, { cwd = now.root }, function(last)
			vim.notify(("%s %s"):format(now.amend and "Amended" or "Committed", vim.trim(last.out)), vim.log.levels.INFO)
			git.refresh()
		end)
	end)
end

-- The buffer left the screen with this text above the cut: commit what was
-- written, keep what was not.
local function finish(buf, text)
	local now = open
	if not now or now.buf ~= buf then
		return
	end
	open = nil
	if now.message then
		send(now)
	else
		if text and text ~= now.before then
			keep(now.root, now.head, text)
			vim.notify("Nothing was committed: the message was not written. It is kept for the next time", vim.log.levels.WARN)
		else
			if not text then
				drop(now.root, now.head) -- emptied: the person is done with it
			end
			vim.notify("Nothing was committed", vim.log.levels.INFO)
		end
	end
	if vim.api.nvim_buf_is_valid(buf) then
		vim.api.nvim_buf_delete(buf, { force = true })
	end
end

local function wire(buf)
	local function on(events, desc, run)
		vim.api.nvim_create_autocmd(events, { buffer = buf, desc = desc, callback = run })
	end
	on("BufWriteCmd", "Take the commit message", function()
		open.message = message_of(buf)
		vim.bo[buf].modified = false
		if not open.message then
			vim.notify("The message is empty: closing the buffer commits nothing", vim.log.levels.WARN)
		end
	end)
	on("BufWinLeave", "Commit with the message", function()
		local text = message_of(buf) -- now: :q! drops it
		vim.schedule(function()
			if #vim.fn.win_findbuf(buf) == 0 then
				finish(buf, text)
			end
		end)
	end)
	-- :wqa leaves no time for a callback; the commit was asked for all the same.
	on("VimLeavePre", "Commit before the editor is gone", function()
		local now = open
		if now and now.message then
			open = nil
			local function wait(what, stdin)
				return vim.system(vim.list_extend({ "git" }, what), { cwd = now.root, stdin = stdin, text = true, detach = true }):wait(PATIENCE)
			end
			local moved = now.head and vim.trim(wait({ "rev-parse", "HEAD" }).stdout or "") ~= now.head
			keep(now.root, now.head, now.message)
			if not moved and wait(arguments(now.amend), now.message .. "\n").code == 0 then
				drop(now.root, now.head)
			end
		end
	end)
end

-- What is below the cut: the branch and the staged files.
local function details(amend, published)
	local now = git.current
	local out = { CUT, "# Write and close this buffer to commit (:wq). Close it without a message to stop." }
	if amend then
		out[#out + 1] = "# This replaces the last commit" .. (published and (", which is on %s already."):format(published) or ".")
	end
	out[#out + 1] = ("# Branch: %s"):format(now.branch or "none")
	out[#out + 1] = "# Staged:"
	local staged = {}
	for path, entry in pairs(now.files) do
		if entry.staged then
			staged[#staged + 1] = ("#   %s %s"):format(entry.index, entry.from and entry.from .. " -> " .. path or path)
		end
	end
	if #staged == 0 then
		staged[1] = "#   nothing: only the message changes"
	end
	table.sort(staged, function(a, b)
		return a:sub(6) < b:sub(6)
	end)
	return vim.list_extend(out, vim.tbl_map(vim.fn.strtrans, staged))
end

local function show(amend, lines, last, published, head)
	local before = table.concat(lines, "\n")
	lines = kept(git.current.root, head, last) or lines
	local buf = scratch.new({ surface = "commit", filetype = "gitcommit", keep = true, typed = true })
	local text = vim.list_extend(#lines > 0 and vim.deepcopy(lines) or { "" }, { "" })
	vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.list_extend(text, details(amend, published)))
	vim.bo[buf].buftype = "acwrite"
	-- An amend may keep its message: let ZZ and :x write it.
	vim.bo[buf].modified = #lines > 0
	open = { buf = buf, amend = amend, head = head, root = git.current.root, before = before }
	layout.show_buffer(buf, "split")
	vim.api.nvim_win_set_cursor(0, { 1, 0 })
	wire(buf)
	if #lines == 0 then
		vim.cmd("startinsert")
	end
end

--- Open the commit buffer; `amend` starts from the last commit and its
--- message.
---@param amend? boolean
function commit.open(amend)
	if open and vim.api.nvim_buf_is_valid(open.buf) then
		local win = vim.fn.win_findbuf(open.buf)[1]
		if win then
			vim.api.nvim_set_current_win(win)
			return
		end
	end
	git.with(function()
		git.refresh(function()
			local now = git.current
			if not now then
				return
			end
			if not amend then
				local staged = vim.iter(now.files):any(function(_, entry)
					return entry.staged
				end)
				if not staged then
					return vim.notify("Nothing is staged", vim.log.levels.WARN)
				end
				return runner.run({ "log", "-1", "--format=%B" }, { cwd = now.root }, function(last)
					show(false, {}, last.ok and last.out or nil)
				end)
			end
			runner.run({ "log", "-1", "--format=%H%n%B" }, { cwd = now.root }, function(last)
				if not last.ok then
					return vim.notify("There is no commit to amend", vim.log.levels.WARN)
				end
				local head, body = last.out:match("^(%x+)\n(.*)$")
				-- origin/HEAD is another name of a branch, and not one to show.
				local name = "--format=%(if)%(symref)%(then)%(else)%(refname:short)%(end)"
				local holders = { "for-each-ref", "--contains=HEAD", name, "refs/remotes" }
				runner.run(holders, { cwd = now.root }, function(remote)
					local published = remote.ok and remote.out:match("[^\n]+") or nil
					show(true, vim.split(vim.trim(body), "\n"), body, published, head)
				end)
			end)
		end)
	end)
end

return commit
