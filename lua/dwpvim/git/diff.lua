-- The diff of one changed file: two windows side by side in the edit area,
-- what was on the left and what is on the right. Both are scratch buffers
-- that hold the whole text, so a line number is the one of the file. The
-- lines are compared in memory; filler rows keep the two sides level.
--
-- The right window is a window of the user, borrowed: closing the diff gives
-- its buffer, its place in it and its options back.

local layout = require("dwpvim.layout")
local runner = require("dwpvim.git.runner")
local scratch = require("dwpvim.scratch")
local signs = require("dwpvim.git.signs")

local diff = {}

local namespace = vim.api.nvim_create_namespace("dwpvim_diff")
local LARGEST = 5 * 1024 * 1024

-- What is open: { root, entry, staged, left, right (windows), buffers = {
-- left, right }, lent = { buffer, view, options }, on_close }.
local shown = nil
-- What is being read and not drawn yet: { root, entry, staged, focus, on_close }.
local asked_for = nil
local request = 0

-- 1. The two texts.

-- A file of the working tree; a link is the path it points to, as in git.
local function read_file(path, done)
	local answer = vim.schedule_wrap(done)
	vim.uv.fs_lstat(path, function(_, stat)
		if not stat or stat.size > LARGEST then
			return answer(stat and nil or "", stat and "The file is too large to compare" or nil)
		end
		if stat.type == "link" then
			return vim.uv.fs_readlink(path, function(_, target)
				answer(target or "")
			end)
		end
		vim.uv.fs_open(path, "r", 292, function(err, fd)
			if not fd then
				return answer(nil, err)
			end
			vim.uv.fs_read(fd, stat.size, 0, function(failure, data)
				vim.uv.fs_close(fd)
				answer(data, failure)
			end)
		end)
	end)
end

-- A version git keeps: ":0" the index, ":2" our side of a conflict, "HEAD".
-- One that does not exist is an empty text: the file is new, or gone.
local function read_object(root, version, path, done)
	runner.run({ "cat-file", "blob", version .. ":" .. path }, { cwd = root }, function(result)
		done(result.ok and result.out or "")
	end)
end

-- Both texts of an entry: done(old, new, failure).
local function read_both(root, entry, staged, done)
	local old, new, failure
	local pending = 2
	local function settle()
		pending = pending - 1
		if pending == 0 then
			done(old, new, failure)
		end
	end
	local function take_old(text)
		old = text
		settle()
	end
	if entry.untracked then
		take_old("")
	elseif staged then
		read_object(root, "HEAD", entry.from or entry.path, take_old)
	else
		read_object(root, entry.conflict and ":2" or ":0", entry.path, take_old)
	end
	if staged then
		read_object(root, ":0", entry.path, function(text)
			new = text
			settle()
		end)
	else
		read_file(root .. "/" .. entry.path, function(text, err)
			new, failure = text, err
			settle()
		end)
	end
end

-- 2. The drawing.

