-- The harness of the smokes. A smoke starts with
--   local h = dofile("tests/smoke/harness.lua")
-- and ends with h.done(), its last line. It counts assertions, keeps every
-- failure, and prints each line so that the output is valid UTF-8 whatever
-- the values hold (a raw byte is shown as <80>, a control character as ^P).
--
--   h.check(cond, fmt, ...)   one assertion; fmt formats the failure message
--   h.eq(got, want, label)    one assertion: got equals want (deeply, for tables)
--   h.scratch()               a fresh temporary directory, removed at exit
--   h.repository(files)       a fresh git repository with one commit
--   h.wait(fn, timeout_ms)    waits until fn() is true; true when it happened
--   h.child(opts)             the real configuration in a second, fully started
--                             editor, driven from the smoke (see below)
--   h.done()                  OK <name>: <N> assertions and quit, or every
--                             failure and a non-zero exit
--
-- The name of a smoke is the name of its file: boot.lua is "boot", and
-- tests/smoke/run.sh reads its OK line. The file is the first one on the
-- stack above this harness.
local name = "smoke"
for level = 2, 8 do
	local source = debug.getinfo(level, "S").source
	if source == nil then
		break
	end
	local file = source:match("@.*/([^/]+)%.lua$")
	if file and file ~= "harness" then
		name = file
		break
	end
end

local harness = {}

-- A smoke that waits for something that never comes must fail and not hang:
-- after this time the process ends, whatever it is doing.
local LONGEST = 180000
local watchdog = assert(vim.uv.new_timer())
watchdog:start(LONGEST, 0, function()
	io.stderr:write(("FAIL %s: still running after %d seconds\n"):format(name, LONGEST / 1000))
	os.exit(1)
end)

harness.count = 0
harness.failures = {}
harness.name = name

-- Every line printed goes through strtrans, so a raw byte never reaches the
-- terminal: the output stays valid UTF-8.
local function out(line)
	print(vim.fn.strtrans(line))
end

-- A value for a message.
local function show(value)
	if type(value) == "string" then
		return '"' .. value .. '"'
	end
	return vim.inspect(value, { newline = " " })
end

