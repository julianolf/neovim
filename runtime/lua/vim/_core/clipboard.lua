-- Clipboard provider: the "+" and "*" registers use a clipboard tool (|clipboard-tool|) or the
-- user's |g:clipboard|. Called by the editor core (clipboard.c, terminal.c).

local M = {}

--- A command, or a function: copy(lines, regtype), paste() -> lines or [lines, regtype].
--- @alias vim._core.clipboard.Cmd string[]|function

--- @type table<string, vim._core.clipboard.Cmd?>
local copy = {}
--- @type table<string, vim._core.clipboard.Cmd?>
local paste = {}
local cache_enabled = true
local err = ''

--- @class (private) vim._core.clipboard.Selection
--- @field owner? vim.SystemObj Copy process (xclip, xsel) that owns the selection.
--- @field exited? boolean The copy process has exited.
--- @field data? [string[], string] Last copied [lines, regtype].

--- When caching is enabled, the copy process that keeps ownership of the selection, so we know
--- how long the cached data is valid.
--- @type table<string, vim._core.clipboard.Selection>
local selections = { ['*'] = {}, ['+'] = {} }

local did_error_try_cmd = false
local busy = false

--- Joins lines like |writefile()|: with NL, NL in a line is written as NUL.
--- @param lines string[]
local function join_lines(lines)
  return table.concat(
    vim.tbl_map(
      --- @param l string
      function(l)
        return (l:gsub('\n', '\0'))
      end,
      lines
    ),
    '\n'
  )
end

--- Like |systemlist()|: "input" lines are joined with join_lines(), the output is split at NL
--- (NUL in a line is read as NL) and keeps a trailing empty line.
--- @param cmd string[]
--- @param input? string[]
--- @return string[]|integer # Lines, or 0 on error.
local function try_cmd(cmd, input)
  local stdin = input and join_lines(input) or ''
  local ok, res = pcall(function()
    return vim.system(cmd, { stdin = stdin, text = false }):wait()
  end)
  if not ok or res.code ~= 0 then
    if not did_error_try_cmd then
      local out = ok and ((res.stdout or '') .. (res.stderr or '')) or tostring(res)
      local first = vim.split(out, '\n')[1] or ''
      vim.notify(
        'clipboard: error: ' .. (first ~= '' and first or tostring(ok and res.code or 1)),
        vim.log.levels.WARN
      )
      did_error_try_cmd = true
    end
    return 0
  end
  if res.stdout == '' then
    return {}
  end
  return vim.tbl_map(
    --- @param l string
    function(l)
      return (l:gsub('%z', '\n'))
    end,
    vim.split(res.stdout or '', '\n', { plain = true })
  )
end

--- @param cmd string|string[]|function|nil
--- @return vim._core.clipboard.Cmd?
local function split_cmd(cmd)
  if type(cmd) == 'string' then
    return vim.split(cmd, ' ', { trimempty = true })
  end
  return cmd
end

local function both(c, p)
  copy['+'], copy['*'] = c, c
  paste['+'], paste['*'] = p, p
end

