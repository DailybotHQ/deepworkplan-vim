-- What git says about a working tree: which repository holds a folder, and
-- the changed files of it. An entry is
--
--   { path, from, index, worktree, staged, unstaged, untracked, conflict }
--
-- `path` is relative to the root of the repository, `from` is the old name of
-- a rename, `index` and `worktree` are the two letters of git.

local runner = require("dwpvim.git.runner")

local states = {}

local CONFLICTS = { DD = true, AU = true, UD = true, UA = true, DU = true, AA = true, UU = true }

-- The branch from the header of git: "main...origin/main [ahead 1]",
-- "No commits yet on main", or "HEAD (no branch)", which is nil here.
local function branch_of(header)
	local name = header:match("^No commits yet on (.+)$") or header:match("^(.-)%.%.%.") or header
	if name:find("^HEAD %(no branch%)") then
		return nil
	end
	return name
end

--- Parse `git status --porcelain=v1 -z`, with or without `--branch`.
---@param text string
---@return table<string, table> files by path
---@return string? branch
function states.parse(text)
	local files, branch = {}, nil
	local fields = vim.split(text, "\0", { plain = true, trimempty = true })
	local i = 1
	while i <= #fields do
		local field = fields[i]
		local code, path = field:sub(1, 2), field:sub(4)
		if code == "##" then
			branch = branch_of(path)
		elseif code ~= "!!" and path ~= "" then
			local entry = { path = path, index = code:sub(1, 1), worktree = code:sub(2, 2) }
			entry.untracked = code == "??"
			entry.conflict = CONFLICTS[code] or false
			local settled = not entry.untracked and not entry.conflict
			entry.staged = settled and entry.index ~= " "
			entry.unstaged = entry.conflict or (settled and entry.worktree ~= " ")
			-- The old name of a rename or a copy is the field after it.
			if code:find("[RC]") then
				i = i + 1
				entry.from = fields[i]
			end
			files[path] = entry
		end
		i = i + 1
	end
	return files, branch
end

--- The repository that holds a folder: done({ root, prefix, gitdir }), where
--- prefix is the folder relative to the root ("" or "src/"), or done(nil,
--- reason) outside a repository. `reason` is set when git refused for another
--- cause than "no repository here".
---@param folder string
---@param done fun(repository?: table, reason?: string)
function states.locate(folder, done)
	if vim.fn.isdirectory(folder) == 0 then
		return done(nil)
	end
	local ask = { "rev-parse", "--show-toplevel", "--absolute-git-dir", "--show-prefix" }
	runner.run(ask, { cwd = folder }, function(result)
		if result.ok then
			local lines = vim.split(result.out, "\n", { plain = true })
			return done({ root = lines[1], gitdir = lines[2], prefix = lines[3] or "" })
		end
		local quiet = result.err:find("not a git repository", 1, true)
			or result.err:find("must be run in a work tree", 1, true)
			or result.err:find("safe.bareRepository", 1, true)
			or result.err == "git not found"
		done(nil, not quiet and result.err or nil)
	end)
end

--- Read the changed files and the branch of a repository: done(files, branch)
--- or done(nil, nil, result) when git failed. Without a branch the short id of
--- the commit stands for it.
---@param root string
---@param done fun(files?: table, branch?: string, failure?: table)
function states.read(root, done)
	local ask = { "status", "--porcelain=v1", "-z", "--untracked-files=all", "--branch" }
	runner.run(ask, { cwd = root, timeout = 30000 }, function(result)
		if not result.ok then
			return done(nil, nil, result)
		end
		local files, branch = states.parse(result.out)
		if branch then
			return done(files, branch)
		end
		runner.run({ "rev-parse", "--short", "HEAD" }, { cwd = root }, function(commit)
			done(files, commit.ok and vim.trim(commit.out) or nil)
		end)
	end)
end

return states
