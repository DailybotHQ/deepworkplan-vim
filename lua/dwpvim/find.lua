-- What can be found, as sources over the picker: the files of the project,
-- its text, the recent files, the open buffers and the help tags.
--
-- The files come from one tool per working directory: rg, else fd, else a
-- walk of our own. rg also searches the text; without it the files are read
-- here, in the background, for the literal text. Nothing blocks the editor.

local layout = require("dwpvim.layout")
local picker = require("dwpvim.picker")

local uv = vim.uv
local find = {}

-- The most lines a text search lists.
local MOST_LINES = 2000

-- 1. The files.

-- Run a command and give its lines to done(lines, error). A code above
-- `accept` is an error, unless there is output.
local function run(command, root, accept, done)
	local started, process = pcall(vim.system, command, { cwd = root, text = true, timeout = 20000 }, function(result)
		local lines = vim.split(result.stdout or "", "\n", { trimempty = true })
		if result.code > accept and #lines == 0 then
			return done(nil, vim.trim(result.stderr or ""))
		end
		done(lines)
	end)
	if not started then
		done(nil, tostring(process))
	end
end

-- The folders a walk does not enter: the junk list of the explorer.
local function walk(root, done)
	local junk = require("dwpvim.explorer.model").junk
	local out, pending = {}, 0
	local function visit(folder, prefix)
		pending = pending + 1
		uv.fs_scandir(folder, function(_, handle)
			while handle do
				local name, kind = uv.fs_scandir_next(handle)
				if not name then
					break
				end
				if kind == "directory" then
					if not junk[name] then
						visit(folder .. "/" .. name, prefix .. name .. "/")
					end
				elseif kind == "file" or kind == "link" then
					out[#out + 1] = prefix .. name
				end
			end
			pending = pending - 1
			if pending == 0 then
				table.sort(out)
				done(out)
			end
		end)
	end
	visit(root, "")
end

--- The file sources, in the order they are preferred: each is available()
--- and list(root, done), with done(paths, error) outside the main loop.
find.sources = {
	{
		name = "rg",
		available = function()
			return vim.fn.executable("rg") == 1
		end,
		list = function(root, done)
			run({ "rg", "--files", "--hidden", "--glob", "!.git", "--color", "never", "--sort", "path" }, root, 1, done)
		end,
	},
	{
		name = "fd",
		available = function()
			return vim.fn.executable("fd") == 1 or vim.fn.executable("fdfind") == 1
		end,
		list = function(root, done)
			-- Debian calls it fdfind.
			local command = vim.fn.exepath("fd") ~= "" and "fd" or "fdfind"
			run({ command, "--type", "f", "--hidden", "--exclude", ".git", "--color", "never", "--strip-cwd-prefix" }, root, 1, done)
		end,
	},
	{
		name = "walk",
		available = function()
			return true
		end,
		list = walk,
	},
}

local chosen = {} -- working directory -> its source
local known = {} -- working directory -> { files, at }, at being when, or 0 once stale

--- The source of a working directory, chosen once.
function find.source(root)
	if not chosen[root] then
		for _, source in ipairs(find.sources) do
			if source.available() then
				chosen[root] = source
				break
			end
		end
	end
	return chosen[root]
end

--- Forget the listings, and the choice of a tool when asked.
function find.invalidate(tools)
	for _, entry in pairs(known) do
		entry.at = 0
	end
	if tools then
		chosen = {}
	end
end

local watching = false
local function watch()
	if watching then
		return
	end
	watching = true
	vim.api.nvim_create_autocmd({ "DirChanged", "FocusGained", "BufWritePost" }, {
		group = vim.api.nvim_create_augroup("dwpvim_find", { clear = true }),
		desc = "List the files again at the next search",
		callback = function()
			find.invalidate(false)
		end,
	})
end

--- The files of a folder, relative to it: done(files) in the main loop. A
--- listing that is known arrives at once, and once more when a fresh one
--- differs from it.
function find.list(root, done)
	watch()
	local entry = known[root]
	if entry then
		done(entry.files)
		if uv.now() - entry.at < 2000 then
			return
		end
	end
	find.source(root).list(root, vim.schedule_wrap(function(files, problem)
		if not files then
			vim.notify(("Could not list the files: %s"):format(problem), vim.log.levels.ERROR)
			files = {}
		end
		local same = entry and vim.deep_equal(entry.files, files)
		known[root] = { files = files, at = uv.now() }
		if not same then
			done(files)
		end
	end))
end

-- Show the head of a file in a preview buffer, colored by its parser or by
-- its syntax file, without starting what a filetype starts.
local function preview_file(path, buf, line)
	uv.fs_open(path, "r", 0, function(_, fd)
		if not fd then
			return
		end
		uv.fs_read(fd, line and 1048576 or 65536, 0, function(_, data)
			uv.fs_close(fd)
			vim.schedule(function()
				if not data or not vim.api.nvim_buf_is_valid(buf) then
					return
				end
				if data:find("\0", 1, true) then
					vim.api.nvim_buf_set_lines(buf, 0, 1, false, { "A binary file" })
					return
				end
				local lines = vim.split((data:gsub("\r\n", "\n"):gsub("\n$", "")), "\n", { plain = true })
				vim.api.nvim_buf_set_lines(buf, 0, 1, false, lines)
				local filetype = vim.filetype.match({ filename = path, buf = buf })
				if filetype and #data < 262144 then
					local language = vim.treesitter.language.get_lang(filetype)
					if not (language and pcall(vim.treesitter.start, buf, language)) then
						vim.bo[buf].syntax = filetype
					end
				end
				local win = vim.fn.bufwinid(buf)
				if line and win ~= -1 and line <= #lines then
					vim.api.nvim_win_set_cursor(win, { line, 0 })
					vim.api.nvim_set_option_value("cursorline", true, { win = win, scope = "local" })
					vim.api.nvim_win_call(win, function()
						vim.cmd("normal! zz")
					end)
				end
			end)
		end)
	end)
end

--- Find a file by name.
function find.files()
	local root = vim.fn.getcwd()
	local open
	open = picker.pick({
		prompt = "Files",
		preview = function(item, buf)
			preview_file(root .. "/" .. item, buf)
		end,
		quickfix = function(item)
			return { filename = root .. "/" .. item, lnum = 1, text = "" }
		end,
		on_choice = function(item, how)
			layout.open_file(root .. "/" .. item, how)
		end,
	})
	find.list(root, function(files)
		open:set_items(files)
	end)
end

--- Open a recent file.
function find.recent()
	local current = vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(layout.edit_window()))
	local items = vim.tbl_filter(function(path)
		return path ~= current and uv.fs_stat(path) ~= nil
	end, require("dwpvim.recent").list())
	picker.pick({
		items = items,
		prompt = "Recent",
		format = function(path)
			return vim.fn.fnamemodify(path, ":~:.")
		end,
		preview = preview_file,
		quickfix = function(path)
			return { filename = path, lnum = 1, text = "" }
		end,
		on_choice = layout.open_file,
	})