--- One assertion. Returns whether the condition held.
---@param cond boolean
---@param fmt string the failure message, as string.format takes it
---@return boolean
function harness.check(cond, fmt, ...)
	harness.count = harness.count + 1
	local held = cond and true or false
	if not held then
		local ok, message = pcall(string.format, fmt, ...)
		harness.failures[#harness.failures + 1] = ok and message
			or (fmt .. " (the message itself did not format: " .. tostring(message) .. ")")
	end
	return held
end

--- One assertion: `got` equals `want`. Tables compare deeply.
function harness.eq(got, want, label)
	if vim.deep_equal(got, want) then
		harness.count = harness.count + 1
		return true
	end
	return harness.check(false, "%s: got %s, want %s", label or "value", show(got), show(want))
end

local scratches = {}

--- A fresh, empty, private temporary directory. It is removed when the smoke
--- ends.
---@return string
function harness.scratch()
	local dir = vim.fn.tempname() .. ".dwpvim-scratch"
	vim.fn.mkdir(dir, "p", "0o700")
	scratches[#scratches + 1] = dir
	return dir
end

--- A fresh git repository, apart from the settings of the person who runs the
--- smoke: { dir, git(...), write(path, lines), read(path) }. git(...) runs a
--- command there and returns its output; a failure fails the smoke. `files`,
--- path -> lines, are the first commit.
---@param files? table<string, string[]>
---@return table
function harness.repository(files)
	for name, value in pairs({
		GIT_CONFIG_GLOBAL = "/dev/null", GIT_CONFIG_SYSTEM = "/dev/null",
		GIT_AUTHOR_NAME = "Smoke", GIT_AUTHOR_EMAIL = "smoke@example.com",
		GIT_COMMITTER_NAME = "Smoke", GIT_COMMITTER_EMAIL = "smoke@example.com",
	}) do
		vim.env[name] = value
	end
	local repository = { dir = vim.uv.fs_realpath(harness.scratch()) }
	function repository.git(...)
		local result = vim.system({ "git", ... }, { cwd = repository.dir }):wait()
		harness.check(result.code == 0, "git %s: %s", table.concat({ ... }, " "), result.stderr)
		return result.stdout
	end
	function repository.write(path, lines)
		local full = repository.dir .. "/" .. path
		vim.fn.mkdir(vim.fs.dirname(full), "p")
		vim.fn.writefile(lines, full)
	end
	function repository.read(path)
		local full = repository.dir .. "/" .. path
		-- One step: a child may delete the file between a check and the read.
		local there, lines = pcall(vim.fn.readfile, full)
		return there and lines or nil
	end
	repository.git("init", "-q", "-b", "main")
	if files then
		for path, lines in pairs(files) do
			repository.write(path, lines)
		end
		repository.git("add", "-A")
		repository.git("commit", "-q", "-m", "the first commit")
	end
	return repository
end

local function remove_scratches()
	for _, dir in ipairs(scratches) do
		if vim.fn.isdirectory(dir) == 1 then
			vim.fn.delete(dir, "rf")
		end
	end
	scratches = {}
end

--- Wait until fn() returns true, at most timeout_ms (1000 by default).
--- Events run while waiting. Returns whether it happened.
---@param fn fun(): boolean
---@param timeout_ms? integer
---@return boolean
function harness.wait(fn, timeout_ms)
	return vim.wait(timeout_ms or 1000, function()
		return fn() == true
	end, 5)
end

local children = {}

--- Boot the real configuration in a second headless editor and wait for it to
--- finish starting. A smoke runs on the command line of its own editor, where
--- VimEnter has not fired yet and OptionSet stays silent; what happens at and
--- after the start is asserted in a child.
---   opts.cwd      the working directory (a fresh scratch directory by default)
---   opts.args     the arguments, such as { "a.txt" }
---   opts.project  a table written as the .dwpvim.json of that directory
---   opts.env      extra environment variables
--- The child has: lua(code, ...) runs Lua in it and returns the value;
--- type(text) types keys as a terminal does and returns at once, for what
--- stays in insert mode, where keys() would never return; keys(text) types keys in the notation of mappings and waits for them;
--- wait(code, ms) waits until the Lua expression is true; screen() the rows
--- of the grid; messages(); exits(code) whether Neovim quits after that Lua;
--- stop().
function harness.child(given)
	local opts = given or {}
	local child = { cwd = opts.cwd or harness.scratch() }
	if opts.project then
		vim.fn.writefile({ vim.json.encode(opts.project) }, child.cwd .. "/.dwpvim.json")
	end
	local command = { vim.v.progpath, "--embed", "--headless", "-i", "NONE" }
	vim.list_extend(command, { "--cmd", "set columns=120 lines=40" })
	vim.list_extend(command, opts.args or {})
	local job = vim.fn.jobstart(command, { rpc = true, cwd = child.cwd, env = opts.env })
	assert(job > 0, "the child editor did not start")
	children[#children + 1] = job

	function child.lua(code, ...)
		return vim.rpcrequest(job, "nvim_exec_lua", code, { ... })
	end
	function child.keys(text)
		vim.rpcrequest(job, "nvim_feedkeys", vim.keycode(text), "xt", false)
	end
	function child.type(text)
		vim.rpcrequest(job, "nvim_input", text)
	end
	function child.wait(code, timeout_ms)
		return harness.wait(function()
			return child.lua("return (" .. code .. ") and true or false")
		end, timeout_ms or 10000)
	end
	function child.screen()
		return child.lua([[
			vim.cmd("redraw!")
			local rows = {}
			for row = 1, vim.o.lines do
				local cells = {}
				for column = 1, vim.o.columns do
					cells[column] = vim.fn.screenstring(row, column)
				end
				rows[row] = (table.concat(cells):gsub("%s+$", ""))
			end
			return rows
		]])
	end
	function child.messages()
		return child.lua('return vim.api.nvim_exec2("messages", { output = true }).output')
	end
	function child.exits(code)
		vim.rpcnotify(job, "nvim_exec_lua", code, {})
		return vim.fn.jobwait({ job }, 3000)[1] >= 0
	end
	function child.stop()
		vim.fn.jobstop(job)
		vim.fn.jobwait({ job }, 2000)
	end

	assert(child.wait("vim.v.vim_did_enter == 1"), "the child editor did not finish starting")
	return child
end

local function stop_children()
	for _, job in ipairs(children) do
		vim.fn.jobstop(job)
	end
	children = {}
end

vim.api.nvim_create_autocmd("VimLeavePre", {
	callback = function()
		stop_children()
		remove_scratches()
	end,
})

--- The last line of the smoke. Prints the result and exits: `qa!` when green,
--- `cquit 1` with every failure when not.
function harness.done()
	-- A line of its own, even when something echoed without a newline before.
	print("")
	if #harness.failures == 0 then
		out(("OK %s: %d assertions"):format(harness.name, harness.count))
		remove_scratches()
		vim.cmd("qa!")
		return
	end
	out(("FAIL %s: %d of %d assertions failed"):format(harness.name, #harness.failures, harness.count))
	for i, failure in ipairs(harness.failures) do
		out(("%d) %s"):format(i, failure))
	end
	remove_scratches()
	vim.cmd("cquit 1")
end

return harness
