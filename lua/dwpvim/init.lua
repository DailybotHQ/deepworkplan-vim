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
lazy({ "BufEnter", "BufWritePost" }, "Remember a recent file", false, function(event)
	vim.schedule(function()
		require("dwpvim.recent").add(event.buf)
	end)
end)
