-- The review panel: the changed files of the repository in the left dock, by
-- group, each with its diff one key away. Staging, unstaging and discarding
-- act on the one file under the cursor, and a discard asks first. The list
-- follows the repository: what another program changes shows up by itself.

local config = require("dwpvim.config")
local confirm = require("dwpvim.confirm")
local diff = require("dwpvim.git.diff")
local explorer = require("dwpvim.explorer")
local git = require("dwpvim.git")
local layout = require("dwpvim.layout")
local runner = require("dwpvim.git.runner")
local scratch = require("dwpvim.scratch")

local review = {}

local GROUPS = { "Staged", "Unstaged", "Untracked" }

local list = nil -- the buffer of the list, once it exists
local rows = {} -- by line: { group } for a header, { group, entry } for a file
local explorer_was_open = false

local function window()
	if list and vim.api.nvim_buf_is_valid(list) then
		return vim.fn.win_findbuf(list)[1]
	end
end

--- Is the list on screen?
function review.is_open()
	return window() ~= nil
end

-- 1. The rows.

local function in_group(entry, group)
	if group == "Staged" then
		return entry.staged
	elseif group == "Unstaged" then
		return entry.unstaged
	end
	return entry.untracked
end

local function letter(entry, group)
	if entry.untracked then
		return "?", "ExplorerMarkUntracked"
	elseif entry.conflict then
		return "U", "ExplorerMarkDeleted"
	elseif group == "Staged" then
		return entry.index, "ExplorerMarkStaged"
	end
	return entry.worktree, entry.worktree == "D" and "ExplorerMarkDeleted" or "ExplorerMarkChanged"
end

