-- The files used last, newest first, in one JSON file under the state
-- directory. The editor keeps what this session touched and merges it into
-- the store after a pause and at the exit, so two open editors do not erase
-- each other's files.

local config = require("dwpvim.config")

local uv = vim.uv
local recent = {}

local touched = {} -- the files of this session, newest first
local timer = nil

--- The file of the store.
function recent.path()
	return vim.fn.stdpath("state") .. "/dwpvim/recent.json"
end

-- Put `newer` in front of `older`, each path once, at most `limit` of them.
local function merged(newer, older, limit)
	local out, seen = {}, {}
	for _, paths in ipairs({ newer, older }) do
		for _, path in ipairs(paths) do
			if type(path) == "string" and not seen[path] and #out < limit then
				seen[path] = true
				out[#out + 1] = path
			end
		end
	end
	return out
end

local function decoded(text)
	local ok, paths = pcall(vim.json.decode, text or "")
	return ok and vim.islist(paths) and paths or {}
end

-- Read the store, merge and write it: in a coroutine with callbacks, or at
-- once at the exit. The new file replaces the old one in one step.
local function store(at_once)
	local path, limit, session = recent.path(), config.get("picker.recent_size"), vim.deepcopy(touched)
	if not pcall(vim.fn.mkdir, vim.fs.dirname(path), "p") then
		return -- nowhere to write: the list lasts as long as the editor
	end
	local thread
	local function call(name, ...)
		if at_once then
			return uv[name](...)
		end
		local arguments = { ... }
		arguments[#arguments + 1] = function(err, value)
			vim.schedule(function()
				coroutine.resume(thread, not err and (value == nil or value) or nil)
			end)
		end
		uv[name](unpack(arguments))
		return coroutine.yield()
	end
	local function work()
		local text = nil
		local fd = call("fs_open", path, "r", 384) -- 0600
		if fd then
			local stat = call("fs_fstat", fd)
			text = stat and stat.size > 0 and call("fs_read", fd, stat.size, 0) or nil
			call("fs_close", fd)
		end
		local paths = merged(session, decoded(text), limit)
		local draft = ("%s.%d"):format(path, uv.os_getpid())
		fd = call("fs_open", draft, "w", 384)
		if fd then
			call("fs_write", fd, vim.json.encode(paths), 0)
			call("fs_close", fd)
			call("fs_rename", draft, path)
		end
	end
	if at_once then
		return work()
	end
	thread = coroutine.create(work)
	coroutine.resume(thread)
end

--- Remember the file of a buffer. Only real files count, and not the texts
--- git asks for.
function recent.add(buf)
	if not vim.api.nvim_buf_is_valid(buf) or vim.bo[buf].buftype ~= "" then
		return
	end
	local path = vim.api.nvim_buf_get_name(buf)
	if path == "" or path:find("^%a[%w+.-]*://") or path:find("/.git/", 1, true) then
		return
	end
	touched = merged({ path }, touched, config.get("picker.recent_size"))
	if not timer then
		timer = assert(uv.new_timer())
		vim.api.nvim_create_autocmd("VimLeavePre", {
			group = vim.api.nvim_create_augroup("dwpvim_recent", { clear = true }),
			desc = "Keep the recent files",
			callback = function()
				timer:stop()
				store(true)
			end,
		})
	end
	timer:stop()
	timer:start(1000, 0, vim.schedule_wrap(function()
		store(false)
	end))
end

--- The recent files, newest first.
---@return string[]
function recent.list()
	local text = nil
	local file = io.open(recent.path(), "r")
	if file then
		text = file:read("*a")
		file:close()
	end
	return merged(touched, decoded(text), config.get("picker.recent_size"))
end

return recent
