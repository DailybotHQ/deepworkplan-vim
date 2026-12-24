-- The picker: a prompt, the ranked candidates and an optional preview. Every
-- find or choose surface of the editor is a list of items over it.
--
--   pick({
--     items      a list, or nil when they arrive later through set_items()
--     prompt     the name in front of the prompt, such as "Files"
--     format     item -> the text shown and matched (the item itself by default)
--     on_choice  function(item, how); how is "edit", "vsplit", "split" or "tab"
--     preview    function(item, buf) that fills the preview buffer, or nil
--     live       function(query, deliver) when a tool answers the query and the
--                list shows its items as they come: deliver(items) once per
--                query, and it returns a function that stops the work
--     quickfix   item -> an entry of the quickfix list ({ text } by default)
--   })
-- returns a handle with set_items(items), which ends the waiting state, and
-- close(). rank(query, texts, limit) is the pure part.

local config = require("dwpvim.config")
local scratch = require("dwpvim.scratch")

local picker = {}

--- The picker on screen, or nil.
picker.current = nil

-- 1. The score. A term matches when its characters appear in order. What
-- makes one match better than another, per matched character:
local POINT = 4 -- the character itself
local RUN = 15 -- it follows the matched character before it
local WORD = 10 -- it starts a word: after a separator, or a capital after a small letter
local NAME = 14 -- it is the first character of the file name
local IN_NAME = 3 -- it is in the file name
local GAP = 1 -- lost per skipped character between two matches, 8 at most

local byte = string.byte

local function is_lower(c)
	return c >= 97 and c <= 122
end
local function is_upper(c)
	return c >= 65 and c <= 90
end
local function is_alphanumeric(c)
	return is_lower(c) or is_upper(c) or (c >= 48 and c <= 57) or c >= 128
end

local function starts_word(text, i)
	if i == 1 then
		return true
	end
	local before, here = byte(text, i - 1), byte(text, i)
	if not is_alphanumeric(before) then
		return is_alphanumeric(here)
	end
	return is_upper(here) and is_lower(before)
end

-- The value of the matched characters at `at`.
local function value(text, at, name_start)
	local total, last = 0, nil
	for _, i in ipairs(at) do
		total = total + POINT
		if i >= name_start then
			total = total + IN_NAME
		end
		if i == name_start then
			total = total + NAME
		elseif starts_word(text, i) then
			total = total + WORD
		end
		if last then
			local gap = i - last - 1
			total = total + (gap == 0 and RUN or -math.min(gap, 8) * GAP)
		end
		last = i
	end
	return total
end

-- The characters of a term in the text from `from` on: as one piece when
-- there is one, at the start of a word when there is a choice; else forward
-- to the first place where the term ends, then back to pull it together.
local function locate(term, folded, text, from)
	local first, fallback = folded:find(term, from, true), nil
	while first do
		fallback = fallback or first
		if starts_word(text, first) then
			break
		end
		first = folded:find(term, first + 1, true)
	end
	first = first or fallback
	local at = {}
	if first then
		for k = 0, #term - 1 do
			at[k + 1] = first + k
		end
		return at
	end
	local i = from - 1
	for k = 1, #term do
		i = folded:find(term:sub(k, k), i + 1, true)
		if not i then
			return nil
		end
	end
	for k = #term, 1, -1 do
		local c = byte(term, k)
		while byte(folded, i) ~= c do
			i = i - 1
		end
		at[k] = i
		i = i - 1
	end
	return at
end

-- One text with what the score needs of it.
local function prepare(text)
	local folded = text:lower()
	if text:find("[\128-\255]") then
		local wide = vim.fn.tolower(text)
		folded = #wide == #text and wide or folded
	end
	local slash = text:find("/[^/]*$")
	return { text = text, folded = folded, name_start = (slash or 0) + 1 }
end