end

-- 2. The text.

-- A match as rg prints it with --null: path, NUL, line:column:text.
local function parse(output)
	local path, line, column, text = output:match("^(.-)%z(%d+):(%d+):(.*)$")
	if path then
		return { path = path:gsub("^%./", ""), line = tonumber(line), column = tonumber(column), text = text }
	end
end

-- Search with rg. A query that is not a valid expression is searched as it
-- is written, so a parenthesis on its own still finds itself.
local function search_rg(root, query, done, literal)
	local command = {
		"rg", "--null", "--line-number", "--column", "--no-heading", "--with-filename", "--color", "never", "--smart-case",
		"--hidden", "--glob", "!.git", "--sort", "path", "--max-columns", "400", "--max-columns-preview",
	}
	if literal then
		command[#command + 1] = "--fixed-strings"
	end
	vim.list_extend(command, { "-e", query, "." })
	local matches, rest, stopped, again = {}, "", false, nil
	local process
	local function take(chunk)
		local lines = vim.split(rest .. chunk, "\n", { plain = true })
		rest = table.remove(lines)
		for _, output in ipairs(lines) do
			local match = parse(output)
			if match and #matches < MOST_LINES then
				matches[#matches + 1] = match
			end
		end
		if #matches >= MOST_LINES and process then
			process:kill("sigterm")
		end
	end
	process = vim.system(command, {
		cwd = root, timeout = 20000,
		stdout = function(_, chunk)
			if chunk then
				take(chunk)
			end
		end,
	}, vim.schedule_wrap(function(result)
		if stopped then
			return
		end
		if result.code == 2 and #matches == 0 and not literal then
			again = search_rg(root, query, done, true)
		else
			done(matches)
		end
	end))
	return function()
		stopped = true
		process:kill("sigterm")
		if again then
			again()
		end
	end
end

-- Search without rg: read the files one after the other for the literal
-- text, with the case rule of rg --smart-case.
local function search_files(root, query, done)
	local stopped = false
	local exact = query:find("%u") ~= nil
	local matches = {}
	local function scan(path, data)
		if data:find("\0", 1, true) then
			return
		end
		local number = 0
		for text in vim.gsplit(data, "\n", { plain = true }) do
			number = number + 1
			local column = (exact and text or text:lower()):find(query, 1, true)
			if column and #matches < MOST_LINES then
				matches[#matches + 1] = { path = path, line = number, column = column, text = text:sub(1, 400) }
			end
		end
	end
	local finish = vim.schedule_wrap(function()
		if not stopped then
			done(matches)
		end
	end)
	local answered = false
	find.list(root, function(files)
		if answered then
			return
		end
		answered = true
		local i = 0
		local function step()
			i = i + 1
			local path = files[i]
			if stopped or not path or #matches >= MOST_LINES then
				return finish()
			end
			uv.fs_open(root .. "/" .. path, "r", 0, function(_, fd)
				if not fd then
					return step()
				end
				uv.fs_fstat(fd, function(_, stat)
					local size = stat and stat.type == "file" and stat.size or 0
					if size == 0 or size > 1048576 then
						return uv.fs_close(fd, step)
					end
					uv.fs_read(fd, size, 0, function(_, data)
						scan(path, data or "")
						uv.fs_close(fd, step)
					end)
				end)
			end)
		end
		step()
	end)
	return function()
		stopped = true
	end
end

--- Search a folder for a text: done(matches), each with path, line, column
--- and text. Returns a function that stops the search.
function find.search(root, query, done)
	if vim.fn.executable("rg") == 1 then
		return search_rg(root, query, done)
	end
	return search_files(root, query, done)
end

local function quickfix_entry(root)
	return function(match)
		return { filename = root .. "/" .. match.path, lnum = match.line, col = match.column, text = match.text }
	end
end

--- Search the project text while typing. Choosing a match jumps to it and
--- leaves all of them in the quickfix list.
function find.grep()
	local root = vim.fn.getcwd()
	local entry, found, words = quickfix_entry(root), {}, ""
	if vim.fn.executable("rg") ~= 1 then
		vim.notify("rg not found: searching the files with the built-in reader", vim.log.levels.WARN)
	end
	picker.pick({
		prompt = "Text",
		live = function(query, deliver)
			return find.search(root, query, function(matches)
				found, words = matches, query
				deliver(matches)
			end)
		end,
		format = function(match)
			return ("%s:%d:%d: %s"):format(match.path, match.line, match.column, vim.trim(match.text))
		end,
		preview = function(match, buf)
			preview_file(root .. "/" .. match.path, buf, match.line)
		end,
		quickfix = entry,
		on_choice = function(match, how)
			vim.fn.setqflist({}, " ", { title = "Text: " .. words, items = vim.tbl_map(entry, found) })
			layout.open_file(root .. "/" .. match.path, how, { match.line, match.column })
		end,
	})
end

-- 3. What the editor holds.

--- Choose an open buffer, the one used last first.
function find.buffers()
	local current = vim.api.nvim_get_current_buf()
	local buffers = vim.fn.getbufinfo({ buflisted = 1 })
	table.sort(buffers, function(a, b)
		if (a.bufnr == current) ~= (b.bufnr == current) then
			return b.bufnr == current
		end
		if a.lastused ~= b.lastused then
			return a.lastused > b.lastused
		end
		return a.bufnr < b.bufnr
	end)
	picker.pick({
		items = buffers,
		prompt = "Buffers",
		format = function(info)
			local name = info.name == "" and "[No Name]" or vim.fn.fnamemodify(info.name, ":~:.")
			return name .. (vim.bo[info.bufnr].modified and " +" or "")
		end,
		preview = function(info, buf)
			vim.api.nvim_buf_set_lines(buf, 0, 1, false, vim.api.nvim_buf_get_lines(info.bufnr, 0, 400, false))
			vim.bo[buf].syntax = vim.bo[info.bufnr].filetype
		end,
		quickfix = function(info)
			return { bufnr = info.bufnr, lnum = math.max(1, info.lnum), text = "" }
		end,
		on_choice = function(info, how)
			layout.show_buffer(info.bufnr, how)
		end,
	})
end

local tags = nil

-- Every help tag, from the tag files of the runtime path; read once.
local function help_tags()
	if not tags then
		tags = {}
		local met = {}
		for _, file in ipairs(vim.api.nvim_get_runtime_file("doc/tags", true)) do
			for line in io.lines(file) do
				local tag = line:match("^([^!\t][^\t]*)\t")
				if tag and not met[tag] then
					met[tag] = true
					tags[#tags + 1] = tag
				end
			end
		end
		table.sort(tags)
	end
	return tags
end

--- Choose a help tag and open its page.
function find.help()
	picker.pick({
		items = help_tags(),
		prompt = "Help",
		on_choice = function(tag, how)
			vim.api.nvim_set_current_win(layout.edit_window())
			local mods = { vertical = how == "vsplit", tab = how == "tab" and vim.fn.tabpagenr() or nil }
			local ok, err = pcall(vim.cmd.help, { args = { tag }, mods = mods, magic = { bar = false } })
			if ok == false then
				vim.notify(tostring(err), vim.log.levels.ERROR)
			end
		end,
	})
end

return find
