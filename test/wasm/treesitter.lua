-- Checks that the tree-sitter parsers bundled into nvim.wasm can be loaded and used.
--
-- Usage: node test/wasm/basic.js build-wasm/nvim.js test/wasm/treesitter.lua

for _, lang in ipairs({
  'c',
  'diff',
  'lua',
  'markdown',
  'markdown_inline',
  'query',
  'vim',
  'vimdoc',
}) do
  assert(vim.treesitter.language.add(lang), 'cannot load parser: ' .. lang)
end

local ok, err = vim.treesitter.language.add('nonexistent')
assert(ok == nil and err == 'No parser for language "nonexistent"', err)

local buf = vim.api.nvim_create_buf(true, false)
vim.api.nvim_buf_set_lines(buf, 0, -1, false, { 'local x = 1', 'print(x)' })
local root = vim.treesitter.get_parser(buf, 'lua'):parse()[1]:root()
assert(root:type() == 'chunk' and root:named_child_count() == 2, 'unexpected lua tree')
assert(vim.treesitter.query.get('lua', 'highlights'), 'no lua highlights query')

vim.api.nvim_set_current_buf(buf)
vim.treesitter.start(buf, 'lua')
assert(vim.treesitter.highlighter.active[buf], 'highlighter not active')

-- help files are highlighted with the vimdoc parser
vim.cmd('filetype plugin on | help nvim_buf_set_lines')
assert(vim.treesitter.highlighter.active[vim.api.nvim_get_current_buf()], ':help not highlighted')

print('ok')
