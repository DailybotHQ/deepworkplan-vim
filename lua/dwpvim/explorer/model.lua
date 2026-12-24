-- The tree of the explorer, without a window: folders are listed on demand
-- and asynchronously, each listing is cached and kept current by a watcher,
-- and one rule decides what is hidden. Every change ends in `on_change`.

local uv = vim.uv

local model = {}

--- Names that are never listed, whatever the configuration says. The same
--- list is in docs/CONFIGURATION.md.
model.junk = {
	[".git"] = true, node_modules = true, [".cache"] = true, dist = true,
	build = true, target = true, [".venv"] = true, __pycache__ = true,
}

local Tree = {}
Tree.__index = Tree

--- A tree over a folder. `opts` holds root, show_hidden, ignore (a list of
--- glob patterns for names), on_change, a function called in the main loop
--- after the tree changed, and on_disk, called when a watched folder did.
---@param opts table
function model.new(opts)
	local tree = setmetatable({
		root = opts.root,
		show_hidden = opts.show_hidden or false,
		on_change = opts.on_change or function() end,
		on_disk = opts.on_disk or function() end,
		expanded = {}, -- path -> true
		cache = {}, -- path -> the sorted entries of that folder
		waiting = {}, -- path -> the callbacks of a listing in flight
		stale = {}, -- path -> true: it changed while its listing was in flight
		watchers = {}, -- path -> uv_fs_event_t
		changed = {}, -- path -> true: to be listed again by the timer
		epoch = 0,
	}, Tree)
	tree:set_ignore(opts.ignore or {})
	tree.expanded[opts.root] = true
	return tree
end

