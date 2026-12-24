-- The registry of language servers. A row says what starts (`command`), for
-- which filetypes, what marks the root of a project (`roots`, the nearest
-- folder that holds one of them) and how a person installs it (`install`,
-- shown and never run). The editor installs no server: it uses what the
-- system has.
--
-- `settings` and `options` (the initialization options) are sent as they are.

return {
	lua_ls = {
		command = { "lua-language-server" },
		filetypes = { "lua" },
		roots = { ".luarc.json", ".luarc.jsonc", ".git" },
		install = "brew install lua-language-server",
	},
	ts_ls = {
		command = { "typescript-language-server", "--stdio" },
		filetypes = { "javascript", "javascriptreact", "typescript", "typescriptreact" },
		roots = { "tsconfig.json", "jsconfig.json", "package.json", ".git" },
		install = "npm install -g typescript typescript-language-server",
	},
	jsonls = {
		command = { "vscode-json-language-server", "--stdio" },
		filetypes = { "json", "jsonc" },
		roots = { ".git" },
		options = { provideFormatter = true },
		install = "npm install -g vscode-langservers-extracted",
	},
	yamlls = {
		command = { "yaml-language-server", "--stdio" },
		filetypes = { "yaml" },
		roots = { ".git" },
		settings = { redhat = { telemetry = { enabled = false } } },
		install = "npm install -g yaml-language-server",
	},
	taplo = {
		command = { "taplo", "lsp", "stdio" },
		filetypes = { "toml" },
		roots = { ".taplo.toml", "taplo.toml", ".git" },
		install = "brew install taplo",
	},
	marksman = {
		command = { "marksman", "server" },
		filetypes = { "markdown" },
		roots = { ".marksman.toml", ".git" },
		install = "brew install marksman",
	},
	dockerls = {
		command = { "docker-langserver", "--stdio" },
		filetypes = { "dockerfile" },
		roots = { "Dockerfile", ".git" },
		install = "npm install -g dockerfile-language-server-nodejs",
	},
	rust_analyzer = {
		command = { "rust-analyzer" },
		filetypes = { "rust" },
		roots = { "Cargo.toml", ".git" },
		install = "rustup component add rust-analyzer",
	},
	jedi_language_server = {
		command = { "jedi-language-server" },
		filetypes = { "python" },
		roots = { "pyproject.toml", "setup.py", "requirements.txt", ".git" },
		install = "pipx install jedi-language-server",
	},
}
