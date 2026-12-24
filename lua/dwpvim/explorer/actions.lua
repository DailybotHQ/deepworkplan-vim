-- The file operations of the explorer. Each one reports an error as a
-- message and never throws, nothing is replaced or removed without the
-- confirmation, and a link is never followed: deleting one removes the link.

local confirm = require("dwpvim.confirm")
local model = require("dwpvim.explorer.model")

local uv = vim.uv
local actions = {}

--- What `x` or `c` took: { path, cut } or nil.
actions.clipboard = nil

local function report(message)
	vim.notify(message, vim.log.levels.INFO)
end

local function complain(message)
	vim.notify(message, vim.log.levels.ERROR)
end

local function short(path)
	return vim.fn.fnamemodify(path, ":~:.")
end

-- Is there something at the path, a dangling link included?
local function exists(path)
	return uv.fs_lstat(path) ~= nil
end

local function same_file(a, b)
	local x, y = uv.fs_lstat(a), uv.fs_lstat(b)
	return x ~= nil and y ~= nil and x.ino == y.ino and x.dev == y.dev
end

-- The names in a folder, or nil with the reason: a folder that cannot be read
-- is not an empty one.
local function names_in(path)
	local listing, err = uv.fs_scandir(path)
	if not listing then
		return nil, err
	end
	local names = {}
	for name in uv.fs_scandir_next, listing do
		names[#names + 1] = name
	end
	return names
end

-- Remove a file, a link or a whole folder.
local function remove(path)
	local stat, err = uv.fs_lstat(path)
	if not stat then
		return nil, err
	end
	if stat.type ~= "directory" then
		return uv.fs_unlink(path)
	end
	local names, unreadable = names_in(path)
	if not names then
		return nil, unreadable
	end
	for _, name in ipairs(names) do
		local ok, failure = remove(path .. "/" .. name)
		if not ok then
			return nil, failure
		end
	end
	return uv.fs_rmdir(path)
end

-- Copy a file, a link or a whole folder to a path where nothing is.
local function copy(from, to)
	local stat, err = uv.fs_lstat(from)
	if not stat then
		return nil, err
	end
	if stat.type == "link" then
		local target, failure = uv.fs_readlink(from)
		if not target then
			return nil, failure
		end
		return uv.fs_symlink(target, to)
	end
	if stat.type ~= "directory" then
		return uv.fs_copyfile(from, to, { excl = true })
	end
	local names, unreadable = names_in(from)
	if not names then
		return nil, unreadable
	end
	local made, failure = uv.fs_mkdir(to, 448) -- 0700, until it is full
	if not made then
		return nil, failure
	end
	for _, name in ipairs(names) do
		local ok, problem = copy(from .. "/" .. name, to .. "/" .. name)
		if not ok then
			return nil, problem
		end
	end
	return uv.fs_chmod(to, stat.mode % 512)
end

-- Move; across file systems a move is a copy and then a removal.
local function move(from, to)
	local ok, err, code = uv.fs_rename(from, to)
	if ok or code ~= "EXDEV" then
		return ok, err
	end
	ok, err = copy(from, to)
	if not ok then
		remove(to)
		return nil, err
	end
	return remove(from)
end

-- The open buffers of what is at a path or below it.
local function buffers_at(path)
	return vim.tbl_filter(function(info)
		return info.name ~= "" and model.under(info.name, path)
	end, vim.fn.getbufinfo({ bufloaded = 1 }))
end

-- The open buffers of a moved path follow it, so a later save does not bring
-- the old file back.
local function follow_buffers(from, to)
	for _, info in ipairs(buffers_at(from)) do
		local target = to .. info.name:sub(#from + 1)
		-- The buffer of the file that was replaced gives the name up. Its
		-- text is gone from the disk, and it was not modified (place()).
		for _, other in ipairs(buffers_at(target)) do
			if other.name == target and other.bufnr ~= info.bufnr and not vim.bo[other.bufnr].modified then
				for _, win in ipairs(other.windows) do
					vim.api.nvim_win_set_buf(win, info.bufnr)
				end
				pcall(vim.api.nvim_buf_delete, other.bufnr, { force = true })
			end
		end
		local renamed = pcall(vim.api.nvim_buf_set_name, info.bufnr, target)
		if renamed then
			-- Neovim keeps the old name as an unlisted buffer.
			local old = vim.fn.bufnr("^" .. vim.fn.escape(info.name, "\\^$.*[]~") .. "$")
			if old > 0 and old ~= info.bufnr and vim.fn.buflisted(old) == 0 then
				pcall(vim.api.nvim_buf_delete, old, {})
			end
			-- Reading it again tells Neovim that the file is its own. A
			-- modified buffer keeps its text and asks for `:w!` once.
			if not vim.bo[info.bufnr].modified then
				vim.api.nvim_buf_call(info.bufnr, function()
					vim.cmd("silent! edit")
				end)
			end
		end
	end
end

-- Run an operation that puts something at `to`. What is there already is
-- replaced only after a confirmation, and it is set aside until the
-- operation worked, so a failure loses nothing.
local function place(to, question, run, done)
	local function unsaved()
		local held = vim.iter(buffers_at(to)):find(function(info)
			return vim.bo[info.bufnr].modified
		end)
		return held and ("%s has unsaved changes: save or undo them first"):format(short(held.name)) or nil
	end
	-- Also when nothing is on disk: the buffer may be a file that is not written yet.
	if unsaved() then
		return done(nil, unsaved())
	end
	if not exists(to) then
		local ok, err = run()
		return done(ok, err)
	end
	confirm(question, "Overwrite", function()
		if unsaved() then
			return done(nil, unsaved())
		end
		local aside = ("%s.dwpvim-%d"):format(to, uv.hrtime())
		local ok, err = uv.fs_rename(to, aside)
		if not ok then
			return done(nil, err)
		end
		ok, err = run()
		if ok then
			local removed, problem = remove(aside)
			if not removed then
				complain(("The replaced file is still at %s: %s"):format(short(aside), problem))
			end
		else
			local back, problem = uv.fs_rename(aside, to)
			if not back then
				complain(("What was at %s is now at %s: %s"):format(short(to), short(aside), problem))
			end
		end
		done(ok, err)
	end, "Cancel")
end

local function finish(done, success, failure, result)
	return function(ok, err)
		if ok then
			report(success)
			done(result)
		else
			complain(("%s: %s"):format(failure, err or "unknown error"))
			done(nil)
		end
	end
end

-- A typed name as a path in a folder, or nil with a message.
local function named(folder, input)
	local name = input and vim.trim(input):gsub("/+$", "") or ""
	if #name == 0 then
		return nil
	end
	for part in vim.gsplit(name, "/", { plain = true }) do
		if part == "" or part == "." or part == ".." then
			complain(("Not a name: %s"):format(name))
			return nil
		end
	end
	return folder:gsub("/$", "") .. "/" .. name
end

--- Create a file or a folder in `folder`; a name with slashes creates the
--- folders on the way. done(path) gets the new path, or nil.
function actions.create(folder, as_folder, done)
	vim.ui.input({ prompt = as_folder and "New folder: " or "New file: " }, function(input)
		local path = named(folder, input)
		if not path then
			return done(nil)
		end
		if exists(path) then
			complain(("%s exists already"):format(short(path)))
			return done(nil)
		end
		local finished = finish(done, "Created " .. short(path), "Could not create " .. short(path), path)
		local made, problem = pcall(vim.fn.mkdir, as_folder and path or vim.fs.dirname(path), "p")
		if not made then
			return finished(nil, problem)
		end
		if as_folder then
			return finished(true)
		end
		local fd, err = uv.fs_open(path, "wx", 420) -- 0644
		if fd then
			uv.fs_close(fd)
		end
		finished(fd ~= nil, err)
	end)
end

--- Rename what is at `path`, within its folder or, with slashes, below it.
function actions.rename(path, done)
	local name = vim.fs.basename(path)
	vim.ui.input({ prompt = "Rename to: ", default = name }, function(input)
		local target = named(vim.fs.dirname(path), input)
		if not target or target == path then
			return done(nil)
		end
		if model.under(target, path) then
			complain(("%s cannot move into itself"):format(short(path)))
			return done(nil)
		end
		local finished = finish(function(result)
			if result then
				follow_buffers(path, target)
			end
			done(result)
		end, ("Renamed %s to %s"):format(name, short(target)), "Could not rename " .. short(path), target)
		local function run()
			local made, problem = pcall(vim.fn.mkdir, vim.fs.dirname(target), "p")
			if not made then
				return nil, problem
			end
			return move(path, target)
		end
		if vim.fn.tolower(path) == vim.fn.tolower(target) and same_file(path, target) then
			return finished(run()) -- only the case changes
		end
		local question = ("Rename %s to %s? %s exists and is replaced."):format(name, short(target), short(target))
		place(target, question, run, finished)
	end)
end

--- Delete what is at `path`, after the confirmation.
function actions.delete(path, done)
	local stat = uv.fs_lstat(path)
	local what = stat and stat.type == "directory" and " and everything in it" or ""
	confirm(("Delete %s%s?"):format(short(path), what), "Delete", function()
		finish(done, "Deleted " .. short(path), "Could not delete " .. short(path), path)(remove(path))
	end)
end

--- Remember a path for `p`.
function actions.take(path, cut)
	actions.clipboard = { path = path, cut = cut }
	report(("%s %s"):format(cut and "Cut" or "Copied", short(path)))
end

--- Put the remembered path into `folder`.
function actions.paste(folder, done)
	local item = actions.clipboard
	if not item then
		complain("Nothing to paste: take a file with x or c first")
		return done(nil)
	end
	local from = item.path
	local to = folder:gsub("/$", "") .. "/" .. vim.fs.basename(from)
	local refusal = not exists(from) and "%s is gone"
		or (to == from or same_file(from, to)) and "%s is already there"
		or model.under(folder, from) and "%s cannot go into itself"
		or model.under(from, to) and "%s is inside the folder it would replace"
	if refusal then
		complain(refusal:format(short(from)))
		return done(nil)
	end
	local verb = item.cut and "Moved" or "Copied"
	local finished = finish(function(result)
		if result and item.cut then
			actions.clipboard = nil
			follow_buffers(from, to)
		end
		done(result)
	end, ("%s %s to %s"):format(verb, short(from), short(to)), "Could not paste " .. short(from), to)
	local question = ("Paste %s here? %s exists and is replaced."):format(vim.fs.basename(from), short(to))
	place(to, question, function()
		local ok, err = (item.cut and move or copy)(from, to)
		if not ok and not item.cut then
			remove(to) -- what a failed copy left behind
		end
		return ok, err
	end, finished)
end

--- Yank a path to the unnamed register and, when there is one, to the system
--- clipboard.
function actions.yank(path)
	vim.fn.setreg('"', path)
	if vim.fn.has("clipboard") == 1 then
		pcall(vim.fn.setreg, "+", path)
	end
	report("Yanked " .. short(path))
end

return actions
