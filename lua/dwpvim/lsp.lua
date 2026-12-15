-- Language servers over the client of Neovim. A server of the registry is
-- enabled the first time one of its filetypes shows up, and only when its
-- command exists; a missing one is silent here and named by :DwpLsp and by
-- :checkhealth dwpvim. The keys live in a buffer while a client is attached.

local config = require("dwpvim.config")
local servers = require("dwpvim.lsp.servers")

local lsp = {}

local group = vim.api.nvim_create_augroup("dwpvim_lsp", { clear = true })

--- The state of every server of `lsp.servers`, in the order of the setting:
--- its name, its row of the registry, and whether its command exists.
---@return { name: string, row: table, found: boolean }[]
function lsp.status()
	local out = {}
	for _, name in ipairs(config.get("lsp.servers")) do
		local row = servers[name]
		if row then
			out[#out + 1] = { name = name, row = row, found = vim.fn.executable(row.command[1]) == 1 }
		end
	end
	return out
end

--- Enable the servers of a filetype that can run. One that is enabled
--- already is left alone, so this is cheap to call for every buffer.
---@param filetype string
function lsp.enable(filetype)
	for _, server in ipairs(lsp.status()) do
		local row = server.row
		local wanted = server.found and vim.tbl_contains(row.filetypes, filetype)
		if wanted and not vim.lsp.is_enabled(server.name) then
			vim.lsp.config(server.name, {
				cmd = row.command,
				filetypes = row.filetypes,
				root_markers = row.roots,
				settings = row.settings,
				init_options = row.options,
			})
			vim.lsp.enable(server.name)
		end
	end
end

-- The keys, in the order of docs/KEYBINDINGS.md.
local framed = { border = "single" }
local function jump(count)
	return function()
		vim.diagnostic.jump({ count = count * vim.v.count1 })
	end
end
lsp.keys = {
	{ "n", "gd", "Go to definition", function() vim.lsp.buf.definition() end },
	{ "n", "gr", "List references", function() vim.lsp.buf.references() end },
	{ "n", "gi", "Go to implementation", function() vim.lsp.buf.implementation() end },
	{ "n", "K", "Show hover documentation", function() vim.lsp.buf.hover(framed) end },
	{ "n", "gK", "Show signature help", function() vim.lsp.buf.signature_help(framed) end },
	{ "i", "<C-s>", "Show signature help", function() vim.lsp.buf.signature_help(framed) end },
	{ "n", "<Space>cr", "Rename the symbol under the cursor", function() vim.lsp.buf.rename() end },
	{ "n", "<Space>ca", "Run a code action", function() vim.lsp.buf.code_action() end },
	{ "n", "gl", "Show the diagnostics of the current line", function() vim.diagnostic.open_float(framed) end },
	{ "n", "[d", "Go to the previous diagnostic", jump(-1) },
	{ "n", "]d", "Go to the next diagnostic", jump(1) },
}

-- The characters that open the completion besides those of the server: the
-- ones of a word, so that it comes up while a name is typed.
local function word_characters()
	local out = { "_" }
	for _, range in ipairs({ { "a", "z" }, { "A", "Z" } }) do
		for byte = range[1]:byte(), range[2]:byte() do
			out[#out + 1] = string.char(byte)
		end
	end
	return out
end

local function complete(client, buf)
	local provider = client.server_capabilities.completionProvider
	if not client.dwpvim_triggers then
		client.dwpvim_triggers = true
		provider.triggerCharacters = vim.list.unique(vim.list_extend(word_characters(), provider.triggerCharacters or {}))
	end
	vim.bo[buf].completeopt = "menuone,noselect,popup,fuzzy"
	vim.lsp.completion.enable(true, client.id, buf, { autotrigger = true })
end

local function attach(event)
	local client = vim.lsp.get_client_by_id(event.data.client_id)
	if not client then
		return
	end
	for _, key in ipairs(lsp.keys) do
		vim.keymap.set(key[1], key[2], key[4], { buffer = event.buf, desc = key[3], nowait = true })
	end
	if client:supports_method("textDocument/completion", event.buf) then
		complete(client, event.buf)
	end
end

-- The keys go with the last client.
local function detach(event)
	local others = vim.iter(vim.lsp.get_clients({ bufnr = event.buf })):any(function(client)
		return client.id ~= event.data.client_id
	end)
	if others or not vim.api.nvim_buf_is_valid(event.buf) then
		return
	end
	for _, key in ipairs(lsp.keys) do
		pcall(vim.keymap.del, key[1], key[2], { buffer = event.buf })
	end
end

--- Apply the `lsp.diagnostics` settings.
function lsp.diagnostics()
	local severity = vim.diagnostic.severity
	local want = config.get("lsp.diagnostics")
	vim.diagnostic.config({
		signs = want.signs and {
			text = { [severity.ERROR] = "E", [severity.WARN] = "W", [severity.INFO] = "I", [severity.HINT] = "H" },
		},
		virtual_text = want.virtual_text,
		underline = want.underline,
		severity_sort = true,
	})
end

--- The values of a reloaded configuration: the servers that left the setting
--- stop, the ones that joined it start for the open files.
function lsp.configure()
	lsp.diagnostics()
	local listed = config.get("lsp.servers")
	for name in pairs(servers) do
		if vim.lsp.is_enabled(name) and not vim.tbl_contains(listed, name) then
			vim.lsp.enable(name, false)
		end
	end
	for _, info in ipairs(vim.fn.getbufinfo({ bufloaded = 1 })) do
		if vim.bo[info.bufnr].buftype == "" then
			lsp.enable(vim.bo[info.bufnr].filetype)
		end
	end
end

--- The lines of :DwpLsp.
---@return string[]
function lsp.report()
	local running = {}
	for _, client in ipairs(vim.lsp.get_clients()) do
		running[client.name] = (running[client.name] or 0) + vim.tbl_count(client.attached_buffers)
	end
	local lines, missing = {}, {}
	for _, server in ipairs(lsp.status()) do
		local state = "missing"
		if server.found then
			local count = running[server.name]
			state = count and ("running, %d buffer%s"):format(count, count == 1 and "" or "s") or "ready"
		else
			missing[#missing + 1] = ("  %-22s %s"):format(server.name, server.row.install)
		end
		lines[#lines + 1] = ("%-22s %-20s %s"):format(server.name, state, table.concat(server.row.filetypes, ", "))
	end
	if #lines == 0 then
		lines[1] = "No server is listed in lsp.servers"
	end
	if #missing > 0 then
		vim.list_extend(lines, { "", "How to install the missing ones:" })
		vim.list_extend(lines, missing)
	end
	return lines
end

--- Show the report in a float.
function lsp.show()
	require("dwpvim.float").open(lsp.report(), { title = "Language servers", name = "lsp" })
end

vim.api.nvim_create_autocmd("LspAttach", { group = group, desc = "Keys and completion of a client", callback = attach })
vim.api.nvim_create_autocmd("LspDetach", { group = group, desc = "Drop the keys of the last client", callback = detach })
lsp.diagnostics()

return lsp