--- Compile the ignore patterns; one that is not a glob is skipped.
function Tree:set_ignore(patterns)
	self.ignore = {}
	for _, pattern in ipairs(patterns) do
		local ok, glob = pcall(vim.glob.to_lpeg, pattern)
		if ok then
			self.ignore[#self.ignore + 1] = glob
		end
	end
end

--- Is an entry with this name left out of the tree?
function Tree:is_hidden(name)
	if model.junk[name] or (not self.show_hidden and name:sub(1, 1) == ".") then
		return true
	end
	for _, glob in ipairs(self.ignore) do
		if glob:match(name) then
			return true
		end
	end
	return false
end

local function in_order(a, b)
	if a.folder ~= b.folder then
		return a.folder
	end
	local x, y = a.name:lower(), b.name:lower()
	if x ~= y then
		return x < y
	end
	return a.name < b.name
end

-- List one folder off the main loop: done(entries) or done(nil, error). A
-- link counts as what it points to.
local function list(path, done)
	uv.fs_scandir(path, function(err, handle)
		if err or not handle then
			return done(nil, err or "unreadable")
		end
		local entries, pending, finished = {}, 0, false
		local function settle()
			if finished and pending == 0 then
				table.sort(entries, in_order)
				done(entries)
			end
		end
		while true do
			local name, kind = uv.fs_scandir_next(handle)
			if not name then
				break
			end
			local entry = { name = name, path = path:gsub("/$", "") .. "/" .. name, folder = kind == "directory" }
			entries[#entries + 1] = entry
			if kind ~= "directory" and kind ~= "file" then
				entry.link = kind == "link"
				pending = pending + 1
				uv.fs_stat(entry.path, function(_, stat)
					entry.folder = stat ~= nil and stat.type == "directory"
					pending = pending - 1
					settle()
				end)
			end
		end
		finished = true
		settle()
	end)
end

--- List a folder again and cache it, then call done(listed).
function Tree:load(path, done)
	local waiting = self.waiting[path]
	if waiting then
		waiting[#waiting + 1] = done or nil
		self.stale[path] = true
		return
	end
	self.waiting[path] = { done }
	local epoch = self.epoch
	self:watch(path) -- before it is read, so nothing is missed in between
	list(path, vim.schedule_wrap(function(entries)
		if epoch ~= self.epoch then
			return -- another root since then
		end
		local callbacks = self.waiting[path]
		self.waiting[path] = nil
		if self.stale[path] then
			self.stale[path] = nil
			self:load(path, function(listed)
				for _, callback in ipairs(callbacks) do
					callback(listed)
				end
			end)
			return
		end
		self.cache[path] = entries
		if entries then
			self:watch(path)
		else
			self:forget(path)
		end
		self.on_change()
		for _, callback in ipairs(callbacks) do
			callback(entries ~= nil)
		end
	end))
end

local function under(path, folder)
	return path == folder or vim.startswith(path, (folder:gsub("/$", "")) .. "/")
end

-- Drop what is known about a folder that is gone, and about all below it.
function Tree:forget(path)
	for _, known in ipairs({ self.expanded, self.cache }) do
		for other in pairs(known) do
			if under(other, path) and other ~= self.root then
				known[other] = nil
			end
		end
	end
	self:unwatch(path)
end

function Tree:expand(path, done)
	self.expanded[path] = true
	if self.cache[path] then
		self.on_change()
		if done then
			done(true)
		end
		return
	end
	self:load(path, done)
end

function Tree:collapse(path)
	if path ~= self.root then
		self.expanded[path] = nil
		-- Not watched while it is folded, so it is listed anew when opened.
		self.cache[path] = nil
		self:unwatch(path)
		self.on_change()
	end
end

--- Expand the folders above a path, then call done(row_path): the path, or
--- the deepest folder on the way that the tree shows.
function Tree:reveal(path, done)
	if not under(path, self.root) or path == self.root then
		return done(nil)
	end
	local rest = path:sub(#(self.root:gsub("/$", "")) + 2)
	local parts = vim.split(rest, "/", { plain = true })
	local folder = self.root
	local function step(i)
		if not self.cache[folder] then
			return done(folder)
		end
		local found
		for _, entry in ipairs(self.cache[folder]) do
			if entry.name == parts[i] and not self:is_hidden(entry.name) then
				found = entry
			end
		end
		if not found then
			return done(folder)
		end
		if i == #parts or not found.folder then
			return done(found.path)
		end
		folder = found.path
		self:expand(folder, function()
			step(i + 1)
		end)
	end
	self:expand(self.root, function()
		step(1)
	end)
end

--- The rows on screen, in order: the root, then every visible entry with
--- its depth.
function Tree:rows()
	local rows = { { path = self.root, folder = true, expanded = true, root = true, depth = 0 } }
	local function add(folder, depth)
		for _, entry in ipairs(self.cache[folder] or {}) do
			if not self:is_hidden(entry.name) then
				local expanded = entry.folder and self.expanded[entry.path] or false
				rows[#rows + 1] = {
					path = entry.path,
					name = entry.name,
					folder = entry.folder,
					link = entry.link,
					expanded = expanded,
					depth = depth,
				}
				if expanded then
					add(entry.path, depth + 1)
				end
			end
		end
	end
	add(self.root, 0)
	return rows
end

--- List every expanded folder again, then call done().
function Tree:refresh(done)
	local pending = 1
	local function settle()
		pending = pending - 1
		if pending == 0 and done then
			done()
		end
	end
	for path in pairs(self.expanded) do
		pending = pending + 1
		self:load(path, settle)
	end
	settle()
end

--- Start over at another root.
function Tree:set_root(root, done)
	self:stop()
	self.root = root
	self.expanded, self.cache = { [root] = true }, {}
	self:load(root, done)
end

--- Watch a listed folder; what changes in it is listed again, a burst of
--- events once.
function Tree:watch(path)
	if self.watchers[path] then
		return
	end
	local watcher = uv.new_fs_event()
	if not watcher then
		return
	end
	local started = watcher:start(path, {}, function()
		self.changed[path] = true
		self.timer = self.timer or assert(uv.new_timer())
		self.timer:start(120, 0, vim.schedule_wrap(function()
			local paths = self.changed
			self.changed = {}
			self.on_disk()
			for changed in pairs(paths) do
				if self.expanded[changed] then
					self:load(changed)
				end
			end
		end))
	end)
	if started then
		self.watchers[path] = watcher
	else
		watcher:close()
	end
end

function Tree:unwatch(path)
	for other, watcher in pairs(self.watchers) do
		if under(other, path) then
			self.watchers[other] = nil
			watcher:stop()
			watcher:close()
		end
	end
end

--- Drop every listing in flight, every watcher and the timer.
function Tree:stop()
	self.epoch = self.epoch + 1
	self.waiting, self.stale, self.changed = {}, {}, {}
	self:unwatch("/") -- every path is below it
	if self.timer then
		self.timer:stop()
		self.timer:close()
		self.timer = nil
	end
end

model.under = under

return model
