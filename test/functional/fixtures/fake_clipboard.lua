-- Fake clipboard provider: replaces vim._core.clipboard, like a clipboard tool that keeps
-- the [lines, regtype] it was given (or only the lines, if g:cliplossy is set).
-- Load with: clear('--cmd', 'luafile test/functional/fixtures/fake_clipboard.lua')

vim.g.test_clip = { ['+'] = { '' }, ['*'] = { '' } }
vim.g.cliplossy = 0
vim.g.cliperror = 0
-- Count how many times the clipboard was invoked.
vim.g.clip_called_get = 0
vim.g.clip_called_set = 0

local M = {}

function M.available()
  return true
end

function M.detect()
  return 'fake'
end

function M.error()
  return ''
end

function M.get(reg)
  vim.g.clip_called_get = vim.g.clip_called_get + 1
  if vim.g.cliperror ~= 0 then
    return 0
  end
  local clip = vim.g.test_clip[reg]
  if vim.g.cliplossy ~= 0 then
    -- Behave like a pure text clipboard.
    return clip[1]
  end
  -- Behave like a clipboard that keeps the regtype.
  return clip
end

function M.set(lines, regtype, reg)
  vim.g.clip_called_set = vim.g.clip_called_set + 1
  if reg == '"' then
    M.set(lines, regtype, '+')
    M.set(lines, regtype, '*')
    return
  end
  local clip = vim.g.test_clip
  clip[reg] = { lines, regtype }
  vim.g.test_clip = clip
end

package.loaded['vim._core.clipboard'] = M
vim.g.loaded_clipboard_provider = 2
