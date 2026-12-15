-- The file explorer: the tree of the working directory in the left dock.
-- This module is its public face and its wiring; the tree is in model.lua,
-- the window in view.lua and the file operations in actions.lua.
--
--   open() close() toggle() is_open()
--   reveal(path)             show a file in the tree
--   refresh()                list the open folders again
--   render()                 draw again, such as after the marks changed
--   set_mark_provider(fn)    fn(path, folder) returns { text, group } or nil;
--                            the explorer asks and never knows who answers
--   User DwpvimTreeChanged   fires when a file changed in an open folder
--   start()                  what VimEnter does, by explorer.auto_open

local config = require("dwpvim.config")
local layout = require("dwpvim.layout")
local model = require("dwpvim.explorer.model")
local view = require("dwpvim.explorer.view")

local explorer = {}

local tree = nil -- created on the first opening
local width = nil -- the width of the session, after < and >
local provider = function() end
local drawing = false

-- Draw on the next turn of the loop, however many changes asked for it.
local function draw_soon()
	if drawing then
		return
	end
	drawing = true
	vim.schedule(function()
		drawing = false
		explorer.render()
	end)
end

local function normalize(path)
	return vim.fs.normalize(path)
end

function explorer.render()
	if tree and view.window() then
		local clipboard = package.loaded["dwpvim.explorer.actions"] and require("dwpvim.explorer.actions").clipboard
		view.render(tree:rows(), provider, clipboard and clipboard.cut and clipboard.path or nil)
	end
end

function explorer.set_mark_provider(fn)
	provider = fn or function() end
	draw_soon()
end

function explorer.is_open()
	return view.window() ~= nil
end

-- Draw now and put the cursor on a path.
local function select(path)
	explorer.render()
	view.select(path)
end

--- Show a path in the tree: the folders above it open and the cursor of the
--- explorer goes to it. A path outside the root, or hidden, changes nothing
--- or stops at the folder that holds it.
function explorer.reveal(path)
	if not tree or not explorer.is_open() then
		return
	end
	local wanted = normalize(path)
	local function go(target)
		explorer.wanted = target
		tree:reveal(target, function(shown)
			-- The user may have moved on to another file meanwhile.
			if shown and explorer.wanted == target then
				select(shown)
			end
		end)
	end
	if model.under(wanted, tree.root) then
		return go(wanted)
	end
	-- The working directory is a real path; the name of a file may not be.
	vim.uv.fs_realpath(wanted, vim.schedule_wrap(function(_, real)
		if real and tree and model.under(real, tree.root) then
			go(real)
		end
	end))
end

-- The file of the edit window, when it is one.
local function current_file()
	local win = vim.api.nvim_get_current_win()
	if not layout.is_edit(win) then
		win = layout.edit_windows()[1]
	end
	local buf = win and vim.api.nvim_win_get_buf(win)
	local name = buf and vim.api.nvim_buf_get_name(buf) or ""
	return name ~= "" and vim.bo[buf].buftype == "" and name or nil
end

local function follow()
	if config.get("explorer.follow") and explorer.is_open() then
		local file = current_file()
		if file then
			explorer.reveal(file)
		end
	end
end

local function reroot()
	local root = normalize(vim.fn.getcwd())
	if tree and tree.root ~= root then
		tree:set_root(root, follow)
		draw_soon()
	end
end

function explorer.refresh()
	if tree and explorer.is_open() then
		tree:refresh()
	end
end

-- A window that closes may leave the dock alone on screen: the last edit
-- window takes the editor with it on :q, and is replaced otherwise.
local function keep_edit_area()
	local dock = view.window()
	if not dock or #layout.edit_windows() > 0 then
		return
	end
	if vim.api.nvim_win_get_tabpage(dock) ~= vim.api.nvim_get_current_tabpage() then
		return
	end
	if #vim.api.nvim_list_tabpages() > 1 then
		explorer.close()
	else
		layout.edit_window()
	end
end

local function leave_with_last_window()
	local edit = layout.edit_windows()
	if #edit ~= 1 or edit[1] ~= vim.api.nvim_get_current_win() or not layout.dock() then
		return
	end
	if #vim.api.nvim_list_tabpages() > 1 or not explorer.is_open() then
		return
	end
	explorer.close()
	vim.schedule(function()
		explorer.open() -- still here: Neovim refused to quit
	end)
end

