-- The two color schemes of DeepWorkPlan Vim, dwp (dark) and dwp-light: the
-- palette applied to every group v2 and the interface of Neovim use. The
-- roles are in docs/DESIGN.md and the values in lua/dwpvim/palette.lua; no
-- color appears here.

local palette = require("dwpvim.palette")

local theme = {}

--- The variant in effect: "dark", "light", or nil before the first setup().
theme.variant = nil

local names = { dark = "dwp", light = "dwp-light" }
local plain = {}

-- Is the color scheme in effect one of ours? Another one is left alone.
local active = false

-- One entry per group: { text role, background role, attributes, attributes
-- without true color }. The last one defaults to the third; it is how a
-- surface that is only a tint with true color stays visible on 16 colors.
local reverse = { reverse = true }
local specs = {
	-- The editor.
	NormalNC = { "foreground", "background" },
	NormalFloat = { "foreground", "float_background" },
	FloatBorder = { "border", "float_background" },
	FloatTitle = { "bright", "float_background", { bold = true } },
	FloatFooter = { "dim", "float_background" },
	WinSeparator = { "border" },
	Title = { "bright", nil, { bold = true } },
	Directory = { "accent" },
	NonText = { "dim" },
	Whitespace = { "dim" },
	SpecialKey = { "dim" },
	EndOfBuffer = { "dim" },
	Conceal = { "dim" },
	LineNr = { "dim" },
	CursorLineNr = { "bright", nil, { bold = true } },
	SignColumn = { "dim" },
	FoldColumn = { "dim" },
	Folded = { "dim", "alt_background" },
	CursorLine = { nil, "alt_background", plain, { underline = true } },
	CursorColumn = { nil, "alt_background", plain, reverse },
	ColorColumn = { nil, "alt_background", plain, reverse },
	Visual = { nil, "selection", plain, reverse },
	Search = { nil, "search", plain, reverse },
	CurSearch = { "background", "changed", { bold = true } },
	IncSearch = { "background", "changed", { bold = true } },
	Substitute = { "background", "changed" },
	MatchParen = { "bright", "selection", { bold = true }, { bold = true, reverse = true } },
	QuickFixLine = { nil, "selection", plain, reverse },
	StatusLine = { "foreground", "selection", plain, { bold = true } },
	StatusLineNC = { "dim", "alt_background" },
	TabLine = { "dim", "alt_background" },
	TabLineFill = { "dim", "alt_background" },
	TabLineSel = { "bright", "background", { bold = true }, { bold = true, reverse = true } },
	WinBar = { "bright", nil, { bold = true } },
	WinBarNC = { "dim" },
	Pmenu = { "foreground", "float_background" },
	PmenuSel = { "background", "accent" },
	PmenuMatch = { "accent", "float_background", { bold = true } },
	PmenuMatchSel = { "background", "accent", { bold = true } },
	PmenuKind = { "dim", "float_background" },
	PmenuExtra = { "dim", "float_background" },
	PmenuSbar = { nil, "alt_background" },
	PmenuThumb = { nil, "border" },
	PmenuBorder = { "border", "float_background" },
	WildMenu = { "background", "accent" },
	ErrorMsg = { "error" },
	WarningMsg = { "warning" },
	MoreMsg = { "information" },
	ModeMsg = { "foreground" },
	Question = { "information" },
	SpellBad = { nil, nil, { undercurl = true, sp = "error" }, { underline = true } },
	SpellCap = { nil, nil, { undercurl = true, sp = "information" }, { underline = true } },
	SpellRare = { nil, nil, { undercurl = true, sp = "hint" }, { underline = true } },
	SpellLocal = { nil, nil, { undercurl = true, sp = "warning" }, { underline = true } },

	-- A diff: the line is tinted and its text keeps its color. On 16 colors
	-- there is no tint, so the state paints the text.
	DiffAdd = { nil, "added_line", plain, plain, "added" },
	DiffChange = { nil, "changed_line", plain, plain, "changed" },
	DiffDelete = { "removed", "removed_line" },
	DiffText = { nil, "changed_text", { bold = true }, reverse, "changed" },
	DiffTextAdd = { nil, "added_line", { bold = true }, reverse, "added" },
	Added = { "added" },
	Changed = { "changed" },
	Removed = { "removed" },

	-- The classic syntax groups.
	Comment = { "comment" },
	Statement = { "keyword" },
	Keyword = { "keyword" },
	PreProc = { "keyword" },
	String = { "string" },
	Character = { "string" },
	Function = { "func" },
	Type = { "type" },
	Identifier = { "variable" },
	Constant = { "constant" },
	Number = { "number" },
	Boolean = { "boolean" },
	Operator = { "foreground" },
	Delimiter = { "foreground" },
	Special = { "accent" },
	Underlined = { "accent", nil, { underline = true } },
	Todo = { "bright", nil, { bold = true } },
	Error = { "error" },

	-- The tree-sitter captures.
	["@keyword"] = { "keyword" },
	["@string"] = { "string" },
	["@string.escape"] = { "accent" },
	["@comment"] = { "comment" },
	["@function"] = { "func" },
	["@function.builtin"] = { "func" },
	["@constructor"] = { "type" },
	["@type"] = { "type" },
	["@type.builtin"] = { "type" },
	["@module"] = { "type" },
	["@variable"] = { "variable" },
	["@variable.builtin"] = { "constant" },
	["@variable.parameter"] = { "variable" },
	["@property"] = { "variable" },
	["@constant"] = { "constant" },
	["@constant.builtin"] = { "constant" },
	["@number"] = { "number" },
	["@boolean"] = { "boolean" },
	["@operator"] = { "foreground" },
	["@punctuation"] = { "foreground" },
	["@tag"] = { "keyword" },
	["@attribute"] = { "constant" },
	["@markup.heading"] = { "bright", nil, { bold = true } },
	["@markup.strong"] = { nil, nil, { bold = true } },
	["@markup.italic"] = { nil, nil, { italic = true } },
	["@markup.strikethrough"] = { nil, nil, { strikethrough = true } },
	["@markup.link"] = { "accent", nil, { underline = true } },
	["@markup.raw"] = { "string" },
	["@markup.quote"] = { "dim" },
	["@markup.list"] = { "accent" },

	-- The language client.
	DiagnosticError = { "error" },
	DiagnosticWarn = { "warning" },
	DiagnosticInfo = { "information" },
	DiagnosticHint = { "hint" },
	DiagnosticOk = { "added" },
	DiagnosticUnderlineError = { nil, nil, { undercurl = true, sp = "error" }, { underline = true } },
	DiagnosticUnderlineWarn = { nil, nil, { undercurl = true, sp = "warning" }, { underline = true } },
	DiagnosticUnderlineInfo = { nil, nil, { undercurl = true, sp = "information" }, { underline = true } },
	DiagnosticUnderlineHint = { nil, nil, { undercurl = true, sp = "hint" }, { underline = true } },
	DiagnosticUnnecessary = { "dim" },
	DiagnosticDeprecated = { nil, nil, { strikethrough = true } },
	LspInlayHint = { "dim", "alt_background" },
	LspCodeLens = { "dim" },
	LspSignatureActiveParameter = { "bright", "selection", { bold = true }, { bold = true, reverse = true } },
	LspReferenceText = { nil, "selection", plain, reverse },
	LspReferenceRead = { nil, "selection", plain, reverse },
	LspReferenceWrite = { nil, "selection", { bold = true }, reverse },

	-- Our own groups (docs/DESIGN.md).
	ExplorerRoot = { "bright", nil, { bold = true } },
	ExplorerFolder = { "accent" },
	ExplorerFile = { "foreground" },
	ExplorerDim = { "dim" },
	ExplorerCursorLine = { nil, "alt_background", plain, reverse },
	ExplorerMarkStaged = { "added" },
	ExplorerMarkChanged = { "changed" },
	ExplorerMarkDeleted = { "removed" },
	ExplorerMarkUntracked = { "changed" },
	PickerPrompt = { "bright", nil, { bold = true } },
	PickerMatch = { "accent", nil, { bold = true } },
	PickerSelected = { nil, "alt_background", { bold = true }, reverse },
	PickerDim = { "dim" },
	PickerBorder = { "border", "float_background" },
	StartName = { "bright", nil, { bold = true } },
	StartKey = { "accent" },
	StartHint = { "foreground" },
	StartDim = { "dim" },
	GitSignAdd = { "added" },
	GitSignChange = { "changed" },
	GitSignDelete = { "removed" },
	ReviewGroup = { "bright", nil, { bold = true } },
	ReviewFile = { "foreground" },
	ReviewSelected = { nil, "alt_background", { bold = true }, reverse },
	ReviewDim = { "dim" },
	ReviewAdded = { nil, "added_line", plain, plain, "added" },
	ReviewChanged = { nil, "changed_line", plain, plain, "changed" },
	ReviewRemoved = { nil, "removed_line", plain, plain, "removed" },
}

