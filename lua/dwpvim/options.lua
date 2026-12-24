-- The Neovim options of DeepWorkPlan Vim: the sane defaults and the
-- performance flags. Every option here has its reason next to it; an option
-- without one does not belong here, and a performance flag stays only when a
-- measurement showed a difference. The boot smoke asserts each value.
--
-- Neovim's own defaults are kept where they are already sane: `backup` off,
-- `hidden`, `mouse`, `laststatus`, `smarttab`, the clipboard off by default.

-- The values: the option name and what v2 sets it to.
local values = {
	-- Line numbers: a jump lands on a numbered target, and the git review
	-- refers to lines.
	number = true,
	-- New windows open below and to the right: the left dock keeps its place.
	splitbelow = true,
	splitright = true,
	-- A search without a capital letter ignores case; one with a capital
	-- letter respects it.
	ignorecase = true,
	smartcase = true,
	-- No swap file: opening a file writes nothing and leaves no `.swp` behind.
	-- A crash loses the unsaved changes of that session.
	swapfile = false,
	-- No backup copy while a file is written: a save is one write, and no
	-- `name~` file appears in the tree meanwhile (Neovim writes that copy
	-- next to the file).
	writebackup = false,
	-- Both lines are expressions: the module that renders one loads on the
	-- first redraw. The tab line stays hidden until lua/dwpvim/tabline.lua
	-- sees a second listed buffer. The mode is a part of the status line.
	statusline = "%!v:lua.require'dwpvim.statusline'.line()",
	tabline = "%!v:lua.require'dwpvim.tabline'.line()",
	showtabline = 0,
	showmode = false,
	-- The sign column is always there, so the change signs and the
	-- diagnostics never shift the text when they appear.
	signcolumn = "yes"
}

-- Set every value. The explorer takes the place of netrw, which would open a
-- listing of its own for a folder.
local function apply()
	-- Only the packages Neovim ships with. What another setup left under the
	-- data directory (version 1 kept its plugins there) would start by itself.
	vim.o.packpath = vim.env.VIMRUNTIME
	vim.g.loaded_netrw = 1
	vim.g.loaded_netrwPlugin = 1
	for name, value in pairs(values) do
		vim.o[name] = value
	end
end

return { values = values, apply = apply }
