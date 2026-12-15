-- The confirmation pattern of docs/DESIGN.md: one question that names the
-- object and the loss, the safe choice first. Anything but the destructive
-- choice (Enter, Esc, q, Ctrl-c, no answer) is the safe one.

--- Ask, then call yes() only when the destructive choice was taken.
---@param question string such as "Delete docs/old.md?"
---@param choice string the destructive choice, such as "Delete"
---@param yes fun()
---@param safe? string the safe choice, "Keep" by default
return function(question, choice, yes, safe)
	vim.ui.select({ safe or "Keep", choice }, { prompt = question, kind = "dwpvim-confirm" }, function(picked)
		if picked == choice then
			yes()
		end
	end)
end
