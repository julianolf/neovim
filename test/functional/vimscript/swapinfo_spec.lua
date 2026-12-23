local t = require('test.testutil')
local n = require('test.functional.testnvim')()

local describe, it, before_each, after_each = t.describe, t.it, t.before_each, t.after_each

local clear = n.clear
local eq = t.eq
local exec_lua = n.exec_lua

describe('swapinfo()', function()
  local swapdir = 'Xswapinfo_dir'

  before_each(function()
    clear()
    t.mkdir(swapdir)
  end)

  after_each(function()
    n.rmdir(swapdir)
  end)

  it('reports the swap file fields', function()
    local info = exec_lua(function(dir)
      vim.o.directory = dir .. '//'
      vim.o.swapfile = true -- after 'directory', see :help 'swapfile'
      vim.cmd('edit Xswapinfo_file')
      vim.api.nvim_buf_set_lines(0, 0, -1, true, { 'changed' })
      vim.cmd('preserve')
      local res = vim.fn.swapinfo(vim.fn.swapname('%'))
      return {
        keys = vim.fn.sort(vim.tbl_keys(res)),
        fname = vim.fs.basename(res.fname),
        pid = res.pid == vim.fn.getpid(),
        dirty = res.dirty,
        user = res.user ~= '',
        version = res.version:match('^VIM') ~= nil or res.version:match('^NVIM') ~= nil,
      }
    end, swapdir)
    eq({
      keys = { 'dirty', 'fname', 'host', 'inode', 'mtime', 'pid', 'user', 'version' },
      fname = 'Xswapinfo_file',
      pid = true,
      dirty = 1,
      user = true,
      version = true,
    }, info)
  end)

  it('reports errors', function()
    eq({ error = 'Cannot open file' }, n.fn.swapinfo('Xswapinfo_missing'))
    t.write_file(swapdir .. '/notswap', 'hello')
    eq({ error = 'Cannot read file' }, n.fn.swapinfo(swapdir .. '/notswap'))
  end)
end)
