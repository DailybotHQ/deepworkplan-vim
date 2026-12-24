-- Two terminals, each toggled by its chord: one in a split below the edit
-- window and a floating one. Hiding a terminal keeps its job; the job ends
-- with its shell, with the buffer, or with the editor.

local config = require("dwpvim.config")
local float = require("dwpvim.float")
local layout = require("dwpvim.layout")

local terminal = {}

local open = {} -- "split" or "float" -> its buffer

-- The window that shows a terminal, in the current tab page.
local function window(kind)
	local buf = open[kind]
	if buf and vim.api.nvim_buf_is_valid(buf) then
		for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
			if vim.api.nvim_win_get_buf(win) == buf then
				return win
			end
		end
	end
end

local function hide(kind)
	local win = window(kind)
	if not win then
		return
	end
	if #layout.edit_windows() == 1 and layout.is_edit(win) then
		layout.edit_window() -- never the last window of the edit area
	end
	vim.api.nvim_win_hide(win)
end

local function show(kind, buf)
	if kind == "float" then
		local width, height = math.floor(vim.o.columns * 0.8), math.floor(vim.o.lines * 0.7)
		vim.api.nvim_open_win(buf, true, float.centered(width, height, "Terminal"))
		return
	end
	local edit = layout.edit_window()
	local height = math.max(5, math.floor(vim.api.nvim_win_get_height(edit) * 0.35))
	vim.api.nvim_open_win(buf, true, { split = "below", win = edit, height = height, style = "minimal" })
end

-- Start the shell in the current window. The buffer goes when it ends.
local function start(kind, buf)
	local shell = config.get("terminal.shell")
	if shell == "" then
		shell = vim.env.SHELL or vim.o.shell
	end
	local job = vim.fn.jobstart({ shell }, {
		term = true,
		cwd = vim.fn.getcwd(),
		on_exit = function()
			if vim.api.nvim_buf_is_valid(buf) then
				hide(kind)
				pcall(vim.api.nvim_buf_delete, buf, { force = true })
			end
		end,
	})
	return job > 0
end

--- Show or hide a terminal: "split" or "float". Shown, it takes the keys.
---@param kind "split"|"float"
function terminal.toggle(kind)
	if window(kind) then
		return hide(kind)
	end
	local buf = open[kind]
	local fresh = not (buf and vim.api.nvim_buf_is_valid(buf))
	if fresh then
		buf = vim.api.nvim_create_buf(false, true)
		open[kind] = buf
	end
	show(kind, buf)
	if fresh then
		local ok, started = pcall(start, kind, buf)
		if not (ok and started) then
			open[kind] = nil
			hide(kind)
			pcall(vim.api.nvim_buf_delete, buf, { force = true })
			local message = ok and "Could not start the shell" or ("Could not start the shell: %s"):format(started)
			vim.notify(message, vim.log.levels.ERROR)
			return
		end
		vim.bo[buf].bufhidden = "hide"
		if kind == "float" then
			local function hide_float()
				hide(kind)
			end
			vim.keymap.set("t", "<Esc>", "<C-\\><C-n>", { buffer = buf, desc = "Go to normal mode" })
			vim.keymap.set("n", "<Esc>", hide_float, { buffer = buf, desc = "Hide the terminal" })
			vim.api.nvim_create_autocmd("WinLeave", {
				buffer = buf, desc = "Hide the floating terminal when it loses the focus",
				callback = vim.schedule_wrap(hide_float),
			})
		end
	end
	vim.cmd("startinsert")
end

return terminal
