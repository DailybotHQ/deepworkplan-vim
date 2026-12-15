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

local options = require("dwpvim.options")
local config = require("dwpvim.config")
local keys = require("dwpvim.keys")
local theme = require("dwpvim.theme")

options.apply()
config.load()
keys.register()
theme.setup({ variant = config.get("theme.variant") })
theme.register()