--- @type table<string, fun(): string>
local tools = {
  osc52 = function()
    local osc52 = require('vim.ui.clipboard.osc52')
    copy['+'], copy['*'] = osc52.copy('+'), osc52.copy('*')
    paste['+'], paste['*'] = osc52.paste('+'), osc52.paste('*')
    return 'OSC 52'
  end,
  pbcopy = function()
    both(
      { 'env', '-u', 'LC_ALL', 'LC_CTYPE=UTF-8', 'pbcopy' },
      { 'env', '-u', 'LC_ALL', 'LC_CTYPE=UTF-8', 'pbpaste' }
    )
    cache_enabled = false
    return 'pbcopy'
  end,
  ['wl-copy'] = function()
    copy['+'] = { 'wl-copy', '--type', 'text/plain' }
    paste['+'] = { 'wl-paste', '--no-newline' }
    copy['*'] = { 'wl-copy', '--primary', '--type', 'text/plain' }
    paste['*'] = { 'wl-paste', '--no-newline', '--primary' }
    return 'wl-copy'
  end,
  wayclip = function()
    copy['+'], paste['+'] = { 'waycopy' }, { 'waypaste' }
    copy['*'], paste['*'] = { 'waycopy', '-p' }, { 'waypaste', '-p' }
    return 'wayclip'
  end,
  xsel = function()
    copy['+'], paste['+'] = { 'xsel', '--nodetach', '-i', '-b' }, { 'xsel', '-o', '-b' }
    copy['*'], paste['*'] = { 'xsel', '--nodetach', '-i', '-p' }, { 'xsel', '-o', '-p' }
    return 'xsel'
  end,
  xclip = function()
    copy['+'] = { 'xclip', '-quiet', '-i', '-selection', 'clipboard' }
    paste['+'] = { 'xclip', '-o', '-selection', 'clipboard' }
    copy['*'] = { 'xclip', '-quiet', '-i', '-selection', 'primary' }
    paste['*'] = { 'xclip', '-o', '-selection', 'primary' }
    return 'xclip'
  end,
  lemonade = function()
    both({ 'lemonade', 'copy' }, { 'lemonade', 'paste' })
    return 'lemonade'
  end,
  doitclient = function()
    both({ 'doitclient', 'wclip' }, { 'doitclient', 'wclip', '-r' })
    return 'doitclient'
  end,
  win32yank = function()
    local exe = 'win32yank.exe'
    if
      assert(vim.uv.os_uname()).release:lower():find('microsoft') ~= nil
      and (vim.uv.fs_lstat(vim.api.nvim_exepath(exe)) or {}).type == 'link'
    then
      exe = assert(vim.uv.fs_realpath(vim.api.nvim_exepath(exe)))
    end
    both({ exe, '-i', '--crlf' }, { exe, '-o', '--lf' })
    return 'win32yank'
  end,
  tmux = function()
    local v = vim.version.parse(vim.system({ 'tmux', '-V' }, { text = true }):wait().stdout or '')
    if v and not vim.version.lt(v, { 3, 2, 0 }) then
      copy['+'] = { 'tmux', 'load-buffer', '-w', '-' }
    else
      copy['+'] = { 'tmux', 'load-buffer', '-' }
    end
    paste['+'] = { 'sh', '-c', 'tmux refresh-client -l && sleep 0.05 && tmux save-buffer -' }
    copy['*'], paste['*'] = copy['+'], paste['+']
    return 'tmux'
  end,
}

local function executable(name)
  return vim.api.nvim_exepath(name) ~= ''
end

--- Picks the clipboard tool: |g:clipboard|, else the first available |clipboard-tool|.
--- @return string name Tool name, or empty if none (see error()).
function M.detect()
  copy, paste, cache_enabled, err = {}, {}, true, ''
  local user = vim.g.clipboard
  -- g:clipboard=false explicitly opts in to the builtin tools below.
  if user ~= nil and user ~= false then
    if type(user) == 'string' and tools[user] then
      return tools[user]()
    end
    if type(user) ~= 'table' or type(user.copy) ~= 'table' or type(user.paste) ~= 'table' then
      err = 'clipboard: invalid g:clipboard'
      return ''
    end
    copy['+'], copy['*'] = split_cmd(user.copy['+']), split_cmd(user.copy['*'])
    paste['+'], paste['*'] = split_cmd(user.paste['+']), split_cmd(user.paste['*'])
    for _, v in pairs({ copy['+'], copy['*'], paste['+'], paste['*'] }) do
      -- A Vimscript function arrives as v:null: it can't be called from here.
      if v == vim.NIL then
        copy, paste = {}, {}
        err = 'clipboard: g:clipboard functions must be Lua functions'
        return ''
      end
    end
    cache_enabled = user.cache_enabled == true or user.cache_enabled == 1
    return user.name or 'g:clipboard'
  end

  local env = vim.env
  if assert(vim.uv.os_uname()).sysname == 'Darwin' then
    return tools.pbcopy()
  elseif env.WAYLAND_DISPLAY and executable('wl-copy') and executable('wl-paste') then
    return tools['wl-copy']()
  elseif env.WAYLAND_DISPLAY and executable('waycopy') and executable('waypaste') then
    return tools.wayclip()
  elseif
    env.DISPLAY
    and executable('xsel')
    and vim.system({ 'xsel', '-o', '-b' }):wait().code == 0
  then
    return tools.xsel()
  elseif env.DISPLAY and executable('xclip') then
    return tools.xclip()
  elseif executable('lemonade') then
    return tools.lemonade()
  elseif executable('doitclient') then
    return tools.doitclient()
  elseif executable('win32yank.exe') then
    return tools.win32yank()
  elseif env.TMUX and executable('tmux') then
    return tools.tmux()
  elseif (vim.g.termfeatures or {}).osc52 and vim.o.clipboard == '' then
    -- Don't use OSC 52 when 'clipboard' is set: it can be slow and cause many user prompts.
    -- Users can opt in to it by setting g:clipboard.
    return tools.osc52()
  end

  err = 'clipboard: No clipboard tool. :help clipboard'
  return ''
