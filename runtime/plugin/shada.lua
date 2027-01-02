if vim.g.loaded_shada_plugin then
  return
end
vim.g.loaded_shada_plugin = 1

local augroup = vim.api.nvim_create_augroup('nvim.shada', {})

local shada = require('nvim.shada')

---Ensures that pattern and augroup are set correctly.
---@param event vim.api.keyset.events|vim.api.keyset.events[]
---@param opts vim.api.keyset.create_autocmd
---@param fn fun(args: vim.api.keyset.create_autocmd.callback_args): boolean?
local function def_autocmd(event, opts, fn)
  opts = opts or {}
  opts.group = augroup
  opts.pattern = { '*.shada', '*.shada.tmp.[a-z]' }
  opts.callback = function(ev)
    if ev.data and (ev.data.cmdarg or '') ~= '' then
      error('++opt not supported')
    end
    fn(ev)
  end
  vim.api.nvim_create_autocmd(event, opts)
end

---Read shada strings from file.
---@param file string Filename
---@return string[] # lines from shada file
local function read_strings(file)
  local f = assert(io.open(file, 'rb'))
  local data = f:read('*a')
  f:close()
  return shada.get_strings(data)
end

---Write shada data to file.
---@param file string Filename
---@param lines string[] Listing to convert
---@param mode 'wb'|'ab'
---@return boolean # Whether it was written.
local function write_strings(file, lines, mode)
  local data = shada.get_binstrings(lines)
  local f = io.open(file, mode)
  if not f then
    return false
  end
  local ok = f:write(data) ~= nil
  f:close()
  return ok
end

def_autocmd('BufReadCmd', {}, function(ev)
  local lines = read_strings(ev.file)
  vim.api.nvim_buf_set_lines(ev.buf, 0, -1, false, lines)
  vim.bo[ev.buf].filetype = 'shada'
end)

def_autocmd('FileReadCmd', {}, function(ev)
  local lines = read_strings(ev.file)
  local lnum = vim.api.nvim_buf_get_mark(0, '[')[1]
  vim.api.nvim_buf_set_lines(ev.buf, lnum, lnum, true, lines)
end)

def_autocmd('BufWriteCmd', {}, function(ev)
  local buflines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
  if write_strings(ev.file, buflines, 'wb') then
    -- To check that we are not saving into a different file, we must compare ev.match (always an
    -- absolute path), and not ev.file (can be relative), against nvim_buf_get_name() (always
    -- returns an absolute path).
    if ev.match == vim.api.nvim_buf_get_name(ev.buf) or vim.o.cpoptions:find('%+') then
      vim.bo[ev.buf].modified = false
    end
  end
end)

def_autocmd({ 'FileWriteCmd', 'FileAppendCmd' }, {}, function(ev)
  local from, to = vim.api.nvim_buf_get_mark(0, '[')[1], vim.api.nvim_buf_get_mark(0, ']')[1]
  if from > to then
    from, to = to, from
  end
  write_strings(
    ev.file,
    vim.api.nvim_buf_get_lines(0, from - 1, to, true),
    ev.event == 'FileAppendCmd' and 'ab' or 'wb'
  )
end)

def_autocmd('SourceCmd', {}, function(ev)
  vim.cmd.rshada(vim.api.nvim_fnameescape(ev.file))
end)