local function collect()
	local out = {}
	local files = git.current and git.current.files or {}
	local paths = vim.tbl_keys(files)
	table.sort(paths)
	for _, group in ipairs(GROUPS) do
		local members = vim.tbl_filter(function(path)
			return in_group(files[path], group)
		end, paths)
		if #members > 0 then
			out[#out + 1] = { group = group, count = #members }
			for _, path in ipairs(members) do
				out[#out + 1] = { group = group, entry = files[path] }
			end
		end
	end
	return out
end

local function selected()
	local win = window()
	return win and rows[vim.api.nvim_win_get_cursor(win)[1]] or nil
end

-- The line to stand on after the rows changed: the same file in the same
-- group, else the place where it was, so the next file comes up.
local function line_after(before, at)
	if before and before.entry then
		for i, row in ipairs(rows) do
			if row.entry and row.entry.path == before.entry.path and row.group == before.group then
				return i
			end
		end
	end
	local line = math.max(1, math.min(at, #rows))
	for _, i in ipairs({ line, line + 1, line - 1 }) do
		if rows[i] and rows[i].entry then
			return i
		end
	end
	return line
end

local function draw_list()
	local win = window()
	if not win then
		return
	end
	local before, at = selected(), vim.api.nvim_win_get_cursor(win)[1]
	rows = collect()
	local cells = vim.api.nvim_win_get_width(win)
	local lines, parts = {}, {}
	for i, row in ipairs(rows) do
		if row.entry then
			local mark, group = letter(row.entry, row.group)
			local path = scratch.fit(vim.fn.strtrans(row.entry.path), cells - 4, true)
			lines[i] = ("  %s %s"):format(mark, path)
			parts[i] = { { group, 2, 3 }, { "ReviewFile", 4, #lines[i] } }
		else
			lines[i] = ("%s (%d)"):format(row.group, row.count)
			parts[i] = { { "ReviewGroup", 0, #lines[i] } }
		end
	end
	if #lines == 0 then
		lines[1] = git.current and "No changes" or "Not in a git repository"
		parts[1] = { { "ReviewDim", 0, #lines[1] } }
	end
	scratch.write(list, lines, parts)
	vim.api.nvim_win_set_cursor(win, { math.min(line_after(before, at), #lines), 0 })
end

-- 2. The diff.

local function focus_list()
	local win = window()
	if win then
		vim.api.nvim_set_current_win(win)
	end
end

local function show(row)
	if not (row and row.entry) then
		return
	end
	diff.show(row.entry, row.group == "Staged", {
		root = git.current.root,
		on_close = function(asked)
			if asked then
				focus_list()
			end
		end,
	})
end

-- The repository changed: draw again, and bring the diff up to date. One whose
-- file left its group has nothing to show anymore. A diff that is still being
-- read is the choice of the user: it is read again, and the one before it only
-- when the file of the choice is gone.
local function follow()
	draw_list()
	local open = diff.current()
	local function again(now)
		local entry = git.current and git.current.root == now.root and git.current.files[now.entry.path]
		local group = now.staged and "Staged" or now.entry.untracked and "Untracked" or "Unstaged"
		if entry and in_group(entry, group) then
			diff.show(entry, now.staged, { root = now.root, focus = now.focus == true, on_close = now.on_close })
			return true
		end
	end
	local latest = diff.latest()
	if not latest or again(latest) or (open and open ~= latest and again(open)) then
		return
	end
	local win = vim.api.nvim_get_current_win()
	diff.close(open ~= nil and (win == open.left or win == open.right))
end

-- 3. The actions, each on one file.

local function absolute(entry)
	return git.current.root .. "/" .. entry.path
end

-- The loaded buffer of a file, or nil.
local function buffer_of(entry)
	local path = absolute(entry)
	for _, info in ipairs(vim.fn.getbufinfo({ bufloaded = 1 })) do
		if info.name == path or (info.name ~= "" and vim.uv.fs_realpath(info.name) == path) then
			return info.bufnr
		end
	end
end

-- What is in the editor and not on disk is not what would be staged or lost.
local function has_unsaved(entry)
	local buf = buffer_of(entry)
	if buf and vim.bo[buf].modified then
		vim.notify(("%s has unsaved changes: save or undo them first"):format(entry.path), vim.log.levels.WARN)
		return true
	end
	return false
end

local function warn(text, entry)
	vim.notify(text:format(entry.path), vim.log.levels.WARN)
end

local function is_folder(entry)
	local stat = vim.uv.fs_lstat(absolute(entry))
	return stat ~= nil and stat.type == "directory"
end

-- Is a file or a link where a folder of this path was? Git would remove it to
-- make the folder again.
local function is_blocked(entry)
	for parent in vim.fs.parents(entry.path) do
		local stat = parent ~= "." and vim.uv.fs_lstat(git.current.root .. "/" .. parent)
		if stat and stat.type ~= "directory" then
			return true
		end
	end
	return false
end

-- A path names everything below it as well. Is something below this file, in
-- the index or changed, because a folder took its place or the other way?
local function holds_others(entry)
	return vim.iter(git.current.files):any(function(path)
		return vim.startswith(path, entry.path .. "/")
	end)
end

-- Does the file still have the lines git marks a conflict with?
local function has_markers(entry)
	local there, lines = pcall(vim.fn.readfile, absolute(entry))
	return there and vim.iter(lines):any(function(line)
		return line:find("^<<<<<<< ") ~= nil or line:find("^>>>>>>> ") ~= nil
	end)
end

-- Run one command about one file, then read the repository again.
local function act(entry, arguments, said, failed)
	git.run(vim.list_extend(arguments, { "--", entry.path }), {}, function(result)
		if result.ok then
			vim.notify(("%s %s"):format(said, entry.path), vim.log.levels.INFO)
		else
			runner.report(("%s %s"):format(failed, entry.path), result)
		end
		local buf = buffer_of(entry)
		if buf then
			vim.cmd.checktime(buf) -- read what git wrote
		end
		git.refresh()
	end)
end

local function stage(row)
	if row.group == "Staged" then
		vim.notify(("%s is staged already"):format(row.entry.path), vim.log.levels.INFO)
	elseif row.entry.conflict and has_markers(row.entry) then
		warn("%s has a conflict: resolve it first", row.entry)
	elseif is_folder(row.entry) then
		-- The commit of a submodule is one entry; a folder is many files.
		git.run({ "ls-files", "--stage", "--", row.entry.path }, {}, function(result)
			if result.ok and result.out:find("^160000 ") then
				return act(row.entry, { "add" }, "Staged", "Could not stage")
			end
			warn("%s is a folder now: stage the files in it, or use git", row.entry)
		end)
	elseif holds_others(row.entry) then
		warn("%s is a file where a folder was: stage it with git", row.entry)
	elseif not has_unsaved(row.entry) then
		act(row.entry, { "add" }, "Staged", "Could not stage")
	end
end

local function unstage(row)
	local entry = row.entry
	if row.group ~= "Staged" then
		vim.notify(("%s is not staged"):format(entry.path), vim.log.levels.INFO)
		return
	end
	if holds_others(entry) then
		return warn("%s is a file and a folder in the changes: unstage it with git", entry)
	end
	-- A rename is two paths of one file.
	local function go(arguments)
		if entry.from and entry.index == "R" then
			vim.list_extend(arguments, { "--", entry.from, entry.path })
			return git.run(arguments, {}, function(result)
				if result.ok then
					vim.notify(("Unstaged %s"):format(entry.path), vim.log.levels.INFO)
				else
					runner.report(("Could not unstage %s"):format(entry.path), result)
				end
				git.refresh()
			end)
		end
		act(entry, arguments, "Unstaged", "Could not unstage")
	end
	-- Before the first commit there is no HEAD to restore from.
	git.run({ "rev-parse", "--verify", "--quiet", "HEAD" }, {}, function(head)
		go(head.ok and { "restore", "--staged" } or { "rm", "--cached", "--quiet", "--force" })
	end)
end

local function remove(entry)
	vim.uv.fs_unlink(absolute(entry), vim.schedule_wrap(function(err)
		if err then
			vim.notify(("Could not discard %s: %s"):format(entry.path, err), vim.log.levels.ERROR)
		else
			vim.notify(("Discarded %s"):format(entry.path), vim.log.levels.INFO)
		end
		git.refresh()
	end))
end

local function discard(row)
	local entry = row.entry
	if row.group == "Staged" then
		vim.notify(("%s is staged: unstage it first"):format(entry.path), vim.log.levels.WARN)
		return
	end
	if entry.path:sub(-1) == "/" then
		vim.notify(("%s is another repository: it is not discarded here"):format(entry.path), vim.log.levels.WARN)
		return
	end
	if entry.conflict then
		vim.notify(("%s has a conflict: resolve it first"):format(entry.path), vim.log.levels.WARN)
		return
	end
	if entry.worktree == "R" or entry.worktree == "C" then
		-- Git knows the new name and has no copy of what is in it.
		return warn("%s is renamed and git has no copy of it: stage it first", entry)
	end
	if has_unsaved(entry) then
		return
	end
	if is_folder(entry) then
		return warn("%s is a folder, with files git would remove or not touch: use git", entry)
	end
	if is_blocked(entry) then
		return warn("%s is in a folder that is a file now: nothing was discarded", entry)
	end
	if entry.untracked then
		confirm(("Discard %s? Git has no copy of it."):format(entry.path), "Discard", function()
			remove(entry)
		end)
	elseif entry.worktree == "A" then
		-- Added by its name only (git add --intent-to-add): no copy either.
		confirm(("Discard %s? Git has no copy of it."):format(entry.path), "Discard", function()
			git.run({ "rm", "--cached", "--quiet", "--force", "--", entry.path }, {}, function(result)
				if result.ok then
					return remove(entry)
				end
				runner.report(("Could not discard %s"):format(entry.path), result)
			end)
		end)
	else
		confirm(("Discard changes in %s?"):format(entry.path), "Discard", function()
			if is_folder(entry) or is_blocked(entry) then
				return warn("%s changed its place meanwhile: nothing was discarded", entry)
			end
			act(entry, { "restore" }, "Discarded changes in", "Could not discard")
		end)
	end
end

-- 4. The list in the dock.

local function keymap(buf)
	local function on_file(run)
		return function()
			local row = selected()
			if row and row.entry then
				run(row)
			end
		end
	end
	for _, row in ipairs({
		{ "<CR>", on_file(show), "Show the diff of the file" },
		{ "s", on_file(stage), "Stage the file" },
		{ "u", on_file(unstage), "Unstage the file" },
		{ "d", on_file(discard), "Discard the file after a confirmation" },
		{ "R", function() git.refresh() end, "Refresh the panel" },
		{ "q", function() review.close() end, "Close the panel" },
	}) do
		vim.keymap.set("n", row[1], row[2], { buffer = buf, nowait = true, desc = row[3] })
	end
	vim.keymap.set("n", "<LeftRelease>", function()
		local mouse = vim.fn.getmousepos()
		if mouse.winid == window() and rows[mouse.line] then
			vim.api.nvim_win_set_cursor(mouse.winid, { mouse.line, 0 })
			show(rows[mouse.line])
		end
	end, { buffer = buf, desc = "Show the diff of the file" })
end

local function open_list()
	if not (list and vim.api.nvim_buf_is_valid(list)) then
		list = scratch.new({ surface = "review", filetype = "dwpvim-review", keep = true })
		keymap(list)
	end
	local win = window()
	if win and vim.api.nvim_win_get_tabpage(win) == vim.api.nvim_get_current_tabpage() then
		return win
	end
	if win then
		vim.api.nvim_win_hide(win)
	else
		explorer_was_open = explorer.is_open()
	end
	if explorer.is_open() then
		explorer.close()
	end
	win = layout.open_dock(list, config.get("explorer.width"), "ReviewSelected")
	draw_list()
	return win
end

local function hide_list()
	local win = window()
	if win then
		if #vim.api.nvim_tabpage_list_wins(vim.api.nvim_win_get_tabpage(win)) == 1 then
			layout.edit_window()
		end
		pcall(vim.api.nvim_win_hide, win)
	end
end

--- Open the panel and focus its list. `first` goes on to the diff of the
--- first changed file.
---@param first? boolean
function review.open(first)
	git.with(function()
		vim.api.nvim_set_current_win(open_list())
		git.refresh(function()
			draw_list()
			if not first then
				return
			end
			for i, row in ipairs(rows) do
				if row.entry then
					vim.api.nvim_win_set_cursor(assert(window()), { i, 0 })
					return show(row)
				end
			end
		end)
	end)
end

--- Close the panel and its diff. The explorer returns if it was open.
function review.close()
	diff.close()
	if not review.is_open() then
		return
	end
	local edit = layout.edit_window()
	hide_list()
	if explorer_was_open then
		explorer.open()
	end
	vim.api.nvim_set_current_win(edit)
end

local group = vim.api.nvim_create_augroup("dwpvim_review", { clear = true })
local changed = { group = group, pattern = "DwpvimGitChanged", desc = "Bring the review panel up to date", callback = follow }
vim.api.nvim_create_autocmd("User", changed)
vim.api.nvim_create_autocmd("WinResized", {
	group = group,
	desc = "Fit the review list to its width",
	callback = function()
		if vim.tbl_contains(vim.v.event.windows or {}, window()) then
			vim.schedule(draw_list)
		end
	end,
})
layout.guard_dock(group, { is_open = review.is_open, open = open_list, close = hide_list })

return review
