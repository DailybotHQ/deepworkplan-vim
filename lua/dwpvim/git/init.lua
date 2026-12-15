-- What the editor knows about the repository it is in, and who hears of it:
-- the marks of the explorer, the branch of the status line and the signs of
-- the buffers. The repository is the one of the working directory, or else
-- the one of the current file.
--
--   current            { root, gitdir, files, branch } or nil
--   refresh(done)      read it again; a burst of calls runs git once or twice
--   entry(path)        the state of a file, by its absolute path
--   User DwpvimGitChanged  fires after every refresh

local explorer = require("dwpvim.explorer")
local layout = require("dwpvim.layout")
local runner = require("dwpvim.git.runner")
local signs = require("dwpvim.git.signs")
local status = require("dwpvim.git.status")
local statusline = require("dwpvim.statusline")

local git = { current = nil }

local folders = {} -- absolute path -> the mark of a folder that holds changes
local running, waiting = false, nil
local said = {} -- failures that were reported already

local function absolute(path)
	return git.current.root .. "/" .. path
end

-- The mark of one changed file: a letter, and the group of its state.
local function mark_of(entry)
	if entry.untracked then
		return { text = "?", group = "ExplorerMarkUntracked" }
	end
	if entry.conflict then
		return { text = "U", group = "ExplorerMarkDeleted" }
	end
	local letter = entry.unstaged and entry.worktree or entry.index
	letter = letter == "C" and "A" or letter == "T" and "M" or letter
	local group = "ExplorerMarkStaged"
	if entry.unstaged then
		group = letter == "D" and "ExplorerMarkDeleted" or "ExplorerMarkChanged"
	end
	return { text = letter, group = group }
end

-- A folder is marked when something in it changed: as staged only when all of
-- it is.
local function mark_folders()
	folders = {}
	for path, entry in pairs(git.current and git.current.files or {}) do
		local group = entry.staged and not entry.unstaged and "ExplorerMarkStaged" or "ExplorerMarkChanged"
		local parent = path:match("^(.*)/[^/]*$")
		while parent do
			local known = folders[absolute(parent)]
			if not known or group == "ExplorerMarkChanged" then
				folders[absolute(parent)] = { text = "*", group = group }
			end
			parent = parent:match("^(.*)/[^/]*$")
		end
	end
end

--- The state of a file by its absolute path, or nil when it did not change.
---@param path string
---@return table?
function git.entry(path)
	local now = git.current
	if now and vim.startswith(path, now.root .. "/") then
		return now.files[path:sub(#now.root + 2)]
	end
end

local function provide(path, folder)
	if folder then
		return folders[path]
	end
	local entry = git.entry(path)
	return entry and mark_of(entry) or nil
end

-- The folder of git, for what happens outside the editor: a commit, a stage
-- or a switch of the branch in another terminal.
local watcher, watched, soon = nil, nil, nil
local function refresh_soon()
	soon = soon or assert(vim.uv.new_timer())
	soon:start(80, 0, vim.schedule_wrap(function()
		git.refresh()
	end))
end
local function watch(folder)
	if folder == watched then
		return
	end
	if watcher then
		watcher:stop()
		watcher:close()
		watcher = nil
	end
	watched = folder
	if not folder then
		return
	end
	watcher = vim.uv.new_fs_event()
	local ok = watcher and watcher:start(folder, {}, function(_, name)
		if not name or name == "index" or name:find("^[A-Z_]*HEAD$") then
			refresh_soon()
		end
	end)
	if watcher and not ok then
		watcher:close()
		watcher = nil
	end
end

local function say_once(reason)
	if not said[reason] then
		said[reason] = true
		vim.notify(("Git status: %s"):format(reason), vim.log.levels.WARN)
	end
end

local function publish(now)
	git.current = now
	mark_folders()
	watch(now and now.gitdir)
	statusline.set({ branch = now and now.branch or vim.NIL })
	explorer.render()
	signs.update_visible()
	running = false
	local callbacks = waiting
	waiting = nil
	vim.api.nvim_exec_autocmds("User", { pattern = "DwpvimGitChanged", modeline = false })
	if callbacks then
		git.refresh(function()
			for _, callback in ipairs(callbacks) do
				callback()
			end
		end)
	end
end

-- The folders to ask, in order: the working directory, then the one of the
-- file in the edit window.
local function candidates()
	local out = { vim.fn.getcwd() }
	local win = layout.edit_windows()[1]
	local name = win and vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(win)) or ""
	if name ~= "" and not name:find("^%a[%w+.-]*://") then
		out[2] = vim.fs.dirname(name)
	end
	return out
end

--- Read the repository again, then call done(). A call while git runs waits
--- for one more run, so done() never sees what was true before the call.
---@param done? fun()
function git.refresh(done)
	if running then
		waiting = waiting or {}
		waiting[#waiting + 1] = done
		return
	end
	running = true
	local function finish(now)
		publish(now)
		if done then
			done()
		end
	end
	local folders_to_ask = candidates()
	local function ask(i)
		if not folders_to_ask[i] then
			return finish(nil)
		end
		status.locate(folders_to_ask[i], function(repository, reason)
			if reason then
				say_once(reason)
			end
			if not repository then
				return ask(i + 1)
			end
			status.read(repository.root, function(files, branch, failure)
				if failure then
					say_once(failure.err)
					return finish(nil)
				end
				repository.files, repository.branch = files, branch
				finish(repository)
			end)
		end)
	end
	ask(1)
end

--- Run a git command in the current repository, or say that there is none.
---@param arguments string[]
---@param opts table
---@param done fun(result: table)
---@return boolean started
function git.run(arguments, opts, done)
	if not git.current then
		vim.notify("Not in a git repository", vim.log.levels.WARN)
		return false
	end
	runner.run(arguments, vim.tbl_extend("force", { cwd = git.current.root }, opts), done)
	return true
end

--- Call run(repository) once the repository is known, or say that there is
--- none. The state may be read for the first time here.
---@param run fun(repository: table)
function git.with(run)
	local function go()
		if git.current then
			run(git.current)
		elseif vim.fn.executable("git") == 0 then
			vim.notify("git not found", vim.log.levels.ERROR)
		else
			vim.notify("Not in a git repository", vim.log.levels.WARN)
		end
	end
	if git.current then
		return go()
	end
	git.refresh(go)
end

local group = vim.api.nvim_create_augroup("dwpvim_git", { clear = true })
local function on(events, desc, run, pattern)
	vim.api.nvim_create_autocmd(events, { group = group, pattern = pattern, desc = desc, callback = run })
end
on({ "BufWritePost", "FocusGained", "DirChanged", "ShellCmdPost", "VimResume" }, "Read the git status", refresh_soon)
on("User", "Read the git status after a change on disk", refresh_soon, "DwpvimTreeChanged")
on("BufWinEnter", "Draw the change signs of a file", function(event)
	if git.current then
		signs.update(event.buf)
	elseif vim.bo[event.buf].buftype == "" then
		refresh_soon() -- perhaps the first file inside a repository
	end
end)
on("BufWipeout", "Forget the change signs of a buffer", function(event)
	signs.drop(event.buf)
end)
on("VimLeavePre", "Stop watching the repository", function()
	watch(nil)
end)

explorer.set_mark_provider(provide)
git.refresh()

return git