end

--- Error from the last detect(), or empty.
function M.error()
  return err
end

--- Whether the "+" and "*" registers have a clipboard tool. Detects it on first use, and again
--- after |g:loaded_clipboard_provider| is unset. A value other than 2 disables the clipboard.
function M.available()
  local loaded = vim.g.loaded_clipboard_provider
  if loaded == nil then
    vim.g.loaded_clipboard_provider = 0
    loaded = M.detect() ~= '' and 2 or 0
    vim.g.loaded_clipboard_provider = loaded
  end
  return loaded == 2
end

--- @param reg string "+" or "*"
--- @return any # Lines, [lines, regtype], or 0 on error (already shown).
function M.get(reg)
  if busy or not M.available() then -- Must not recurse. #7184
    return 0
  end
  busy = true
  local ok, res = pcall(function()
    local sel = selections[reg]
    if sel.owner then
      return sel.data
    end
    local cmd = paste[reg]
    local data --- @type any
    if vim.is_callable(cmd) then
      data = (cmd --[[@as fun(): any]])()
    else
      data = try_cmd(cmd --[[@as string[] ]])
    end
    if
      vim.o.clipboard:find('unnamed')
      and type(data) == 'table'
      and sel.data
      and vim.deep_equal(sel.data[1], data)
    then
      -- The tool returns the same text we copied: return the cache, it has the regtype.
      return sel.data
    end
    return data
  end)
  busy = false
  if not ok then
    error(res, 0)
  end
  return res
end

--- @param reg string
--- @param lines string[]
--- @param regtype string
local function set(lines, regtype, reg)
  if reg == '"' then
    set(lines, regtype, '+')
    if copy['*'] ~= copy['+'] then
      set(lines, regtype, '*')
    end
    return
  end

  local cmd = copy[reg]
  if not cache_enabled or vim.is_callable(cmd) then
    if vim.is_callable(cmd) then
      (cmd --[[@as function]])(lines, regtype)
    else
      try_cmd(cmd --[[@as string[] ]], lines)
    end
    -- Cache it anyway: get() compares with it to keep the regtype of the yank.
    selections[reg] = { data = { lines, regtype } }
    return
  end

  local prev = selections[reg].owner and selections[reg]
  --- @type vim._core.clipboard.Selection
  local sel = { data = { lines, regtype } }
  selections[reg] = sel
  local argv = cmd --[[@as string[] ]]
  local ok, proc = pcall(vim.system, argv, {
    stdin = join_lines(lines),
    -- xclip does not close stdout when receiving input via stdin.
    stdout = false,
    detach = true,
    cwd = '/',
  }, function(res)
    sel.exited = true
    vim.schedule(function()
      -- This instance might already have launched a new copy process: keep its ownership.
      if sel.owner and selections[reg] == sel then
        sel.owner = nil
      end
      -- Exit code >= 128 means a signal (e.g. 143 on SIGTERM).
      if res.code > 0 and res.code < 128 then
        vim.notify(
          ('clipboard: error invoking %s: %s'):format(argv[1] or '?', vim.trim(res.stderr or '')),
          vim.log.levels.WARN
        )
      end
    end)
  end)
  if ok then
    sel.owner = proc
  else
    vim.notify('clipboard: failed to execute: ' .. table.concat(argv, ' '), vim.log.levels.WARN)
  end

  -- The previous copy process should exit when the new one takes ownership, but kill it to be
  -- sure it doesn't linger.
  if prev then
    vim.defer_fn(function()
      local owner = prev.owner
      if owner and not prev.exited then
        owner:kill('sigterm')
      end
    end, 1000)
  end
end

--- @param lines string[]
--- @param regtype string
--- @param reg string "+", "*" or '"' (both)
function M.set(lines, regtype, reg)
  if busy or not M.available() then -- Must not recurse. #7184
    return
  end
  busy = true
  local ok, res = pcall(set, lines, regtype, reg)
  busy = false
  if not ok then
    error(res, 0)
  end
end

return M
