-- The boot chain of DeepWorkPlan Vim. init.lua requires this module and
-- nothing else. The steps run once, in this order, and nothing beyond them
-- runs at boot: no feature module is loaded, no process is started and no
-- file is read besides the configuration. A feature loads when its key or
-- its event fires.
--
--   1. options.apply()  the sane defaults and the performance flags
--   2. config.load()    the defaults, then dwpvim.json, then .dwpvim.json
--   3. keys.register()  the mapping table; a callback loads its module on
--                       the first press
--   4. theme.setup()    the color scheme of the first frame
--   5. lazy events      autocommands that load a feature when its event fires

local options = require("dwpvim.options")
local config = require("dwpvim.config")
local keys = require("dwpvim.keys")
local theme = require("dwpvim.theme")

options.apply()
config.load()
keys.register()
theme.setup({ variant = config.get("theme.variant") })
theme.register()

-- The lazy events. `once` drops the autocommand after its first run; the
-- feature registers what it needs from then on.
local group = vim.api.nvim_create_augroup("dwpvim", { clear = true })
local function lazy(events, desc, once, run)
	vim.api.nvim_create_autocmd(events, { group = group, desc = desc, once = once, callback = run })
end

lazy("VimEnter", "Start the tab line", true, function()
	require("dwpvim.tabline").start()
end)
lazy("VimEnter", "Open the explorer", true, function()
	require("dwpvim.explorer").start()
end)
-- After the first frame: it starts a process.
lazy("VimEnter", "Read the git status", true, function()
	vim.schedule(function()
		require("dwpvim.git")
	end)
end)
-- After the event and not in it: the client of Neovim is not cheap to load,
-- and the file should show first.
lazy("FileType", "Start the language servers of a filetype", false, function(event)
	if vim.bo[event.buf].buftype == "" then
		vim.schedule(function()
			require("dwpvim.lsp").enable(event.match)
		end)
	end
end)
lazy({ "BufEnter", "BufWritePost" }, "Remember a recent file", false, function(event)
	vim.schedule(function()
		require("dwpvim.recent").add(event.buf)
	end)
end)

lazy("VimEnter", "Draw the start page", true, function()
	if vim.fn.argc() == 0 then
		require("dwpvim.start").open()
	end
end)
if #config.warnings > 0 then
	lazy("VimEnter", "Say what is wrong in the configuration", true, vim.schedule_wrap(config.warn))
end

-- The commands that belong to a feature; each loads it when it runs.
vim.api.nvim_create_user_command("DwpLsp", function()
	require("dwpvim.lsp").show()
end, { desc = "Show the language servers and how to install the missing ones" })
local config_actions = { "edit", "reload" }
vim.api.nvim_create_user_command("DwpConfig", function(command)
	config.command(command.args)
end, {
	desc = "Show, edit or reload the configuration", nargs = "?",
	complete = function(lead)
		return vim.tbl_filter(function(action)
			return vim.startswith(action, lead)
		end, config_actions)
	end,
})
