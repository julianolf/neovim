local t = require('test.testutil')
local n = require('test.functional.testnvim')()
local Screen = require('test.functional.ui.screen')

local describe, it, before_each = t.describe, t.it, t.before_each
local clear = n.clear
local command = n.command
local api = n.api
local feed = n.feed
local eq = t.eq

describe('matchparen', function()
  local screen --- @type test.functional.ui.screen

  before_each(function()
    clear { args = { '-u', 'NORC' } }
    screen = Screen.new(20, 5)
    screen:set_default_attr_ids({
      [0] = { bold = true, foreground = 255 },
      [1] = { bold = true },
      [2] = { background = Screen.colors.Cyan1 },
      [3] = { bold = true, reverse = true },
      [4] = { reverse = true },
      [5] = { foreground = Screen.colors.SlateBlue },
      [6] = { foreground = Screen.colors.SlateBlue, background = Screen.colors.Cyan1 },
      [7] = { foreground = Screen.colors.Magenta1 },
    })
  end)

  it('uses correct column after i_<Up>. Vim patch 7.4.1296', function()
    command('set noautoindent nosmartindent nocindent laststatus=0')
    eq(1, api.nvim_get_var('loaded_matchparen'))
    feed('ivoid f_test()<cr>')
    feed('{<cr>')
    feed('}')

    -- critical part: up + cr should result in an empty line in between the
    -- brackets... if the bug is there, the empty line will be before the '{'
    feed('<up>')
    feed('<cr>')

    screen:expect([[
      void f_test()       |
      {                   |
      ^                    |
      }                   |
      {1:-- INSERT --}        |
    ]])
  end)

  it('skips treesitter strings in another window', function()
    api.nvim_buf_set_lines(0, 0, -1, false, { 'print(")")' })
    n.exec_lua(function()
      vim.treesitter.start(0, 'lua')
    end)
    api.nvim_win_set_cursor(0, { 1, 5 })
    local win = api.nvim_get_current_win()
    command('new')
    n.exec_lua(function(target_win)
      require('nvim.matchparen').highlight_matching_pair(target_win)
    end, win)
    screen:expect([[
      ^                    |
      {3:[No Name]           }|
      {5:print}{6:(}{7:")"}{6:)}          |
      {4:[No Name] [+]       }|
                          |
    ]])
  end)

  it('highlights only in the window whose cursor is on the pair', function()
    command('set laststatus=0')
    api.nvim_buf_set_lines(0, 0, -1, false, { '(a)', '[b]' })
    command('split')
    api.nvim_win_set_cursor(0, { 2, 0 })
    screen:expect([[
      (a)                 |
      {2:^[}b{2:]}                 |
      {3:[No Name] [+]       }|
      (a)                 |
                          |
    ]])
    command('wincmd w')
    screen:expect([[
      (a)                 |
      [b]                 |
      {4:[No Name] [+]       }|
      {2:^(}a{2:)}                 |
                          |
    ]])
  end)

  it('finds nested pairs and skips the ones past the visible lines', function()
    api.nvim_buf_set_lines(0, 0, -1, false, { 'f(a(b)', 'c)', '(', '', '', '', ')' })
    api.nvim_win_set_cursor(0, { 2, 1 })
    screen:expect([[
      f{2:(}a(b)              |
      c{2:^)}                  |
      (                   |
                          |*2
    ]])
    api.nvim_win_set_cursor(0, { 3, 0 })
    screen:expect([[
      f(a(b)              |
      c)                  |
      ^(                   |
                          |*2
    ]])
  end)
end)
