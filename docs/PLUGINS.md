# Plugins and tools

The editor has **no plugins**. This guide says what does the work instead, which
tools of the system it uses, how to add a plugin of your own, and what version 1
had.

## Why none

Version 1 loaded 40 plugins and took about 200 ms longer than bare Neovim to
start ([the numbers](PERFORMANCE.md#the-frozen-v1-numbers)). Neovim 0.12 has the
pieces most of them were for: a language server client with completion, snippets,
a tree-sitter highlighter, comments, a diff and asynchronous processes. What was
missing is Lua in `lua/dwpvim/`. There is nothing to install, pin or update at
start, and the code that runs is the code of the release tag.

## Tools of the system

Only git is needed, and only for the git features. `:checkhealth dwpvim` shows
which of these you have.

| Tool | Used for | Without it |
|---|---|---|
| `git` | marks, signs, review, history | no git feature; the rest works |
| `rg` (ripgrep) | listing files and searching text | a built-in walk and reader: the same results, slower |
| `fd` (or `fdfind`) | listing files when `rg` is missing | the built-in walk |
| a language server | completion, navigation, diagnostics | no language features for that language |

The servers the editor knows are in `lua/dwpvim/lsp/servers.lua`: lua_ls, ts_ls,
jsonls, yamlls, taplo, marksman, dockerls, rust_analyzer and
jedi_language_server. A server starts only for its filetypes and only when its
command exists. `:DwpLsp` lists them with the install command of each;
`install.sh --lsp` asks the package manager for the ones it has.

Highlighting uses the tree-sitter parsers that Neovim bundles (C, Lua, Markdown,
Vim script, queries) and its syntax files for every other language.

## Adding a plugin of your own

This repository ships no mechanism for it, on purpose: `lua/dwpvim/options.lua`
sets the package path to the one of Neovim, so nothing under `site/pack` starts by
itself. Neovim can still load one that you choose. In a fork, at the end of
`init.lua`:

```lua
vim.opt.packpath:append(vim.fn.stdpath("data") .. "/site")
vim.cmd.packadd("the-plugin")
```

with the plugin cloned to `pack/<any>/opt/the-plugin` under that `site` folder.
The boot smoke fails in such a fork, as it should: it proves that no plugin is
loaded. A plugin does not enter this repository; a feature that serves the
[product focus](PRODUCT_SPEC.md#product-focus) is written here.

## What version 1 had

| Version 1 | Here now |
|---|---|
| pckr and its lock file | nothing to manage |
| nvim-tree, nvim-web-devicons | `explorer`; text marks, no icon font |
| telescope, plenary | `picker`, `find`, `recent` |
| vim-fugitive, vim-signify, diffview | `git/*` |
| nvim-lspconfig, mason, mason-lspconfig | `lsp`, with the servers of the system |
| nvim-cmp and its sources, LuaSnip, lspkind | the completion and snippets of Neovim |
| nvim-treesitter, vim-polyglot | the highlighter and syntax files of Neovim |
| lualine, bufferline, alpha-nvim | `statusline`, `tabline`, `start` |
| nerdcommenter, editorconfig-vim | the comment toggle and `.editorconfig` support of Neovim |
| formatter.nvim | `SPC =`, through the language server |
| render-markdown, markdown-preview, bracey | gone: not part of the focus |
| indent guides, surround, repeat, auto-pairs, multiple cursors, easymotion, auto-save, color tools, tmux navigation | gone: not part of the focus |
| the plan sidebar, reader and lanes view | deferred ([why](PRODUCT_SPEC.md#deferred-the-plan-surfaces)) |
