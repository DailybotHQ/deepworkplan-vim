-- The two commands that reach the network, each only when its chord is
-- pressed: pull, fast-forward only, and push of the current branch to the
-- branch of the same name. Nothing here forces, and nothing here merges.

local git = require("dwpvim.git")
local runner = require("dwpvim.git.runner")

local remote = {
	--- What runs git. A smoke records the calls through it.
	run = runner.run,
}

local PATIENCE = 5 * 60 * 1000
local busy = nil -- the name of the command that runs

-- Run a command about a branch: one at a time, apart from the terminal, so
-- that a question of git or ssh fails instead of drawing over the editor.
local function go(name, arguments, root, done)
	busy = name
	remote.run(arguments, {
		cwd = root, timeout = PATIENCE, detach = true, plain = true,
		env = name == "pull" and { LC_ALL = "C" } or nil, -- its answer is read below
	}, function(result)
		busy = nil
		done(result)
	end)
end

local function ready(run)
	if busy then
		return vim.notify(("git %s is still running"):format(busy), vim.log.levels.WARN)
	end
	git.with(function(repository)
		runner.run({ "symbolic-ref", "--quiet", "--short", "HEAD" }, { cwd = repository.root }, function(result)
			if not result.ok then
				return vim.notify("No branch is checked out", vim.log.levels.WARN)
			end
			run(repository.root, vim.trim(result.out))
		end)
	end)
end

--- Bring the current branch forward to its upstream, or change nothing.
function remote.pull()
	ready(function(root, branch)
		vim.notify(("Pulling %s"):format(branch), vim.log.levels.INFO)
		go("pull", { "pull", "--ff-only", "--no-rebase" }, root, function(result)
			if not result.ok then
				runner.report(("Could not pull %s"):format(branch), result)
			elseif result.out:find("Already up to date", 1, true) then
				vim.notify(("%s is up to date"):format(branch), vim.log.levels.INFO)
			else
				vim.notify(("Pulled %s"):format(branch), vim.log.levels.INFO)
			end
			vim.cmd.checktime() -- read what git wrote
			git.refresh()
		end)
	end)
end

--- Push the current branch. Without an upstream the branch of the same name
--- is created on the remote and followed from then on.
function remote.push()
	ready(function(root, branch)
		local ask = { "for-each-ref", "--format=%(push:remotename)%09%(upstream:remotename)", "refs/heads/" .. branch }
		runner.run(ask, { cwd = root }, function(answer)
			runner.run({ "remote" }, { cwd = root }, function(listing)
				local to, upstream = (vim.split(answer.out, "\n")[1] or ""):match("^(.-)\t(.*)$")
				-- "." is this repository: a branch that follows another local one.
				to, upstream = to ~= "." and to or "", upstream ~= "." and upstream or nil
				local remotes = vim.split(listing.out, "\n", { trimempty = true })
				local target = to ~= "" and to or upstream and upstream ~= "" and upstream or nil
				target = target or (vim.tbl_contains(remotes, "origin") and "origin") or (#remotes == 1 and remotes[1]) or nil
				if not target then
					return vim.notify("There is no remote to push to", vim.log.levels.WARN)
				end
				local ref = "refs/heads/" .. branch
				local command = { "push", target, ref .. ":" .. ref }
				if upstream == "" then
					table.insert(command, 2, "--set-upstream")
				end
				vim.notify(("Pushing %s to %s"):format(branch, target), vim.log.levels.INFO)
				go("push", command, root, function(result)
					if result.ok then
						vim.notify(("Pushed %s to %s"):format(branch, target), vim.log.levels.INFO)
					else
						runner.report(("Could not push %s"):format(branch), result)
					end
					git.refresh()
				end)
			end)
		end)
	end)
end

return remote
