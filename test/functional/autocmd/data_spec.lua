-- Event data that Lua callbacks get as ev.data, in place of the v: variables of Vimscript.

local t = require('test.testutil')
local n = require('test.functional.testnvim')()

local describe, it, before_each, finally = t.describe, t.it, t.before_each, t.finally

local clear = n.clear
local command = n.command
local eq = t.eq
local exec_lua = n.exec_lua
local feed = n.feed

--- Records ev.data of every "event" autocmd into _G.data.
local function record(event, opts)
  exec_lua(function()
    _G.data = {}
    vim.api.nvim_create_autocmd(
      event,
      vim.tbl_extend('force', opts or {}, {
        callback = function(ev)
          table.insert(_G.data, vim.deepcopy(ev.data))
        end,
      })
    )
  end)
end

local function recorded()
  return exec_lua('return _G.data')
end

describe('autocmd event data', function()
  before_each(clear)

  it('OptionSet', function()
    record('OptionSet', { pattern = 'shiftwidth' })
    command('setlocal shiftwidth=4')
    command('setglobal shiftwidth=6')
    command('set shiftwidth=2')
    eq({
      { command = 'setlocal', new = 4, old = 8, oldlocal = 8, type = 'local' },
      { command = 'setglobal', new = 6, old = 8, oldglobal = 8, type = 'global' },
      { command = 'set', new = 2, old = 4, oldglobal = 6, oldlocal = 4, type = 'global' },
    }, recorded())
  end)

  it('OptionSet does not trigger itself', function()
    exec_lua(function()
      _G.count = 0
      vim.api.nvim_create_autocmd('OptionSet', {
        pattern = 'shiftwidth',
        callback = function()
          _G.count = _G.count + 1
          vim.o.shiftwidth = 3
        end,
      })
    end)
    command('set shiftwidth=4')
    eq(1, exec_lua('return _G.count'))
    eq(3, exec_lua('return vim.o.shiftwidth'))
  end)

  it('file read/write commands get cmdarg and cmdbang', function()
    local file = 'Xtest_data_cmdarg.txt'
    t.write_file(file, 'text\n')
    finally(function()
      os.remove(file)
    end)
    record('BufReadCmd', { pattern = '*.txt' })
    command('edit ++enc=latin1 ++ff=unix ' .. file)
    command('edit! ' .. file)
    eq({
      { cmdarg = ' ++ff=unix ++enc=latin1', cmdbang = false },
      { cmdarg = '', cmdbang = true },
    }, recorded())
  end)

  it('InsertEnter and InsertChange get insertmode', function()
    record('InsertEnter')
    exec_lua(function()
      vim.api.nvim_create_autocmd('InsertChange', {
        callback = function(ev)
          table.insert(_G.data, vim.deepcopy(ev.data))
        end,
      })
    end)
    feed('i<Insert><Esc>R<Esc>')
    eq({
      { char = '', insertmode = 'i' }, -- InsertEnter, with its answer key
      { insertmode = 'r' }, -- InsertChange
      { char = '', insertmode = 'r' },
    }, recorded())
  end)

  it('CompleteDone gets the accepted item', function()
    command('set completeopt=menuone,noselect')
    record('CompleteDone')
    feed('ifoo<CR>fo<C-n><C-n><C-y><Esc>')
    local data = recorded()
    eq(1, #data)
    eq('accept', data[1].reason)
    eq('foo', data[1].completed_item.word)
  end)

  it('VimLeavePre gets exitreason and dying', function()
    local file = 'Xtest_data_vimleave'
    finally(function()
      os.remove(file)
    end)
    exec_lua(function(f)
      vim.api.nvim_create_autocmd('VimLeavePre', {
        callback = function(ev)
          vim.fn.writefile({ vim.json.encode(ev.data) }, f)
        end,
      })
    end, file)
    n.expect_exit(command, 'qall!')
    eq({ dying = 0, exitreason = 'quit' }, vim.json.decode(t.read_file(file)))
  end)
end)
