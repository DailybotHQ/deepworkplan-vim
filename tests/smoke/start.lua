-- The start page: when it is drawn, what it says, and how it goes.

local h = dofile("tests/smoke/harness.lua")

h.check(vim.uv.fs_stat("lua/dwpvim/start.lua") ~= nil, "the start page is missing")
if not vim.uv.fs_stat("lua/dwpvim/start.lua") then
	h.done()
end

local dir = vim.uv.fs_realpath(h.scratch())
vim.fn.mkdir(dir .. "/src")
vim.fn.writefile({ "a" }, dir .. "/a.txt")
local PAGE = 'vim.fn.bufnr("dwpvim://start") ~= -1'
local function edit_name(child)
	return child.lua('return vim.fn.bufname(vim.api.nvim_win_get_buf(require("dwpvim.layout").edit_windows()[1]))')
end

-- 1. With no file, beside the explorer, which has the focus.
local child = h.child({ cwd = dir })
h.eq(edit_name(child), "dwpvim://start", "the edit window with no file")
h.check(child.lua("return vim.w.dwpvim_dock == true"), "the focus is not in the explorer")
h.eq(child.lua("return #vim.fn.getbufinfo({ buflisted = 1 })"), 0, "listed buffers with the start page")
local screen = table.concat(child.screen(), "\n")
h.check(screen:find("DeepWorkPlan Vim", 1, true) ~= nil, "the name is not on screen")
for _, row in ipairs(require("dwpvim.keys").rows) do
	if row.keys == "<Space>ff" or row.keys == "<Space>gs" or row.keys == "<Space>hh" then
		h.check(screen:find(row.desc, 1, true) ~= nil, "the page has no `%s`", row.desc)
	end
end
h.check(screen:find(vim.fs.basename(dir), 1, true) ~= nil, "the working directory is not on screen")
h.eq(child.lua([[
	local buf, groups = vim.fn.bufnr("dwpvim://start"), {}
	for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, -1, 0, -1, { details = true })) do
		groups[mark[4].hl_group] = (groups[mark[4].hl_group] or 0) + 1
	end
	return groups
]]), { StartName = 1, StartKey = 8, StartHint = 8, StartDim = 1 }, "the groups of the page")

-- 2. It goes when a file opens, and the window is an ordinary one again.
child.lua('require("dwpvim.layout").open_file("a.txt")')
h.eq(child.lua("return { vim.fn.bufname(), vim.wo.number, vim.wo.signcolumn }"), { "a.txt", true, "yes" }, "a file in its place")
h.check(not child.lua("return " .. PAGE), "the page stays after a file opened")
child.stop()

-- 3. Typing starts an empty buffer, and :q leaves the editor.
child = h.child({ cwd = dir, project = { explorer = { auto_open = "never" } } })
child.type("ihello<Esc>")
h.check(child.wait('vim.fn.getline(1) == "hello" and vim.bo.buftype == ""'), "i on the page")
child.stop()
child = h.child({ cwd = dir })
h.check(child.exits('vim.cmd("wincmd l") vim.cmd("quit")'), ":q on the page does not leave the editor")

-- 4. Not with a file, not over piped text; a folder is no file.
child = h.child({ cwd = dir, args = { "a.txt" } })
h.check(not child.lua("return " .. PAGE), "the page with a file")
child.stop()
child = h.child({ cwd = dir, args = { "-c", "call setline(1, 'text')" } })
h.check(child.lua('return vim.fn.getline(1) == "text" or vim.fn.bufnr("dwpvim://start") == -1'), "the page over a text")
child.stop()
child = h.child({ cwd = dir, args = { "src" } })
h.eq(edit_name(child), "dwpvim://start", "the edit window with a folder")
h.check(child.screen()[1] ~= nil, "no screen")
h.eq(child.messages():find("E%d+:"), nil, "an error message: " .. child.messages())
child.stop()

h.done()
