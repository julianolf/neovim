-- Autocmd callbacks that answer by setting a key of ev.data.

local t = require('test.testutil')
local n = require('test.functional.testnvim')()

local describe, it, before_each, finally = t.describe, t.it, t.before_each, t.finally

local clear = n.clear
local command = n.command
local eq = t.eq
local exec_lua = n.exec_lua
local feed = n.feed
local api = n.api

describe('autocmd answer through ev.data', function()
  before_each(clear)

  it('InsertCharPre: char replaces the typed character', function()
    exec_lua(function()
      vim.api.nvim_create_autocmd('InsertCharPre', {
        callback = function(ev)
          ev.data.char = ev.data.char:upper()
        end,
      })
    end)
    feed('iabc<Esc>')
    eq({ 'ABC' }, api.nvim_buf_get_lines(0, 0, -1, true))
    eq('', api.nvim_get_vvar('char'))
  end)

  it('InsertCharPre: Lua sees and replaces the answer of a Vimscript autocommand', function()
    command([[autocmd InsertCharPre * let v:char = 'x' .. v:char]])
    exec_lua(function()
      vim.api.nvim_create_autocmd('InsertCharPre', {
        callback = function(ev)
          _G.seen = ev.data.char
          ev.data.char = ev.data.char .. '!'
        end,
      })
    end)
    feed('ia<Esc>')
    eq('xa', exec_lua('return _G.seen'))
    eq({ 'xa!' }, api.nvim_buf_get_lines(0, 0, -1, true))
  end)

  it('InsertCharPre: no answer keeps the typed character', function()
    exec_lua(function()
      vim.api.nvim_create_autocmd('InsertCharPre', { callback = function() end })
    end)
    feed('iok<Esc>')
    eq({ 'ok' }, api.nvim_buf_get_lines(0, 0, -1, true))
  end)

  it('InsertEnter: a non-empty char keeps the cursor where the callback moved it', function()
    api.nvim_buf_set_lines(0, 0, -1, true, { 'abc' })
    exec_lua(function()
      vim.api.nvim_create_autocmd('InsertEnter', {
        callback = function(ev)
          vim.api.nvim_win_set_cursor(0, { 1, 2 })
          ev.data.char = ' '
        end,
      })
    end)
    feed('0iX<Esc>')
    eq({ 'abXc' }, api.nvim_buf_get_lines(0, 0, -1, true))
  end)

  it('InsertEnter: without an answer the cursor is restored', function()
    api.nvim_buf_set_lines(0, 0, -1, true, { 'abc' })
    exec_lua(function()
      vim.api.nvim_create_autocmd('InsertEnter', {
        callback = function()
          vim.api.nvim_win_set_cursor(0, { 1, 2 })
        end,
      })
    end)
    feed('0iX<Esc>')
    eq({ 'Xabc' }, api.nvim_buf_get_lines(0, 0, -1, true))
  end)

  it('CmdlineLeave: abort cancels the command line', function()
    exec_lua(function()
      vim.api.nvim_create_autocmd('CmdlineLeave', {
        callback = function(ev)
          _G.data = vim.deepcopy(ev.data)
          ev.data.abort = true
        end,
      })
    end)
    api.nvim_set_var('ran', 0)
    feed(':let g:ran = 1<CR>')
    eq(0, api.nvim_get_var('ran'))
    eq({ abort = false, cmdlevel = 1, cmdtype = ':' }, exec_lua('return _G.data'))
  end)

  it('CmdlineLeave: Lua sees the abort of a Vimscript autocommand as a boolean', function()
    command('autocmd CmdlineLeave * let v:event.abort = 1')
    exec_lua(function()
      vim.api.nvim_create_autocmd('CmdlineLeave', {
        callback = function(ev)
          _G.abort = ev.data.abort
        end,
      })
    end)
    api.nvim_set_var('ran', 0)
    feed(':let g:ran = 1<CR>')
    eq(0, api.nvim_get_var('ran'))
    eq(true, exec_lua('return _G.abort'))
  end)

  it('FileChangedShell: choice reloads the buffer', function()
    local file = 'Xtest_answer_fcs'
    t.write_file(file, 'one\n')
    finally(function()
      os.remove(file)
    end)
    command('set noautoread')
    command('edit ' .. file)
    exec_lua(function()
      vim.api.nvim_create_autocmd('FileChangedShell', {
        callback = function(ev)
          _G.reason = ev.data.reason
          ev.data.choice = 'reload'
        end,
      })
    end)
    t.write_file(file, 'two\n')
    local mtime = os.time() + 10
    vim.uv.fs_utime(file, mtime, mtime)
    command('checktime')
    eq({ 'two' }, api.nvim_buf_get_lines(0, 0, -1, true))
    eq('changed', exec_lua('return _G.reason'))
  end)

  it('SwapExists: swapchoice answers the swap file dialog', function()
    local dir = 'Xtest_answer_swapdir'
    local file = 'Xtest_answer_swap'
    t.mkdir(dir)
    t.write_file(file, 'text\n')
    finally(function()
      n.rmdir(dir)
      os.remove(file)
    end)
    -- Drop the default handler, which answers for swap files of running Nvim processes.
    local init = ('set swapfile directory=%s// | autocmd! nvim.swapfile'):format(dir)
    command(init)
    command('edit ' .. file)
    command('preserve')

    local nvim2 = n.new_session(true)
    n.set_session(nvim2)
    command(init)
    exec_lua(function()
      vim.api.nvim_create_autocmd('SwapExists', {
        callback = function(ev)
          _G.swapname = ev.data.swapname
          _G.swapcommand = ev.data.swapcommand
          ev.data.swapchoice = 'o'
        end,
      })
    end)
    command('edit +1 ' .. file)
    eq(true, api.nvim_get_option_value('readonly', {}))
    t.matches(file, exec_lua('return _G.swapname'))
    eq(':1\r', exec_lua('return _G.swapcommand'))
    nvim2:close()
  end)
end)
