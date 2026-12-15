-- The one way the editor runs git: asynchronously, with a timeout, with fixed
-- arguments and no shell. The callback runs in the main loop, exactly once,
-- also when git is missing.

local runner = {}

-- A file name is a file name and never a pattern, and a command that only
-- reads takes no lock another git would wait for. Git must not ask for a
-- password in the terminal the editor draws in.
local FIXED = { "git", "--literal-pathspecs", "-c", "core.quotepath=off" }
local ENV = { GIT_TERMINAL_PROMPT = "0", GIT_OPTIONAL_LOCKS = "0", LC_ALL = "C" }

--- Run `git <arguments>`. `opts` holds cwd, stdin (a string), timeout in
--- milliseconds (10 seconds by default), env, and detach for a command that
--- must not reach the terminal. done() gets { ok, code, out, err }; `err` is
--- one readable text.
---@param arguments string[]
---@param opts { cwd: string, stdin?: string, timeout?: integer, env?: table, detach?: boolean }
---@param done fun(result: { ok: boolean, code: integer, out: string, err: string })
function runner.run(arguments, opts, done)
	local timeout = opts.timeout or 10000
	local finish = vim.schedule_wrap(function(result)
		local err = vim.trim(result.stderr or "")
		if result.code == 124 and err == "" then
			err = ("git %s took longer than %d seconds"):format(arguments[1], math.floor(timeout / 1000))
		elseif result.code ~= 0 and err == "" then
			err = ("git %s failed with exit code %d"):format(arguments[1], result.code)
		end
		done({ ok = result.code == 0, code = result.code, out = result.stdout or "", err = err })
	end)
	local started, why = pcall(vim.system, vim.list_extend(vim.deepcopy(FIXED), arguments), {
		cwd = opts.cwd,
		stdin = opts.stdin,
		env = vim.tbl_extend("force", ENV, opts.env or {}),
		timeout = timeout,
		detach = opts.detach,
	}, finish)
	if not started then
		local missing = vim.fn.executable("git") == 0
		finish({ code = -1, stderr = missing and "git not found" or tostring(why) })
	end
end

--- Say that something failed, with the words of git.
---@param what string
---@param result { err: string }
function runner.report(what, result)
	vim.notify(("%s: %s"):format(what, result.err), vim.log.levels.ERROR)
end

return runner
