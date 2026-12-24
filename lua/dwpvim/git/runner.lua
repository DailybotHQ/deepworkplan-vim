-- The one way the editor runs git: asynchronously, with a timeout, with fixed
-- arguments and no shell. The callback runs in the main loop, exactly once,
-- also when git is missing.

local runner = {}

-- A file name is a file name and never a pattern, and a command that only
-- reads takes no lock another git would wait for. Git must not ask for a
-- password in the terminal the editor draws in.
--
-- The settings of a repository come with it, when it was unpacked and not
-- cloned, or when it hides a bare one in a folder. Looking at it must not run
-- what they name: no file system monitor, no check of signatures, no bare
-- repository that nobody asked for.
--- The start of every command.
runner.FIXED = {
	"git", "--literal-pathspecs", "-c", "core.quotepath=off", "-c", "core.fsmonitor=false",
	"-c", "log.showSignature=false", "-c", "safe.bareRepository=explicit",
}
-- Nor may it fetch an object that is missing, from where the settings say.
local ENV = { GIT_TERMINAL_PROMPT = "0", GIT_OPTIONAL_LOCKS = "0", GIT_NO_LAZY_FETCH = "1", LC_ALL = "C" }

--- Run `git <arguments>`. `opts` holds cwd, stdin (a string), timeout in
--- milliseconds (10 seconds by default), env, and detach for a command that
--- must not reach the terminal. `plain` is for what the user asked git to do
--- and that runs hooks (a commit, a pull, a push): git as in a terminal, because
--- a hook inherits every option. done() gets { ok, code, out, err }; `err` is
--- one readable text.
---@param arguments string[]
---@param opts { cwd: string, stdin?: string, timeout?: integer, env?: table, detach?: boolean, plain?: boolean }
---@param done fun(result: { ok: boolean, code: integer, out: string, err: string })
function runner.run(arguments, opts, done)
	local timeout = opts.timeout or 10000
	local finish = vim.schedule_wrap(function(result)
		local err = vim.trim(result.stderr or "")
		if result.code == 124 and err == "" then
			err = ("git %s took longer than %d seconds"):format(arguments[1], math.floor(timeout / 1000))
		elseif result.code ~= 0 and err == "" then
			err = ("git %s failed with exit code %d"):format(arguments[1], result.code)
		elseif err:find("promisor remote", 1, true) then
			err = "Part of this is not in the clone yet (a partial clone): fetch it with git in a terminal\n" .. err
		end
		done({ ok = result.code == 0, code = result.code, out = result.stdout or "", err = err })
	end)
	local start = opts.plain and { "git" } or vim.deepcopy(runner.FIXED)
	local base = opts.plain and { GIT_TERMINAL_PROMPT = "0" } or ENV
	local started, why = pcall(vim.system, vim.list_extend(start, arguments), {
		cwd = opts.cwd,
		stdin = opts.stdin,
		env = vim.tbl_extend("force", base, opts.env or {}),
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
