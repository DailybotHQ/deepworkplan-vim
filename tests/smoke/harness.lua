-- The harness of the smokes. A smoke starts with
--   local h = dofile("tests/smoke/harness.lua")
-- and ends with h.done(), its last line. It counts assertions, keeps every
-- failure, and prints each line so that the output is valid UTF-8 whatever
-- the values hold (a raw byte is shown as <80>, a control character as ^P).
--
--   h.check(cond, fmt, ...)   one assertion; fmt formats the failure message
--   h.eq(got, want, label)    one assertion: got equals want (deeply, for tables)
--   h.scratch()               a fresh temporary directory, removed at exit
--   h.wait(fn, timeout_ms)    waits until fn() is true; true when it happened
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

vim.api.nvim_create_autocmd("VimLeavePre", { callback = remove_scratches })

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