local function lines_of(text)
	local lines = vim.split(text, "\n", { plain = true })
	if lines[#lines] == "" then
		lines[#lines] = nil
	end
	return lines
end

-- The part of two lines that differs, as bytes from 0: what is left without
-- their common start and their common end, cut at whole characters.
local function changed_part(a, b)
	local first = 0
	while first < math.min(#a, #b) and a:byte(first + 1) == b:byte(first + 1) do
		first = first + 1
	end
	local last = 0
	while last < math.min(#a, #b) - first and a:byte(#a - last) == b:byte(#b - last) do
		last = last + 1
	end
	local function cut(text)
		local from, to = first, #text - last
		while from > 0 and from < #text and text:byte(from + 1) >= 128 and text:byte(from + 1) < 192 do
			from = from - 1
		end
		while to < #text and text:byte(to + 1) >= 128 and text:byte(to + 1) < 192 do
			to = to + 1
		end
		return from, to
	end
	return { cut(a) }, { cut(b) }
end

local function paint_line(buf, line, group, sign, sign_group)
	vim.api.nvim_buf_set_extmark(buf, namespace, line - 1, 0, {
		line_hl_group = group, sign_text = sign, sign_hl_group = sign_group, priority = 10,
	})
end

-- Filler rows below a line; line 0 is above the first one.
local function fill(buf, line, count)
	local rows = {}
	for i = 1, count do
		rows[i] = { { ("-"):rep(300), "ReviewDim" } }
	end
	vim.api.nvim_buf_set_extmark(buf, namespace, math.max(line, 1) - 1, 0, {
		virt_lines = rows, virt_lines_above = line == 0, virt_lines_overflow = "trunc",
	})
end

local function paint_hunk(hunk, left, right, old, new)
	local old_at, old_count, new_at, new_count = unpack(hunk)
	local both = math.min(old_count, new_count)
	for i = 0, old_count - 1 do
		local changed = i < both
		paint_line(left, old_at + i, changed and "ReviewChanged" or "ReviewRemoved", changed and "~" or "-",
			changed and "GitSignChange" or "GitSignDelete")
	end
	for i = 0, new_count - 1 do
		local changed = i < both
		paint_line(right, new_at + i, changed and "ReviewChanged" or "ReviewAdded", changed and "~" or "+",
			changed and "GitSignChange" or "GitSignAdd")
	end
	-- The words that changed, where the lines pair up one to one.
	if old_count == new_count then
		for i = 0, both - 1 do
			local parts = { changed_part(old[old_at + i], new[new_at + i]) }
			for side, buf in ipairs({ left, right }) do
				local from, to = unpack(parts[side])
				if to > from then
					vim.api.nvim_buf_set_extmark(buf, namespace, (side == 1 and old_at or new_at) + i - 1, from, {
						end_col = to, hl_group = "DiffText", priority = 120,
					})
				end
			end
		end
	end
	if old_count < new_count then
		fill(left, old_count == 0 and old_at or old_at + old_count - 1, new_count - old_count)
	elseif new_count < old_count then
		fill(right, new_count == 0 and new_at or new_at + new_count - 1, old_count - new_count)
	end
end

local function draw(old, new, failure)
	local left, right = shown.buffers[1], shown.buffers[2]
	local note = failure
	if not note and (old:find("\0", 1, true) or new:find("\0", 1, true)) then
		note = "A binary file: there are no lines to compare"
	end
	if note then
		scratch.write(left, { note })
		scratch.write(right, { note })
		shown.hunks = {}
	else
		-- Git may store LF and check out CRLF; that is no change of a line.
		if new:find("\r\n", 1, true) and not old:find("\r", 1, true) then
			new = new:gsub("\r\n", "\n")
		end
		shown.hunks = signs.compare(old, new)
		local old_lines, new_lines = lines_of(old), lines_of(new)
		scratch.write(left, old_lines)
		scratch.write(right, new_lines)
		for _, buf in ipairs({ left, right }) do
			vim.api.nvim_buf_clear_namespace(buf, namespace, 0, -1)
		end
		for _, hunk in ipairs(shown.hunks) do
			paint_hunk(hunk, left, right, old_lines, new_lines)
		end
	end
	for side, buf in ipairs({ left, right }) do
		vim.b[buf].dwpvim_hunks = vim.tbl_map(function(hunk)
			return math.max(1, hunk[side == 1 and 1 or 3])
		end, shown.hunks)
	end
end

-- The colors of the language, without its filetype: no plugin of a filetype
-- and no language server has anything to do here.
local function color(buf, path)
	local filetype = vim.filetype.match({ filename = path, buf = buf })
	if filetype then
		local language = vim.treesitter.language.get_lang(filetype) or filetype
		if not pcall(vim.treesitter.start, buf, language) then
			vim.bo[buf].syntax = filetype
		end
	end
end

-- 3. The windows.

local OPTIONS = {
	scrollbind = true, wrap = false, foldenable = false, number = true, relativenumber = false, signcolumn = "yes",
	cursorline = true, list = false, spell = false, colorcolumn = "",
}

local function set_options(win, values)
	for name, value in pairs(values) do
		vim.api.nvim_set_option_value(name, value, { win = win, scope = "local" })
	end
end

local function new_buffer(side)
	local buf = scratch.new({})
	local function leave()
		diff.close(true)
	end
	vim.keymap.set("n", "q", leave, { buffer = buf, nowait = true, desc = "Close the diff" })
	local function other_side()
		if shown and shown.buffers[side] == buf then
			diff.close()
		end
	end
	local gone = { buffer = buf, desc = "Close the other side of the diff", callback = vim.schedule_wrap(other_side) }
	vim.api.nvim_create_autocmd("BufWipeout", gone)
	return buf
end

local function open_windows()
	local right = layout.edit_window()
	local lent = { buffer = vim.api.nvim_win_get_buf(right), options = {} }
	lent.view = vim.api.nvim_win_call(right, vim.fn.winsaveview)
	for name in pairs(OPTIONS) do
		lent.options[name] = vim.wo[right][name]
	end
	local left = vim.api.nvim_open_win(lent.buffer, false, { split = "left", win = right })
	return left, right, lent
end

--- Is a diff open, and of what? Returns { root, entry, staged, hunks } or nil.
function diff.current()
	return shown
end

--- The diff that was asked for last: the one being read, or else the one that
--- is open. Returns { root, entry, staged, focus, on_close } or nil.
function diff.latest()
	return asked_for or shown
end

--- Show the diff of an entry of git.status and focus its right side at the
--- first hunk. `staged` compares HEAD with the index, else the index is
--- compared with the working file. `opts` holds root, focus (true by default)
--- and on_close(asked), called after the windows are gone.
---@param entry table
---@param staged boolean
---@param opts { root: string, focus?: boolean, on_close?: fun(asked: boolean) }
---@param done? fun()
function diff.show(entry, staged, opts, done)
	request = request + 1
	local mine = request
	asked_for = {
		root = opts.root, entry = entry, staged = staged, focus = opts.focus ~= false, on_close = opts.on_close,
	}
	read_both(opts.root, entry, staged, function(old, new, failure)
		if mine ~= request then
			return -- another file was asked for meanwhile
		end
		asked_for = nil
		local same = shown and shown.entry.path == entry.path and shown.staged == staged
		if not shown then
			local left, right, lent = open_windows()
			shown = { left = left, right = right, lent = lent, buffers = {} }
		end
		shown.root, shown.entry, shown.staged, shown.on_close = opts.root, entry, staged, opts.on_close
		if not same then
			shown.buffers = { new_buffer(1), new_buffer(2) }
			for side, win in ipairs({ shown.left, shown.right }) do
				vim.api.nvim_win_set_buf(win, shown.buffers[side])
				set_options(win, OPTIONS)
			end
			pcall(vim.api.nvim_buf_set_name, shown.buffers[1], "dwpvim://a/" .. (entry.from or entry.path))
			pcall(vim.api.nvim_buf_set_name, shown.buffers[2], "dwpvim://b/" .. entry.path)
		end
		layout.give_back = diff.close
		draw(old or "", new or "", failure)
		if not same then
			color(shown.buffers[1], entry.from or entry.path)
			color(shown.buffers[2], entry.path)
			local first = vim.b[shown.buffers[2]].dwpvim_hunks[1] or 1
			for side, win in ipairs({ shown.left, shown.right }) do
				local line = side == 2 and first or vim.b[shown.buffers[1]].dwpvim_hunks[1] or 1
				local last = vim.api.nvim_buf_line_count(shown.buffers[side])
				vim.api.nvim_win_set_cursor(win, { math.min(line, last), 0 })
			end
			vim.api.nvim_win_call(shown.right, function()
				vim.cmd("normal! zz")
				vim.cmd("syncbind")
			end)
			if opts.focus ~= false then
				vim.api.nvim_set_current_win(shown.right)
			end
		end
		if done then
			done()
		end
	end)
end

--- Close the diff and give the borrowed window back. `asked` says that the
--- user closed it, for on_close().
---@param asked? boolean
function diff.close(asked)
	request = request + 1
	asked_for = nil
	local was = shown
	if not was then
		return
	end
	shown, layout.give_back = nil, nil
	local keep = vim.api.nvim_win_is_valid(was.right) and was.right or was.left
	if vim.api.nvim_win_is_valid(keep) then
		local lent = was.lent
		local kept = vim.api.nvim_buf_is_valid(lent.buffer)
		local buffers = require("dwpvim.buffers")
		local buf = kept and lent.buffer or buffers.recent() or buffers.empty()
		vim.api.nvim_win_set_buf(keep, buf)
		set_options(keep, lent.options)
		if kept then
			vim.api.nvim_win_call(keep, function()
				vim.fn.winrestview(lent.view)
			end)
		end
		if keep == was.right and vim.api.nvim_win_is_valid(was.left) then
			local focused = vim.api.nvim_get_current_win() == was.left
			vim.api.nvim_win_close(was.left, true)
			if focused then
				vim.api.nvim_set_current_win(keep)
			end
		end
	end
	if was.on_close then
		was.on_close(asked == true)
	end
end

vim.api.nvim_create_autocmd("WinClosed", {
	group = vim.api.nvim_create_augroup("dwpvim_diff", { clear = true }),
	desc = "Close the other side of the diff",
	callback = function(event)
		local win = tonumber(event.match)
		if shown and (win == shown.left or win == shown.right) then
			vim.schedule(function()
				if shown and (win == shown.left or win == shown.right) then
					diff.close()
				end
			end)
		end
	end,
})

return diff