-- What the language servers name that Neovim does not map onto a capture the
-- way this theme wants it.
local links = {
	["@lsp.type.namespace"] = "@module",
	["@lsp.type.enumMember"] = "@constant",
	["@lsp.type.parameter"] = "@variable.parameter",
	["@lsp.type.variable"] = "@variable",
}

-- The 16 colors of the built-in terminal, by role.
local terminal = {
	"alt_background", "removed", "added", "changed", "func", "keyword", "type", "foreground",
	"dim", "error", "string", "warning", "accent", "boolean", "hint", "bright",
}
local terminal_light = { [1] = "bright", [8] = "dim", [9] = "border", [16] = "foreground" }

local function highlight(colors, spec)
	local fg, bg, attributes, tty, tty_fg = spec[1], spec[2], spec[3] or plain, spec[4] or spec[3] or plain, spec[5]
	local definition = vim.tbl_extend("force", {}, attributes)
	definition.sp = attributes.sp and colors[attributes.sp][1] or nil
	definition.fg = fg and colors[fg][1] or nil
	definition.bg = bg and colors[bg][1] or nil
	definition.ctermfg = (fg or tty_fg) and colors[fg or tty_fg][2] or nil
	-- A reversed surface reverses the plain text: its own background has the
	-- index of the canvas and would only hide it.
	definition.ctermbg = bg and not tty.reverse and colors[bg][2] or nil
	local cterm = vim.tbl_extend("force", {}, tty)
	cterm.sp, cterm.undercurl = nil, nil
	definition.cterm = cterm
	return definition