local function wire()
	local group = vim.api.nvim_create_augroup("dwpvim_explorer", { clear = true })
	local function on(events, desc, run)
		vim.api.nvim_create_autocmd(events, { group = group, desc = desc, callback = run })
	end
	on("BufEnter", "Reveal the current file in the explorer", vim.schedule_wrap(function()
		if layout.is_edit(vim.api.nvim_get_current_win()) then
			follow()
		end
	end))
	on("DirChanged", "Root the explorer at the working directory", vim.schedule_wrap(function()
		if config.get("explorer.follow") then
			reroot()
		end
	end))
	on("FocusGained", "Refresh the explorer", explorer.refresh)
	on("BufWritePost", "Show a file that a save created", function(event)
		local folder = normalize(vim.fs.dirname(event.match))
		if tree and explorer.is_open() and tree.expanded[folder] then
			tree:load(folder)
		end
	end)
	on("WinResized", "Fit the explorer to its width", function()
		local win = view.window()
		if win and vim.tbl_contains(vim.v.event.windows or {}, win) then
			draw_soon()
		end
	end)
	on("WinClosed", "Keep an edit window beside the explorer", vim.schedule_wrap(keep_edit_area))
	on("QuitPre", "Quit with the last edit window", leave_with_last_window)
end

-- The keys of the explorer, in the order its help shows them.
local function keymap(buf)
	local actions = require("dwpvim.explorer.actions")
	local function selected()
		return view.selected() or { path = tree.root, folder = true, root = true }
	end
	local function folder_of(row)
		return row.folder and row.path or vim.fs.dirname(row.path)
	end
	-- After an operation: list the open folders again, then show the result.
	local function settle(result)
		draw_soon()
		tree:refresh(function()
			if result then
				explorer.reveal(result)
			end
		end)
	end
	local function toggle_folder(row)
		if row.expanded then
			tree:collapse(row.path)
		else
			tree:expand(row.path)
		end
	end
	local function activate()
		local row = selected()
		if row.root then
			return
		end
		if row.folder then
			toggle_folder(row)
		else
			layout.open_file(row.path)
		end
	end
	local function resize(step)
		local win = view.window()
		width = math.max(20, math.min(120, vim.api.nvim_win_get_width(win) + step))
		vim.api.nvim_win_set_width(win, width)
		draw_soon()
	end
	local function guarded(run)
		return function()
			local row = selected()
			if not row.root then
				run(row)
			end
		end
	end

	local rows = {
		{ "j", nil, "Move down" },
		{ "k", nil, "Move up" },
		{ "gg", nil, "Go to the first row" },
		{ "G", nil, "Go to the last row" },
		{ "h", function()
			local row = selected()
			if row.root then
				return
			end
			if not (row.folder and row.expanded) then
				local parent = vim.fs.dirname(row.path)
				view.select(parent)
				row = { path = parent }
			end
			tree:collapse(row.path)
		end, "Collapse the folder" },
		{ "l", function()
			local row = selected()
			if not row.expanded then
				activate()
			end
		end, "Expand the folder or open the file" },
		{ "<CR>", activate, "Open the file or toggle the folder" },
		{ ".", function()
			tree:set_root(normalize(vim.fn.getcwd()), follow)
			draw_soon()
		end, "Root the tree at the working directory" },
		{ "R", explorer.refresh, "Refresh the tree" },
		{ "a", function()
			actions.create(folder_of(selected()), false, settle)
		end, "Create a file" },
		{ "A", function()
			actions.create(folder_of(selected()), true, settle)
		end, "Create a folder" },
		{ "r", guarded(function(row)
			actions.rename(row.path, settle)
		end), "Rename" },
		{ "d", guarded(function(row)
			actions.delete(row.path, function()
				settle()
			end)
		end), "Delete after a confirmation" },
		{ "x", guarded(function(row)
			actions.take(row.path, true)
			draw_soon()
		end), "Cut" },
		{ "c", guarded(function(row)
			actions.take(row.path, false)
			draw_soon()
		end), "Copy" },
		{ "p", function()
			actions.paste(folder_of(selected()), settle)
		end, "Paste" },
		{ "y", function()
			actions.yank(selected().path)
		end, "Yank the path" },
		{ "<lt>", function()
			resize(-2)
		end, "Narrow the explorer" },
		{ ">", function()
			resize(2)
		end, "Widen the explorer" },
		{ "H", function()
			tree.show_hidden = not tree.show_hidden
			explorer.render()
		end, "Show or hide the dotfiles" },
		{ "q", explorer.close, "Close the explorer" },
	}
	rows[#rows + 1] = { "?", function()
		local help = {}
		for _, row in ipairs(rows) do
			help[#help + 1] = (" %-6s %s "):format(row[1] == "<lt>" and "<" or row[1] == "<CR>" and "Enter" or row[1], row[3])
		end
		require("dwpvim.float").open(help, { title = "Explorer keys", name = "explorer-help" })
	end, "Show these keys" }
	for _, row in ipairs(rows) do
		if row[2] then
			vim.keymap.set("n", row[1], row[2], { buffer = buf, nowait = true, desc = row[3] })
		end
	end
	-- The press moved the cursor already; the release acts on the row.
	vim.keymap.set("n", "<LeftRelease>", function()
		local mouse = vim.fn.getmousepos()
		if mouse.winid == view.window() and mouse.line > 0 and mouse.line <= #view.rows then
			vim.api.nvim_win_set_cursor(mouse.winid, { mouse.line, 0 })
			activate()
		end
	end, { buffer = buf, desc = "Open the file or toggle the folder" })
end

--- Open the explorer in this tab page. Opened before, it moves here: there is
--- one explorer at most. The focus does not move.
function explorer.open()
	local win = view.window()
	if win and vim.api.nvim_win_get_tabpage(win) == vim.api.nvim_get_current_tabpage() then
		return win
	end
	if win then
		view.close()
	end
	view.buffer(keymap)
	win = view.open(width or config.get("explorer.width"))
	if not tree then
		tree = model.new({
			root = normalize(vim.fn.getcwd()),
			show_hidden = config.get("explorer.show_hidden"),
			ignore = config.get("explorer.ignore"),
			on_change = draw_soon,
			on_disk = function()
				vim.api.nvim_exec_autocmds("User", { pattern = "DwpvimTreeChanged", modeline = false })
			end,
		})
		wire()
	elseif config.get("explorer.follow") then
		reroot()
	end
	explorer.render()
	tree:refresh(follow)
	return win
end

--- Close the explorer. What was expanded stays so for the next opening.
function explorer.close()
	local win = view.window()
	if not win then
		return
	end
	if #vim.api.nvim_tabpage_list_wins(vim.api.nvim_win_get_tabpage(win)) == 1 then
		layout.edit_window()
	end
	local focused = win == vim.api.nvim_get_current_win()
	local edit = focused and layout.edit_window() or nil
	view.close()
	if edit and vim.api.nvim_win_is_valid(edit) then
		vim.api.nvim_set_current_win(edit)
	end
	if tree then
		tree:unwatch("/")
	end
end

--- Open the explorer and focus it, or close it.
function explorer.toggle()
	if explorer.is_open() then
		explorer.close()
	else
		vim.api.nvim_set_current_win(explorer.open())
	end
end

--- The values of a reloaded configuration.
function explorer.configure()
	if tree then
		tree:set_ignore(config.get("explorer.ignore"))
		tree.show_hidden = config.get("explorer.show_hidden")
		width = nil
		local win = view.window()
		if win then
			vim.api.nvim_win_set_width(win, config.get("explorer.width"))
		end
		draw_soon()
	end
end

-- Starts that are about one text and not about a project.
local single_text = { gitcommit = true, gitrebase = true, man = true }

--- What happens at the start, by explorer.auto_open: the dock is there in
--- the first frame and fills after it. A folder given as the argument
--- becomes the working directory.
function explorer.start()
	local argument = vim.fn.argc() == 1 and vim.fn.argv(0) or ""
	local folder = argument ~= "" and vim.fn.isdirectory(argument) == 1
	if folder then
		local listing = vim.api.nvim_get_current_buf()
		vim.api.nvim_set_current_dir(argument)
		vim.cmd("enew")
		vim.cmd("silent! argdelete *")
		pcall(vim.api.nvim_buf_delete, listing, { force = true })
	end
	local empty = folder or vim.fn.argc() == 0
	local when = config.get("explorer.auto_open")
	if when == "never" or (when == "no_args" and not empty) then
		return
	end
	local wanted = width or config.get("explorer.width")
	if single_text[vim.bo.filetype] or vim.wo.diff or vim.o.columns < wanted + 20 then
		return
	end
	local win = explorer.open()
	if empty and vim.api.nvim_buf_get_name(0) == "" and not vim.bo.modified then
		vim.api.nvim_set_current_win(win)
	end
end

return explorer
