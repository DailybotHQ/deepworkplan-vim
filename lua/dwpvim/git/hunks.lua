-- One change of a file, staged or discarded on its own. The patch is the text
-- that `git diff` printed, cut at the borders of one hunk and given back to
-- `git apply`, which checks it against the file: it applies whole or not at
-- all. Nothing here rebuilds a patch from the text of a buffer.

local confirm = require("dwpvim.confirm")
local git = require("dwpvim.git")
local runner = require("dwpvim.git.runner")
local status = require("dwpvim.git.status")

local hunks = {}

-- A diff that no setting of the user changes.
local function diff_arguments(context, staged, path)
	local arguments = {
		"diff", "--no-color", "--no-ext-diff", "--no-textconv", "--no-renames", "--src-prefix=a/", "--dst-prefix=b/",
		"--inter-hunk-context=0", "--unified=" .. context,
	}
	if staged then
		arguments[#arguments + 1] = "--cached"
	end
	return vim.list_extend(arguments, { "--", path })
end

--- Cut the diff of one file into { header, hunks }. A hunk is { text, changes
--- }, and a change is a run of removed and added lines without an unchanged
--- line in between: { old = { first, count }, new = { first, count }, added }.
--- With a count of 0, `first` is the line before the place.
---@param text string
---@return { header: string, hunks: table[] }
function hunks.parse(text)
	local out = { header = "", hunks = {} }
	local hunk, change, old_line, new_line
	for line in text:gmatch("[^\n]*\n?") do
		local old_at, old_count, new_at, new_count = line:match("^@@ %-(%d+),?(%d*) %+(%d+),?(%d*) @@")
		local kind = line:sub(1, 1)
		if old_at then
			hunk, change = { text = line, changes = {} }, nil
			out.hunks[#out.hunks + 1] = hunk
			-- A range without lines names the line before it.
			old_line = tonumber(old_at) + (old_count == "0" and 1 or 0)
			new_line = tonumber(new_at) + (new_count == "0" and 1 or 0)
		elseif not hunk then
			-- A change of the mode belongs to the file and not to the hunk.
			if not line:find("^old mode ") and not line:find("^new mode ") then
				out.header = out.header .. line
			end
		elseif line ~= "" then
			hunk.text = hunk.text .. line
			if kind == "-" or kind == "+" then
				if not change then
					change = { old = { old_line, 0 }, new = { new_line, 0 }, added = {} }
					hunk.changes[#hunk.changes + 1] = change
				end
				if kind == "-" then
					change.old[2] = change.old[2] + 1
					old_line = old_line + 1
				else
					change.new[2] = change.new[2] + 1
					change.added[#change.added + 1] = (line:sub(2):gsub("\r?\n$", ""))
					new_line = new_line + 1
				end
			elseif kind == " " or kind == "\n" then
				change = nil
				old_line, new_line = old_line + 1, new_line + 1
			end
		end
	end
	for _, each in ipairs(out.hunks) do
		for _, one in ipairs(each.changes) do
			for _, range in ipairs({ one.old, one.new }) do
				if range[2] == 0 then
					range[1] = range[1] - 1
				end
			end
		end
	end
	return out
end

-- Does a range cover a line? One without lines is the line before the place,
-- where its sign is; above the first line it is the first line.
local function covers(range, line)
	if range[2] == 0 then
		return line == math.max(1, range[1])
	end
	return line >= range[1] and line < range[1] + range[2]
end

--- The hunk whose change covers a line of one side ("old" or "new"), and that
--- change.
---@return table? hunk
---@return table? change
function hunks.at(parsed, line, side)
	for _, hunk in ipairs(parsed.hunks) do
		for _, change in ipairs(hunk.changes) do
			if covers(change[side], line) then
				return hunk, change
			end
		end
	end
end

local function say(text, level)
	vim.notify(text, level or vim.log.levels.WARN)
end

-- What the cursor is on: { root, path, staged, side, line, buffer }.
local function place(done)
	local buf, line = vim.fn.bufnr(), vim.fn.line(".")
	local shown = package.loaded["dwpvim.git.diff"] and require("dwpvim.git.diff").current()
	for side, other in ipairs(shown and shown.buffers or {}) do
		if other == buf then
			return done({
				root = shown.root, path = shown.entry.path, staged = shown.staged, line = line,
				side = side == 1 and "old" or "new", renamed = shown.staged and shown.entry.from ~= nil,
			})
		end
	end
	local name = vim.api.nvim_buf_get_name(buf)
	if vim.bo[buf].buftype ~= "" or name == "" then
		return say("No file of a repository here")
	end
	if vim.bo[buf].modified then
		return say("The file has unsaved changes: save or undo them first")
	end
	status.locate(vim.fs.dirname(name), function(repository)
		if not repository then
			return say(vim.fn.executable("git") == 1 and "Not in a git repository" or "git not found")
		end
		done({
			root = repository.root, path = repository.prefix .. vim.fs.basename(name), staged = false,
			side = "new", line = line, buffer = buf,
		})
	end)
end

-- Does the buffer hold what is on disk? True when it cannot be told: another
-- encoding, or a file that cannot be read.
local function same_as_disk(buf)
	local options = vim.bo[buf]
	local file = io.open(vim.api.nvim_buf_get_name(buf), "rb")
	local text = file and file:read("*a")
	if file then
		file:close()
	end
	if not text or options.fileformat == "mac" or not (options.fileencoding == "" or options.fileencoding == "utf-8") then
		return true
	end
	if options.bomb then
		text = text:gsub("^\239\187\191", "")
	end
	if options.fileformat == "dos" then
		text = text:gsub("\r\n", "\n")
	end
	local lines = vim.split(text:gsub("\n$", ""), "\n", { plain = true })
	for i, line in ipairs(lines) do
		lines[i] = line:gsub("%z", "\n") -- as Neovim keeps a zero byte
	end
	return vim.deep_equal(lines, vim.api.nvim_buf_get_lines(buf, 0, -1, false))
end

-- Is the change what the buffer shows at that place? The file may have changed
-- on disk since it was read.
local function agrees(at, change)
	local buf = at.buffer
	if buf and not same_as_disk(buf) then
		return false
	end
	if not buf or (vim.bo[buf].fileencoding ~= "" and vim.bo[buf].fileencoding ~= "utf-8") then
		return true
	end
	local first = change.new[1]
	local lines = vim.api.nvim_buf_get_lines(buf, first - 1, first - 1 + change.new[2], false)
	return change.new[2] == 0 or vim.deep_equal(lines, change.added)
end

-- Is the diff about another file? A path names what was below it as well, when
-- a file took the place of a folder. The depth tells, and not the name: git may
-- quote it, or write its accents in another way than the disk does.
local function is_other(diff, path)
	local function depth(text)
		return select(2, text:gsub("/", ""))
	end
	for header in ("\n" .. diff):gmatch("\ndiff %-%-git ([^\n]*)") do
		if depth(header) ~= 2 * (depth(path) + 1) then
			return true
		end
	end
	return false
end

-- Find the patch of the change under the cursor: done(patch) when one hunk
-- holds it alone. Less context around it may part it from a neighbor; some
-- context stays, or git could not check where it belongs.
local function find(at, done)
	local function try(context)
		runner.run(diff_arguments(context, at.staged, at.path), { cwd = at.root }, function(result)
			if not result.ok then
				return runner.report("Could not read the changes", result)
			end
			if is_other(result.out, at.path) then
				return say(("%s is a file where a folder was: use git"):format(at.path))
			end
			local parsed = hunks.parse(result.out)
			local hunk, change = hunks.at(parsed, at.line, at.side)
			if #parsed.hunks == 0 then
				return done(nil, result.out)
			elseif not hunk then
				return say("No hunk under the cursor", vim.log.levels.INFO)
			elseif not agrees(at, change) then
				return say("The file changed on disk: read it again first (:edit)")
			elseif #hunk.changes == 1 then
				return done(parsed.header .. hunk.text)
			elseif context > 1 then
				return try(context - 1)
			end
			say("This hunk cannot be separated from the next one: nothing was changed")
		end)
	end
	try(3)
end

local function apply(at, arguments, patch, said, failed)
	local command = { "apply", "--whitespace=nowarn" }
	runner.run(vim.list_extend(command, arguments), { cwd = at.root, stdin = patch }, function(result)
		if result.ok then
			say(("%s in %s"):format(said, at.path), vim.log.levels.INFO)
		else
			runner.report(("%s in %s"):format(failed, at.path), result)
		end
		for _, info in ipairs(vim.fn.getbufinfo({ bufloaded = 1 })) do
			if info.name == at.root .. "/" .. at.path or info.bufnr == at.buffer then
				vim.cmd.checktime(info.bufnr) -- read what git wrote
			end
		end
		git.refresh()
	end)
end

-- A file git does not know has one hunk, the whole of it: git learns its name
-- first, and forgets it again when the patch does not apply.
local function stage_new(at)
	local function stop(result)
		runner.report(("Could not stage %s"):format(at.path), result)
		git.refresh()
	end
	runner.run({ "add", "--intent-to-add", "--", at.path }, { cwd = at.root }, function(added)
		if not added.ok then
			return stop(added)
		end
		runner.run(diff_arguments(3, false, at.path), { cwd = at.root }, function(result)
			-- An empty or a binary file has no hunk to apply.
			local whole = result.ok and #hunks.parse(result.out).hunks == 1
			local command = whole and { "apply", "--cached", "--whitespace=nowarn" } or { "add", "--", at.path }
			runner.run(command, { cwd = at.root, stdin = whole and result.out or nil }, function(staged)
				if staged.ok then
					say(("Staged %s, a new file"):format(at.path), vim.log.levels.INFO)
					return git.refresh()
				end
				runner.run({ "rm", "--cached", "--quiet", "--", at.path }, { cwd = at.root }, function()
					stop(staged)
				end)
			end)
		end)
	end)
end

-- Why a diff is empty: call untracked() for a file git does not know.
local function explain_nothing(at, text, untracked)
	if text ~= "" then
		return say("This change has no hunks: use the review panel")
	end
	runner.run({ "ls-files", "--stage", "--", at.path }, { cwd = at.root }, function(result)
		if result.ok and result.out == "" then
			return untracked()
		end
		say("No hunk under the cursor", vim.log.levels.INFO)
	end)
end

--- Stage the hunk under the cursor. In the diff of a staged file it goes the
--- other way: the hunk leaves the index and stays in the file.
function hunks.stage()
	place(function(at)
		if at.renamed then
			return say("A renamed file is staged and unstaged as a whole, in the review panel")
		end
		find(at, function(patch, text)
			if not patch then
				return explain_nothing(at, text, function()
					stage_new(at)
				end)
			end
			if at.staged then
				return apply(at, { "--cached", "--reverse" }, patch, "Unstaged the hunk", "Could not unstage the hunk")
			end
			apply(at, { "--cached" }, patch, "Staged the hunk", "Could not stage the hunk")
		end)
	end)
end

--- Discard the hunk under the cursor after a confirmation.
function hunks.discard()
	place(function(at)
		if at.staged then
			return say("The hunk is staged: unstage it first")
		end
		find(at, function(patch, text)
			if not patch then
				return explain_nothing(at, text, function()
					say(("Git has no copy of %s: discard the file in the review panel"):format(at.path))
				end)
			end
			confirm(("Discard the hunk at line %d of %s?"):format(at.line, at.path), "Discard", function()
				if at.buffer and vim.api.nvim_buf_is_valid(at.buffer) and vim.bo[at.buffer].modified then
					return say("The file has unsaved changes: save or undo them first")
				end
				-- The question may have waited: only the hunk it was about goes.
				find(at, function(now)
					if now ~= patch then
						return say("The file changed meanwhile: nothing was discarded")
					end
					apply(at, { "--reverse" }, patch, "Discarded the hunk", "Could not discard the hunk")
				end)
			end)
		end)
	end)
end

return hunks