end

local function apply(variant)
	local colors = palette[variant]
	vim.g.colors_name = nil -- or a change of the background reloads the scheme
	if vim.o.background ~= variant then
		vim.o.background = variant
	end
	vim.cmd("highlight clear")
	local set = vim.api.nvim_set_hl
	set(0, "Normal", highlight(colors, { "foreground", "background" }))
	for name, spec in pairs(specs) do
		set(0, name, highlight(colors, spec))
	end
	for name, target in pairs(links) do
		set(0, name, { link = target })
	end
	for i, role in ipairs(terminal) do
		if variant == "light" then
			role = terminal_light[i] or role
		end
		vim.g["terminal_color_" .. (i - 1)] = colors[role][1]
	end
	vim.g.colors_name = names[variant]
end

--- Apply a variant; without one, the variant the background names.
---@param opts? { variant?: "dark"|"light" }
function theme.setup(opts)
	local variant = opts and opts.variant or vim.o.background
	if variant ~= "light" then
		variant = "dark"
	end
	theme.variant = variant
	active = true
	apply(variant)
end

--- Switch to the other variant, for the session.
function theme.toggle()
	theme.setup({ variant = theme.variant == "dark" and "light" or "dark" })
end

--- The roles of the variant in effect.
function theme.colors()
	return palette[theme.variant or "dark"]
end

--- The value of a reloaded configuration.
function theme.configure()
	theme.setup({ variant = require("dwpvim.config").get("theme.variant") })
end

--- :DwpTheme, and the theme follows 'background' when something else sets it.
function theme.register()
	local choices = { "dark", "light", "toggle" }
	vim.api.nvim_create_user_command("DwpTheme", function(command)
		local choice = command.args
		if choice == "toggle" then
			theme.toggle()
		elseif names[choice] then
			theme.setup({ variant = choice })
		else
			vim.notify("DwpTheme: choose dark, light or toggle", vim.log.levels.ERROR)
		end
	end, {
		nargs = 1,
		desc = "Switch the theme variant",
		complete = function(lead)
			return vim.tbl_filter(function(choice)
				return vim.startswith(choice, lead)
			end, choices)
		end,
	})
	local group = vim.api.nvim_create_augroup("dwpvim_theme", { clear = true })
	local on_event = vim.api.nvim_create_autocmd
	on_event("ColorScheme", {
		group = group,
		desc = "Remember whether the color scheme is one of ours",
		callback = function(event)
			active = event.match == names.dark or event.match == names.light
		end,
	})
	on_event("OptionSet", {
		group = group,
		pattern = "background",
		desc = "Follow the background with the theme",
		callback = function()
			if active and vim.o.background ~= theme.variant then
				theme.setup()
			end
		end,
	})
end

return theme
