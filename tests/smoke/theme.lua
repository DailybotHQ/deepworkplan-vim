-- Theme: both variants define every group v2 uses, in true color and on 16
-- colors; every role keeps its contrast; the theme follows 'background'.

local h = dofile("tests/smoke/harness.lua")

local loaded, theme = pcall(require, "dwpvim.theme")
local has_palette, palette = pcall(require, "dwpvim.palette")
h.check(loaded and has_palette, "the theme or the palette module is missing")
if not (loaded and has_palette) then
	h.done()
end

h.eq(theme.variant, "dark", "the variant at start")
h.eq(vim.g.colors_name, "dwp", "the color scheme at start")

-- 1. The groups. The own groups are read from the document, so that a group
-- named there and forgotten in the theme fails.
local required = vim.split(
	[[Normal NormalNC NormalFloat FloatBorder FloatTitle WinSeparator Title Directory NonText LineNr CursorLineNr
	SignColumn CursorLine Visual Search CurSearch IncSearch MatchParen QuickFixLine StatusLine StatusLineNC TabLine
	TabLineSel TabLineFill Pmenu PmenuSel PmenuMatch PmenuSbar PmenuThumb ErrorMsg WarningMsg MoreMsg DiffAdd
	DiffChange DiffDelete DiffText Comment Statement String Function Type Identifier Constant Number Boolean
	@keyword @string @comment @function @type @variable @constant @number @boolean DiagnosticError DiagnosticWarn
	DiagnosticInfo DiagnosticHint DiagnosticUnderlineError LspInlayHint @lsp.type.namespace @lsp.type.variable
	@lsp.type.parameter @lsp.type.enumMember]],
	"%s+"
)
local design = table.concat(vim.fn.readfile("docs/DESIGN.md"), "\n")
local own = 0
for name in design:gmatch("`([A-Z]%a+)`") do
	for _, prefix in ipairs({ "Explorer", "Picker", "Start", "GitSign", "Review" }) do
		if vim.startswith(name, prefix) and name ~= prefix and not vim.tbl_contains(required, name) then
			required[#required + 1] = name
			own = own + 1
		end
	end
end
h.check(own >= 28, "docs/DESIGN.md names only %d groups of the editor", own)

local function has_color(name, truecolor)
	local hl = vim.api.nvim_get_hl(0, { name = name, link = false })
	if truecolor then
		return hl.fg ~= nil or hl.bg ~= nil or hl.sp ~= nil
	end
	return hl.ctermfg ~= nil or hl.ctermbg ~= nil or next(hl.cterm or {}) ~= nil
end

local values = {}
for _, variant in ipairs({ "dark", "light" }) do
	for _, truecolor in ipairs({ true, false }) do
		vim.o.termguicolors = truecolor
		theme.setup({ variant = variant })
		for _, name in ipairs(required) do
			h.check(has_color(name, truecolor), "%s is empty (%s, true color %s)", name, variant, tostring(truecolor))
		end
	end
	h.eq(vim.o.background, variant, "background of the variant")
	values[variant] = vim.api.nvim_get_hl(0, { name = "Normal" })
	h.eq(("#%06x"):format(values[variant].bg), palette[variant].background[1], "the canvas of " .. variant)
end
h.check(values.dark.bg ~= values.light.bg, "both variants share one background")

-- A surface that is only a tint keeps a visible attribute on 16 colors.
for _, name in ipairs({ "Visual", "Search", "ExplorerCursorLine", "PickerSelected", "ReviewSelected", "TabLineSel" }) do
	local cterm = vim.api.nvim_get_hl(0, { name = name }).cterm or {}
	h.check(cterm.reverse == true, "%s is invisible on 16 colors", name)
end

-- 2. The contrast, computed from the palette.
local function luminance(hex)
	local total = 0
	for i, weight in ipairs({ 0.2126, 0.7152, 0.0722 }) do
		local c = tonumber(hex:sub(2 * i, 2 * i + 1), 16) / 255
		total = total + weight * (c <= 0.03928 and c / 12.92 or ((c + 0.055) / 1.055) ^ 2.4)
	end
	return total
end
local function ratio(a, b)
	local x, y = luminance(a), luminance(b)
	return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05)
