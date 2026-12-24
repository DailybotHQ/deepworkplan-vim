-- The semantic roles of docs/DESIGN.md as values, for the dark and the light
-- theme. This is the only file of the editor that holds a color. A role is
-- { hex, index }: the exact value with true color, and the index in the
-- 16-color map below without it.

local palette = {}

--- The 16-color map both themes fall back to: what each index means when the
--- contrast of the fallback is computed. A terminal may redefine them.
palette.system = {
	[0] = "#000000", "#800000", "#008000", "#808000", "#000080", "#800080", "#008080", "#c0c0c0",
	"#808080", "#ff0000", "#00ff00", "#ffff00", "#0000ff", "#ff00ff", "#00ffff", "#ffffff",
}

palette.dark = {
	-- Surfaces. The three backgrounds share one index without true color:
	-- there the current row is shown by reversing it.
	background = { "#11161d", 0 },
	alt_background = { "#1a212b", 0 },
	float_background = { "#161c25", 0 },
	selection = { "#27405f", 0 },
	search = { "#57471b", 0 },

	-- Text and chrome.
	foreground = { "#d3dae4", 7 },
	dim = { "#818d9d", 8 },
	bright = { "#f3f6fb", 15 },
	border = { "#6a7686", 8 },
	accent = { "#74bcff", 14 },

	-- States.
	added = { "#7fd992", 10 },
	changed = { "#e8c571", 11 },
	removed = { "#ff938f", 9 },
	error = { "#ff8b87", 9 },
	warning = { "#f3b969", 11 },
	information = { "#85c9fa", 14 },
	hint = { "#86d9cb", 10 },

	-- The tinted lines of a diff; the text on them keeps the foreground.
	added_line = { "#15301f", 0 },
	changed_line = { "#302a15", 0 },
	removed_line = { "#3a1d21", 0 },
	changed_text = { "#564714", 0 },

	-- Syntax.
	keyword = { "#cda9f7", 13 },
	string = { "#a9d98f", 10 },
	comment = { "#818d9d", 8 },
	func = { "#84bbff", 14 },
	type = { "#76d3c5", 11 },
	variable = { "#d3dae4", 7 },
	constant = { "#f4ad83", 13 },
	number = { "#f2b98e", 13 },
	boolean = { "#f39cc0", 13 },
}

palette.light = {
	background = { "#fbfbf9", 15 },
	alt_background = { "#eeefec", 15 },
	float_background = { "#f4f5f2", 15 },
	selection = { "#cfe0f5", 15 },
	search = { "#f5e3a3", 15 },

	foreground = { "#27303b", 0 },
	dim = { "#697382", 8 },
	bright = { "#0d131b", 0 },
	border = { "#7b8593", 8 },
	accent = { "#0b58a8", 4 },

	added = { "#17652f", 2 },
	changed = { "#7a4f00", 5 },
	removed = { "#a8232b", 1 },
	error = { "#ad1f28", 1 },
	warning = { "#874300", 5 },
	information = { "#0a5a96", 4 },
	hint = { "#0b6259", 6 },

	added_line = { "#dbf1df", 15 },
	changed_line = { "#f8eecb", 15 },
	removed_line = { "#fbe0df", 15 },
	changed_text = { "#eed88a", 15 },

	keyword = { "#6b31ab", 5 },
	string = { "#2a6420", 2 },
	comment = { "#697382", 8 },
	func = { "#1553a8", 4 },
	type = { "#0c625c", 6 },
	variable = { "#27303b", 0 },
	constant = { "#8f3f0c", 1 },
	number = { "#8a430f", 1 },
	boolean = { "#98215c", 5 },
}

return palette