-- The terms of a query. A capital letter makes its term respect the case.
local function terms_of(query)
	local terms = {}
	for word in query:gmatch("%S+") do
		local exact = word:find("%u") ~= nil
		terms[#terms + 1] = { text = exact and word or prepare(word).folded, exact = exact }
	end
	return terms
end

-- The score of one candidate and, when asked, the matched bytes; nil when a
-- term is missing.
local function score(terms, candidate, positions)
	local total = 0
	for _, term in ipairs(terms) do
		local folded = term.exact and candidate.text or candidate.folded
		local best, best_at = nil, nil
		for _, from in ipairs(candidate.name_start > 1 and { candidate.name_start, 1 } or { 1 }) do
			local at = locate(term.text, folded, candidate.text, from)
			if at then
				local points = value(candidate.text, at, candidate.name_start)
				if not best or points > best then
					best, best_at = points, at
				end
			end
		end
		if not best then
			return nil
		end
		total = total + best
		if positions then
			vim.list_extend(positions, best_at)
		end
	end
	return total
end

-- The best `limit` of the scored candidates. Scores are whole numbers, so
-- equal ones form a group, and only the groups that reach the screen are
-- sorted: the shorter text first, then by the text itself.
local function best_of(groups, highest, limit)
	local out = {}
	for points = highest, 0, -1 do
		local group = groups[points]
		if group then
			table.sort(group, function(a, b)
				if #a.text ~= #b.text then
					return #a.text < #b.text
				end
				if a.text ~= b.text then
					return a.text < b.text
				end
				return a.index < b.index
			end)
			for _, candidate in ipairs(group) do
				out[#out + 1] = candidate
				if #out == limit then
					return out
				end
			end
		end
	end
	return out
end

-- Score every candidate, a slice of time at a time: pause() is called
-- between slices and says whether to go on. Returns the best ones and the
-- number of matches, or nil when it was told to stop.
local function search(query, candidates, limit, pause)
	local terms = terms_of(query)
	if #terms == 0 then
		return vim.list_slice(candidates, 1, limit), #candidates
	end
	local groups, highest, count = {}, 0, 0
	local started = vim.uv.hrtime()
	for i, candidate in ipairs(candidates) do
		local points = score(terms, candidate)
		if points then
			points = math.max(points, 0)
			local group = groups[points]
			if group then
				group[#group + 1] = candidate
			else
				groups[points] = { candidate }
			end
			highest = math.max(highest, points)
			count = count + 1
		end
		if pause and i % 256 == 0 and vim.uv.hrtime() - started > 12e6 then
			if not pause() then
				return nil
			end
			started = vim.uv.hrtime()
		end
	end
	return best_of(groups, highest, limit), count
end

local function candidates_of(texts)
	local out = {}
	for i, text in ipairs(texts) do
		local candidate = prepare(text)
		candidate.index = i
		out[i] = candidate
	end
	return out
end

--- Rank texts for a query: the indexes of the best `limit`, best first, and
--- how many match.
---@param query string
---@param texts string[]
---@param limit? integer
---@return integer[], integer
function picker.rank(query, texts, limit)
	local best, count = search(query, candidates_of(texts), limit or #texts)
	return vim.tbl_map(function(candidate)
		return candidate.index
	end, best), count
end

-- 2. The windows: a framed list whose first row is left free, the prompt
-- over that row, and the preview beside the frame.
local namespace = vim.api.nvim_create_namespace("dwpvim_picker")

local function geometry(with_preview)
	local columns, lines = vim.o.columns, vim.o.lines
	local height = math.max(4, math.min(30, math.floor(lines * 0.6)))
	local split = with_preview and columns >= 90
	local width = split and math.min(180, math.floor(columns * 0.9)) or math.min(120, math.floor(columns * 0.8))
	width = math.max(20, math.min(width, columns - 2))
	local row = math.max(0, math.floor((lines - height) / 2) - 1)
	local col = math.max(0, math.floor((columns - width) / 2))
	if not split then
		return { row = row, col = col, width = width, height = height }
	end
	-- Two frames share the width: each one loses two cells to its border.
	local list = math.floor((width - 4) / 2)
	return {
		row = row, col = col, width = list, height = height,
		preview = { row = row, col = col + list + 2, width = width - 4 - list, height = height },
	}
end

local function frame(buf, box, title)
	local win = vim.api.nvim_open_win(buf, false, {
		relative = "editor", row = box.row, col = box.col, width = box.width, height = box.height,
		border = "single", style = "minimal", focusable = false, title = title,
	})
	vim.wo[win].winhighlight = "FloatBorder:PickerBorder,CursorLine:PickerSelected"
	vim.api.nvim_set_option_value("wrap", false, { win = win, scope = "local" })
	return win
end

local Picker = {}
Picker.__index = Picker

-- Take the windows down; the focus returns to where it came from, unless it
-- went elsewhere already.
function Picker:take_down(stay)
	if picker.current == self then
		picker.current = nil
	end
	for _, win in ipairs({ self.prompt_win, self.list_win, self.preview_win }) do
		pcall(vim.api.nvim_win_hide, win)
	end
	if not stay and vim.api.nvim_win_is_valid(self.origin) then
		vim.api.nvim_set_current_win(self.origin)
	end
end

--- Close, then call done(). Leaving insert mode moves the cursor of the
--- current window back by one column, so the windows go down only after the
--- insert mode of the prompt has ended. `how` is { stay } when the focus went
--- elsewhere, { now } when another picker takes over.
---@param how? table
---@param done? fun()
function Picker:close(how, done)
	if self.closed then
		return
	end
	how = how or {}
	self.closed = true
	self.run = self.run + 1
	if self.stop then
		self.stop()
	end
	for _, timer in ipairs({ self.timer, self.delay }) do
		timer:stop()
		timer:close()
	end
	local function leave()
		self:take_down(how.stay)
		if done then
			done()
		end
	end
	if how.now then
		return leave()
	end
	local typing = vim.api.nvim_get_mode().mode:sub(1, 1) == "i"
	if typing then
		vim.api.nvim_create_autocmd("ModeChanged", {
			pattern = "i*:*", once = true, desc = "Close the picker", callback = leave,
		})
	end
	vim.cmd("stopinsert")
	if not typing then
		leave()
	end
end

function Picker:typed()
	return vim.api.nvim_buf_get_lines(self.prompt_buf, 0, 1, false)[1] or ""
end

-- Neovim reports a change of the text only when no key is waiting, so keys
-- typed in one go reach Enter before the filter ran: catch up first. Returns
-- false when the answer of a tool is still to come.
function Picker:settle()
	if self.live then
		if self:typed() ~= self.query then
			self.index = 1
			self:filter()
		end
		return self.done == self.run
	end
	if self:typed() ~= self.query then
		self.index = 1
		self:filter(true)
	elseif self.done ~= self.run then
		self:filter(true)
	end
	return true
end

-- Hand the query to the tool, once the typing rests.
function Picker:ask()
	local run, query = self.run, self.query
	if self.stop then
		self.stop()
		self.stop = nil
	end
	local function show(items, waiting)
		self.items, self.waiting = items, waiting
		self.candidates = candidates_of(vim.tbl_map(self.format, items))
		self.matches = vim.list_slice(self.candidates, 1, config.get("picker.max_results"))
		self:render(#items)
	end
	if vim.trim(query) == "" then
		self.done = run
		return show({}, false)
	end
	if #self.items == 0 then
		show({}, true)
	end
	self.delay:stop()
	self.delay:start(100, 0, vim.schedule_wrap(function()
		if self.closed or run ~= self.run then
			return
		end
		self.stop = self.live(query, function(items)
			if self.closed or run ~= self.run then
				return
			end
			self.stop, self.done = nil, run
			show(items, false)
			if self.chosen then
				self[self.chosen[1]](self, self.chosen[2])
			end
		end)
	end))
end

--- The item under the cursor of the list, or nil.
function Picker:selected()
	local match = self.matches[self.index]
	return match and self.items[match.index]
end

function Picker:choose(how)
	if not self:settle() then
		self.chosen = { "choose", how } -- when the answer is there
		return
	end
	self.chosen = nil
	local item = self:selected()
	if item ~= nil then
		self:close(nil, function()
			self.on_choice(item, how)
		end)
	end
end

function Picker:move(step)
	self:settle()
	if #self.matches == 0 then
		return
	end
	local last = #self.matches
	local target = self.index + step
	-- One step wraps around; a page stops at the end.
	if math.abs(step) == 1 then
		target = (target - 1) % last + 1
	end
	self.index = math.max(1, math.min(last, target))
	self:point()
end

--- Send what is listed to the quickfix list and open it.
function Picker:to_quickfix()
	if not self:settle() then
		self.chosen = { "to_quickfix" }
		return
	end
	local entries = {}
	for i, match in ipairs(self.matches) do
		entries[i] = self.quickfix and self.quickfix(self.items[match.index]) or { text = match.text }
	end
	if #entries == 0 then
		return
	end
	self:close(nil, function()
		vim.fn.setqflist({}, " ", { title = self.prompt, items = entries })
		vim.cmd("botright copen")
	end)
end

-- Mark the current row and show its preview, once the cursor rests.
function Picker:point()
	vim.api.nvim_win_set_cursor(self.list_win, { self.index + 1, 0 })
	vim.api.nvim_win_call(self.list_win, function()
		-- The free row above the list stays on screen at the top.
		if self.index < vim.api.nvim_win_get_height(self.list_win) then
			vim.fn.winrestview({ topline = 1 })
		end
	end)
	self.marker = vim.api.nvim_buf_set_extmark(self.list_buf, namespace, self.index, 0, {
		id = self.marker, virt_text = { { ">", "PickerPrompt" } }, virt_text_pos = "overlay",
	})
	if not self.preview_win then
		return
	end
	self.timer:stop()
	self.timer:start(40, 0, vim.schedule_wrap(function()
		if not self.closed then
			self:show_preview()
		end
	end))
end

function Picker:show_preview()
	local item = self:selected()
	-- A buffer of its own for every item: a late answer writes into the past.
	local buf = scratch.new({ typed = true })
	vim.api.nvim_win_set_buf(self.preview_win, buf)
	if item ~= nil then
		local ok, err = pcall(self.preview, item, buf)
		if not ok then
			vim.api.nvim_buf_set_lines(buf, 0, 1, false, vim.split("No preview: " .. tostring(err), "\n"))
		end
	end
end

-- Draw the list: the free row, then one line per match with its matched
-- characters painted, or one line that says why there is none.
function Picker:render(count)
	local lines, terms = { "" }, terms_of(self.query)
	for i, match in ipairs(self.matches) do
		lines[i + 1] = "  " .. match.text:gsub("[%c]", "?")
	end
	local note = nil
	if #self.matches == 0 then
		note = self.waiting and "Searching" or self.live and (vim.trim(self.query) == "" and "Type to search" or "No match")
			or #self.items == 0 and "Nothing to choose from"
			or "No match"
		lines[2] = "  " .. note
	end
	local buf = self.list_buf
	scratch.write(buf, lines)
	vim.api.nvim_buf_clear_namespace(buf, namespace, 0, -1)
	self.marker = nil
	if note then
		vim.api.nvim_buf_set_extmark(buf, namespace, 1, 0, { end_col = #lines[2], hl_group = "PickerDim" })
	end
	if #terms > 0 and not self.live then
		for i, match in ipairs(self.matches) do
			local at = {}
			score(terms, match, at)
			for _, position in ipairs(at) do
				vim.api.nvim_buf_set_extmark(buf, namespace, i, position + 1, {
					end_col = position + 2,
					hl_group = "PickerMatch",
				})
			end
		end
	end
	vim.wo[self.list_win].cursorline = #self.matches > 0
	self.counter = vim.api.nvim_buf_set_extmark(self.prompt_buf, namespace, 0, 0, {
		id = self.counter,
		virt_text = { { ("%d/%d"):format(count, #self.items), "PickerDim" } },
		virt_text_pos = "right_align",
	})
	self.index = math.max(1, math.min(self.index, #self.matches))
	if #self.matches > 0 then
		self:point()
	elseif self.preview_win then
		self:show_preview()
	end
end

-- Filter for the text of the prompt. A long list is searched in slices, and
-- the next keystroke stops what still runs.
function Picker:filter(at_once)
	self.query = self:typed()
	self.run = self.run + 1
	if self.live then
		self.chosen = nil
		return self:ask()
	end
	local run = self.run
	local limit = config.get("picker.max_results")
	local thread
	local function resume()
		local ok, err = coroutine.resume(thread)
		if not ok then
			vim.notify("picker: " .. tostring(err), vim.log.levels.ERROR)
		end
	end
	thread = coroutine.create(function()
		local best, count = search(self.query, self.candidates, limit, not at_once and function()
			vim.schedule(resume)
			coroutine.yield()
			return run == self.run
		end or nil)
		if best and run == self.run then
			self.matches, self.done = best, run
			self:render(count)
		end
	end)
	resume()
end

--- Replace the items, such as when a search tool delivered them. `waiting`
--- says that more will come.
function Picker:set_items(items, waiting)
	if self.closed then
		return
	end
	self.items = items
	self.waiting = waiting or false
	local texts = {}
	for i, item in ipairs(items) do
		texts[i] = self.format(item)
	end
	self.candidates = candidates_of(texts)
	self:filter()
end

local function keymap(self)
	local function half()
		return math.floor(vim.api.nvim_win_get_height(self.list_win) / 2)
	end
	local keys = {
		{ "<C-n>", function() self:move(1) end, "Next item" },
		{ "<Down>", function() self:move(1) end, "Next item" },
		{ "<C-p>", function() self:move(-1) end, "Previous item" },
		{ "<Up>", function() self:move(-1) end, "Previous item" },
		{ "<C-d>", function() self:move(half()) end, "Half a page down" },
		{ "<C-u>", function() self:move(-half()) end, "Half a page up" },
		{ "<CR>", function() self:choose("edit") end, "Open" },
		{ "<C-v>", function() self:choose("vsplit") end, "Open in a vertical split" },
		{ "<C-s>", function() self:choose("split") end, "Open in a horizontal split" },
		{ "<C-t>", function() self:choose("tab") end, "Open in a new tab" },
		{ "<C-q>", function() self:to_quickfix() end, "Send the items to the quickfix list" },
		{ "<Esc>", function() self:close() end, "Close" },
		{ "<C-c>", function() self:close() end, "Close" },
	}
	for _, key in ipairs(keys) do
		vim.keymap.set({ "i", "n" }, key[1], key[2], { buffer = self.prompt_buf, nowait = true, desc = key[3] })
	end
end

--- Open the picker. One is open at most: a second one replaces the first.
---@param opts table
---@return table
function picker.pick(opts)
	if picker.current then
		picker.current:close({ now = true })
	end
	local self = setmetatable({
		prompt = opts.prompt or "Choose",
		format = opts.format or tostring,
		on_choice = opts.on_choice or function() end,
		preview = opts.preview,
		quickfix = opts.quickfix,
		items = {}, candidates = {}, matches = {},
		index = 1, run = 0, query = "",
		origin = vim.api.nvim_get_current_win(),
		live = opts.live,
		timer = assert(vim.uv.new_timer()), -- the preview
		delay = assert(vim.uv.new_timer()), -- the question to a tool
	}, Picker)
	picker.current = self

	local box = geometry(opts.preview ~= nil and config.get("picker.preview"))
	self.list_buf = scratch.new()
	self.prompt_buf = scratch.new({ typed = true, filetype = "dwpvim-picker" })
	self.list_win = frame(self.list_buf, box)
	if box.preview then
		self.preview_win = frame(scratch.new(), box.preview)
	end
	self.prompt_win = vim.api.nvim_open_win(self.prompt_buf, true, {
		relative = "win", win = self.list_win, row = 0, col = 0, width = box.width, height = 1,
		border = "none", style = "minimal", zindex = 60,
	})
	vim.wo[self.prompt_win].winhighlight = "NormalFloat:PickerPrompt"
	vim.wo[self.prompt_win].wrap = false
	vim.api.nvim_buf_set_extmark(self.prompt_buf, namespace, 0, 0, {
		virt_text = { { " " .. self.prompt .. " > ", "PickerDim" } },
		virt_text_pos = "inline",
		right_gravity = false,
	})
	keymap(self)
	local group = vim.api.nvim_create_augroup("dwpvim_picker", { clear = true })
	vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI" }, {
		group = group, buffer = self.prompt_buf, desc = "Filter the items",
		callback = function()
			if self:typed() ~= self.query then -- or settle() was faster
				self.index = 1
				self:filter()
			end
		end,
	})
	vim.api.nvim_create_autocmd("WinLeave", {
		group = group, buffer = self.prompt_buf, desc = "Close the picker when it loses the focus",
		callback = vim.schedule_wrap(function()
			self:close({ stay = true })
		end),
	})
	vim.api.nvim_create_autocmd("VimResized", {
		group = group, desc = "Close the picker when the editor is resized",
		callback = function()
			self:close()
		end,
	})
	vim.cmd("startinsert")
	self:set_items(opts.items or {}, opts.items == nil and opts.live == nil)
	return self
end

return picker