end
h.check(math.abs(ratio("#000000", "#ffffff") - 21) < 0.01, "the contrast formula is wrong")

local normal = {
	"foreground", "bright", "accent", "added", "changed", "removed", "error", "warning", "information", "hint",
	"keyword", "string", "func", "type", "variable", "constant", "number", "boolean",
}
local dim = { "dim", "comment", "border" }
local surfaces = { "background", "alt_background", "float_background" }
for _, variant in ipairs({ "dark", "light" }) do
	local colors = palette[variant]
	local function contrast(role, surface, least)
		local text, back = colors[role], colors[surface]
		h.check(text ~= nil and back ~= nil, "no role %s or %s in %s", role, surface, variant)
		local exact = ratio(text[1], back[1])
		h.check(exact >= least, "%s: %s on %s is %.2f:1, below %.1f", variant, role, surface, exact, least)
		local system = ratio(palette.system[text[2]], palette.system[back[2]])
		h.check(system >= least, "%s, 16 colors: %s on %s is %.2f:1", variant, role, surface, system)
	end
	for _, surface in ipairs(surfaces) do
		for _, role in ipairs(normal) do
			contrast(role, surface, 4.5)
		end
		for _, role in ipairs(dim) do
			contrast(role, surface, 3)
		end
	end
	-- What the theme draws on a tint: the body text, and on the status line
	-- the branch and the diagnostics.
	for _, surface in ipairs({ "added_line", "changed_line", "removed_line", "changed_text", "selection", "search" }) do
		contrast("foreground", surface, 4.5)
	end
	for _, role in ipairs({ "bright", "accent", "error", "warning" }) do
		contrast(role, "selection", 4.5)
	end
	contrast("removed", "removed_line", 4.5)
end

-- 3. Switching: the command, the chord, :colorscheme and the background.
local function at(variant, how)
	h.eq(theme.variant, variant, "the variant after " .. how)
	h.eq(vim.g.colors_name, variant == "dark" and "dwp" or "dwp-light", "the color scheme after " .. how)
	h.eq(vim.o.background, variant, "the background after " .. how)
	h.eq(vim.api.nvim_get_hl(0, { name = "Normal" }).bg, values[variant].bg, "the canvas after " .. how)
end
vim.cmd("DwpTheme dark")
at("dark", ":DwpTheme dark")
vim.cmd("DwpTheme light")
at("light", ":DwpTheme light")
vim.cmd("DwpTheme toggle")
at("dark", ":DwpTheme toggle")
vim.api.nvim_feedkeys(" Tt", "xt", false)
at("light", "SPC T t")
vim.cmd("colorscheme dwp")
at("dark", ":colorscheme dwp")
vim.cmd("colorscheme dwp-light")
at("light", ":colorscheme dwp-light")
h.eq(vim.fn.getcompletion("DwpTheme t", "cmdline"), { "toggle" }, "the completion of :DwpTheme")

-- 4. A started editor follows 'background', and the project picks the variant.
local child = h.child({ project = { theme = { variant = "light" } } })
local facts = [[return { require("dwpvim.theme").variant, vim.g.colors_name, vim.o.background,
	vim.api.nvim_get_hl(0, { name = "Normal" }).bg }]]
h.eq(child.lua(facts), { "light", "dwp-light", "light", values.light.bg }, "the start with theme.variant light")
child.lua('vim.cmd("set background=dark")')
h.eq(child.lua(facts), { "dark", "dwp", "dark", values.dark.bg }, "after :set background=dark")
child.lua('vim.o.background = "light"')
h.eq(child.lua(facts), { "light", "dwp-light", "light", values.light.bg }, "after setting the background to light")
child.lua('vim.cmd("DwpTheme toggle")')
h.eq(child.lua(facts), { "dark", "dwp", "dark", values.dark.bg }, "after :DwpTheme toggle")
-- Another color scheme is left alone when the background changes.
child.lua('vim.cmd("colorscheme habamax")')
child.lua('vim.cmd("set background=light")')
h.check(not vim.startswith(tostring(child.lua("return vim.g.colors_name")), "dwp"), "a foreign color scheme was replaced")
h.eq(child.messages(), "", "the messages of the child")

h.done()
