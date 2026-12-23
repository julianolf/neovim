local t = require('test.testutil')
local n = require('test.functional.testnvim')()

local describe, it, before_each, after_each = t.describe, t.it, t.before_each, t.after_each

local clear = n.clear
local eq = t.eq
local exec_lua = n.exec_lua
local write_file = t.write_file

describe('tag functions', function()
  local tagfile = 'Xtag_functions_tags'
  local srcfile = 'Xtag_functions.c'

  before_each(function()
    clear()
    write_file(srcfile, 'int main() {}\n')
    write_file(
      tagfile,
      'main\t'
        .. srcfile
        .. '\t/^int main/;"\tf\tsignature:()\tline:1\n'
        .. 'other\t'
        .. srcfile
        .. '\t1;"\tv\n'
    )
    n.command('set tags=' .. tagfile)
  end)

  after_each(function()
    os.remove(tagfile)
    os.remove(srcfile)
  end)

  it('taglist() returns every field, including extra ones', function()
    local tags = exec_lua(function()
      local res = vim.fn.taglist('main')
      res[1].filename = vim.fs.basename(res[1].filename)
      return res
    end)
    eq({
      {
        name = 'main',
        filename = srcfile,
        cmd = '/^int main/',
        kind = 'f',
        signature = '()',
        line = '1',
        static = 0,
      },
    }, tags)
  end)

  it('taglist() uses the tagfunc result', function()
    local tags = exec_lua(function()
      _G.tagfunc = function()
        return { { name = 'fromlua', filename = 'f.c', cmd = '1', kind = 'f', extra = 'yes' } }
      end
      vim.bo.tagfunc = 'v:lua.tagfunc'
      local res = vim.fn.taglist('fromlua')
      res[1].filename = vim.fs.basename(res[1].filename)
      return res
    end)
    eq({
      { name = 'fromlua', filename = 'f.c', cmd = '1', kind = 'f', extra = 'yes', static = 0 },
    }, tags)
  end)

  it('settagstack() and gettagstack() round-trip', function()
    local stack = exec_lua(function()
      vim.fn.settagstack(0, {
        items = { { tagname = 'main', from = { 0, 1, 1, 0 }, matchnr = 1, user_data = 'u' } },
      }, 'r')
      local res = vim.fn.gettagstack()
      res.items[1].from[1] = res.items[1].from[1] == vim.api.nvim_get_current_buf() and 0 or -1
      return res
    end)
    eq({
      length = 1,
      curidx = 2,
      items = {
        { tagname = 'main', matchnr = 1, bufnr = 0, user_data = 'u', from = { 0, 1, 1, 0 } },
      },
    }, stack)
  end)

  it(':ltag fills the location list', function()
    n.command('ltag main')
    eq(
      { text = 'main', lnum = 0, pattern = '^\\Vint main' },
      exec_lua(function()
        local item = vim.fn.getloclist(0)[1]
        return { text = item.text, lnum = item.lnum, pattern = item.pattern }
      end)
    )
  end)
end)
