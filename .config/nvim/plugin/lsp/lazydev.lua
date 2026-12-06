local u = require'utils'

-- Feed lua_ls the Neovim API types (vim, vim.api, vim.fn, ...) via
-- lazydev's workspace/configuration interception, so no hand-rolled
-- .luarc/vim.g settings are needed.
u.pack 'folke/lazydev.nvim'
u.pack 'Bilal2453/luvit-meta' -- vim.uv typings, activated on first `vim.uv`

-- luvit-meta is an opt plugin; point lazydev at its library dir directly.
local luvit_meta = vim.fn.globpath(
  vim.fn.stdpath 'data',
  'site/pack/*/opt/luvit-meta/library',
  false,
  true
)[1]

require('lazydev').setup {
  library = luvit_meta and { { path = luvit_meta, words = { 'vim%.uv' } } } or nil,
}