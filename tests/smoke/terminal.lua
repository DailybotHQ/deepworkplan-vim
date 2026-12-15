-- Terminal: a split and a float, each toggled by its chord, with a job that
-- survives the toggles and a shell from the configuration.

local h = dofile("tests/smoke/harness.lua")

h.check(pcall(require, "dwpvim.terminal"), "the terminal module is missing")
if not package.loaded["dwpvim.terminal"] then
	h.done()
end

local dir = vim.uv.fs_realpath(h.scratch())
vim.fn.writefile({ "a" }, dir .. "/a.txt")
local child = h.child({ cwd = dir, args = { "a.txt" }, project = { terminal = { shell = "/no/such" } } })
h.eq(child.lua('return require("dwpvim.config").get("terminal.shell")'), "", "a shell that a project file names")
child.lua('require("dwpvim.config").values.terminal.shell = "/bin/sh"')
child.lua("_G.notes = {} vim.notify = function(message) notes[#notes + 1] = message end")
local function facts()
	return child.lua([[
		local win = vim.api.nvim_get_current_win()
		local config = vim.api.nvim_win_get_config(win)
		return {
			windows = #vim.api.nvim_tabpage_list_wins(0),
			float = config.relative ~= "",
			terminal = vim.bo.buftype == "terminal",
			listed = vim.bo.buflisted,
			name = vim.api.nvim_buf_get_name(0),
			job = vim.b.terminal_job_id,
		}
	]])
end
local TYPING = 'vim.api.nvim_get_mode().mode == "t"'
local NORMAL = 'vim.api.nvim_get_mode().mode:find("^n") ~= nil'
local function shows(text)
	return child.wait(("table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false)):find(%q, 1, true) ~= nil"):format(text))
end

for _, case in ipairs({ { "<Space>tt", false, "the split" }, { "<Space>tf", true, "the float" } }) do
	local chord, float, label = case[1], case[2], case[3]
	local before = facts()
	child.type(chord)
	h.check(child.wait(TYPING), "%s does not take the keys", label)
	local shown = facts()
	h.eq({ shown.terminal, shown.float, shown.listed }, { true, float, false }, label)
	h.eq(shown.windows, before.windows + 1, "windows with " .. label)
	h.check(vim.endswith(shown.name, "/bin/sh"), "the shell of %s: %s", label, shown.name)
	child.type("MARK=kept; pwd<CR>")
	h.check(shows(dir), "%s does not start in the working directory", label)
	if float then
		child.type("<Esc>")
	else
		child.type("<Esc>")
		child.wait("false", 50)
		h.check(child.lua("return " .. TYPING), "Esc belongs to the program in %s", label)
		child.type("x<C-u>") -- the shell takes Esc as the start of a chord
		child.type("<C-\\><C-n>")
	end
	h.check(child.wait(NORMAL), "normal mode in %s", label)
	child.type(chord)
	h.check(child.wait("vim.bo.buftype == ''"), "the chord does not hide %s", label)
	h.eq(facts().windows, before.windows, "windows after hiding " .. label)
	child.type(chord)
	h.check(child.wait(TYPING), "%s does not come back", label)
	h.eq(facts().job, shown.job, "the job of " .. label .. " after a toggle")
	child.type("echo again-$MARK<CR>")
	h.check(shows("again-kept"), "the shell of %s lost its state", label)
	-- The end of the shell takes the window and the buffer with it.
	child.type("exit<CR>")
	h.check(child.wait("vim.bo.buftype == ''"), "%s stays after the shell ended", label)
	h.check(child.wait("#vim.api.nvim_tabpage_list_wins(0) == " .. before.windows), "the window of %s stays", label)
	child.type(chord)
	h.check(child.wait(TYPING), "%s does not start again", label)
	h.check(facts().job ~= shown.job, "the job of %s after its shell ended", label)
	child.type("<C-\\><C-n>")
	child.wait(NORMAL)
	child.type(chord)
	h.check(child.wait("vim.bo.buftype == ''"), "the chord does not hide the new %s", label)
end

-- The float hides on a second Esc and when it loses the focus.
child.type("<Space>tf")
child.wait(TYPING)
child.type("<Esc>")
child.wait(NORMAL)
child.type("<Esc>")
h.check(child.wait("vim.bo.buftype == ''"), "a second Esc does not hide the float")
child.type("<Space>tf")
child.wait(TYPING)
child.lua('vim.api.nvim_set_current_win(require("dwpvim.layout").edit_windows()[1])')
h.check(
	child.wait([[vim.iter(vim.api.nvim_tabpage_list_wins(0)):all(function(win)
		return vim.api.nvim_win_get_config(win).relative == ""
	end)]]),
	"the float stays after it lost the focus"
)

-- A file never opens inside a terminal.
child.lua('vim.cmd("stopinsert")')
child.type("<Space>tt")
child.wait(TYPING)
child.type("<C-\\><C-n>")
child.wait(NORMAL)
child.lua('require("dwpvim.layout").open_file("a.txt")')
h.eq(child.lua('return { vim.fn.expand("%:t"), vim.bo.buftype }'), { "a.txt", "" }, "a file opened from a terminal")

-- A shell that does not exist is a message.
child.lua([[
	require("dwpvim.config").values.terminal.shell = "/no/such/shell"
	package.loaded["dwpvim.terminal"] = nil -- no terminal is kept
	require("dwpvim.terminal").toggle("float")
]])
local note = tostring(child.lua("return notes[#notes]"))
h.check(note:find("Could not start the shell", 1, true) ~= nil, "a missing shell: %s", note)
h.check(child.lua("return vim.api.nvim_win_get_config(0).relative") == "", "an empty float stays")
h.eq(child.messages():find("E%d+:"), nil, "an error message: " .. child.messages())

h.done()
