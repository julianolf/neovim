local api = vim.api
local fn = vim.fn
local uv = vim.uv
local nvim_on = require('vim._core.util').nvim_on

local M = {}

local skip_names = { 'string', 'character', 'singlequote', 'escape', 'symbol', 'comment' }

local ns = api.nvim_create_namespace('nvim.matchparen')

--- Highlighted pairs per window: the buffer they belong to, and the 0-based
--- position and byte length of each item.
--- @type table<integer, { buf: integer, pos: [integer, integer, integer][] }>
local shown = {}

--- Draws the highlights of the window being redrawn.
---@param win integer
---@param buf integer
local function on_win(_, win, buf)
  local s = shown[win]
  if s and s.buf == buf then
    for _, p in ipairs(s.pos) do
      api.nvim_buf_set_extmark(buf, ns, p[1], p[2], {
        end_col = p[2] + p[3],
        hl_group = 'MatchParen',
        ephemeral = true,
        strict = false,
      })
    end
  end
  return false
end

--- Replaces the highlights of {win} and redraws the lines they cover.
---@param win integer
---@param new? { buf: integer, pos: [integer, integer, integer][] }
local function show(win, new)
  local old = shown[win]
  shown[win] = new
  for _, s in pairs({ old, new }) do
    if api.nvim_buf_is_valid(s.buf) then
      for _, p in ipairs(s.pos) do
        api.nvim__redraw({ buf = s.buf, range = { p[1], p[1] + 1 }, flush = false })
      end
    end
  end
end

--- Finds the pair of the {near} text at {row}, {col} (1-based byte): the next
--- {far} forward or backward, ignoring nested pairs and the positions where
--- {skip} is true, and giving up past {stopline} or after {timeout} msec.
---@param buf integer
---@param row integer
---@param col integer
---@param near string
---@param far string
---@param backward boolean
---@param stopline integer
---@param timeout integer
---@param skip fun(row: integer, col: integer): boolean
---@return integer? row
---@return integer? col
local function find_pair(buf, row, col, near, far, backward, stopline, timeout, skip)
  local deadline = timeout > 0 and uv.hrtime() + timeout * 1e6 or nil
  local depth = 0
  for lnum = row, stopline, backward and -1 or 1 do
    local line = api.nvim_buf_get_lines(buf, lnum - 1, lnum, false)[1] or ''
    local hits = {} ---@type [integer, boolean][] column, whether it is {near}
    for _, tok in ipairs({ near, far }) do
      local init = 1
      while true do
        local s = line:find(tok, init, true)
        if not s then
          break
        end
        if lnum ~= row or (backward and s < col) or (not backward and s >= col + #near) then
          hits[#hits + 1] = { s, tok == near }
        end
        init = s + 1
      end
    end
    table.sort(hits, function(a, b)
      if backward then
        return a[1] > b[1]
      end
      return a[1] < b[1]
    end)
    for _, hit in ipairs(hits) do
      if deadline and uv.hrtime() > deadline then
        return
      end
      if not skip(lnum, hit[1]) then
        if hit[2] then
          depth = depth + 1
        elseif depth == 0 then
          return lnum, hit[1]
        else
          depth = depth - 1
        end
      end
    end
  end
end

---@param text string
---@param byte_col integer
---@return string
local function char_at(text, byte_col)
  if byte_col > #text then
    return ''
  end
  return text:sub(byte_col, byte_col + vim.str_utf_end(text, byte_col))
end

---@param text string
---@param byte_col integer
---@return string
local function char_before(text, byte_col)
  local end_col = math.min(byte_col - 1, #text)
  if end_col < 1 then
    return ''
  end
  return text:sub(end_col + vim.str_utf_start(text, end_col), end_col)
end

function M.enable()
  vim.g.loaded_matchparen = 1

  if vim.g.matchparen_timeout == nil then
    vim.g.matchparen_timeout = 300
  end
  if vim.g.matchparen_insert_timeout == nil then
    vim.g.matchparen_insert_timeout = 60
  end
  if vim.g.matchparen_disable_cursor_hl == nil then
    vim.g.matchparen_disable_cursor_hl = 0
  end

  local group = api.nvim_create_augroup('matchparen', { clear = true })
  api.nvim_set_decoration_provider(ns, { on_win = on_win })

  -- Replace all matchparen autocommands
  nvim_on(
    { 'CursorMoved', 'CursorMovedI', 'WinEnter', 'WinScrolled', 'TextChanged', 'TextChangedI' },
    group,
    function()
      M.highlight_matching_pair()
    end
  )
  nvim_on('BufWinEnter', group, function()
    nvim_on('SafeState', group, { once = true }, function()
      M.highlight_matching_pair()
    end)
  end)
  nvim_on({ 'WinLeave', 'BufLeave', 'TextChangedP' }, group, function()
    M.remove_matches()
  end)
  nvim_on('WinClosed', group, function(ev)
    shown[tonumber(ev.match)] = nil
  end)

  -- Define commands that will disable and enable the plugin.
  api.nvim_create_user_command('DoMatchParen', function()
    M.do_matchparen()
  end, { force = true })
  api.nvim_create_user_command('NoMatchParen', function()
    M.no_matchparen()
  end, { force = true })
end

--- The function that is invoked (very often) to highlight the pair of the
--- character under the cursor.
---@param win? integer
function M.highlight_matching_pair(win)
  win = win or api.nvim_get_current_win()
  local buf = api.nvim_win_get_buf(win)

  -- Remove any previous match.
  M.remove_matches(win)

  -- Avoid that we remove the popup menu.
  if api.nvim_get_complete_info({ 'pum_visible' }).pum_visible then
    return
  end

  -- Get the character under the cursor and check if it's in 'matchpairs'.
  local cursor = api.nvim_win_get_cursor(win)
  local c_lnum = cursor[1]
  local c_col = cursor[2] + 1
  local mode = api.nvim_get_mode().mode
  local insert = mode == 'i' or mode == 'R'

  local text = api.nvim_buf_get_lines(buf, c_lnum - 1, c_lnum, false)[1] or ''
  -- Cursor columns are byte indexes,
  -- while 'matchpairs' entries may be multibyte characters.
  -- Use UTF-8 boundaries to extract the whole character around the byte column.
  local c = char_at(text, c_col)
  ---@type string[]
  local plist = vim.split(vim.bo[buf].matchpairs, '[:,]', { trimempty = true })
  ---@type integer?
  local i = vim.iter(ipairs(plist)):find(function(_, item)
    return item == c
  end)
  if i == nil then
    -- not found, in Insert mode try character before the cursor
    if c_col > 1 and insert then
      c = char_before(text, c_col)
      c_col = c_col - #c
      i = vim.iter(ipairs(plist)):find(function(_, item)
        return item == c
      end)
    end
    if i == nil then
      -- not found, nothing to do
      return
    end
  end

  local backward = i % 2 == 0
  local c2 = assert(plist[backward and i - 1 or i + 1])

  local skip ---@type fun(row: integer, col: integer): boolean
  if vim.g.syntax_on == nil then
    skip = function()
      return false
    end
  elseif vim.b[buf].ts_highlight ~= nil and vim.bo[buf].syntax ~= 'on' then
    skip = function(row, col)
      for _, capture in ipairs(vim.treesitter.get_captures(buf, { row - 1, col - 1 })) do
        for _, skip_name in ipairs(skip_names) do
          if capture.capture:find(skip_name, 1, true) ~= nil then
            return true
          end
        end
      end
      return false
    end
  else
    ---@param row integer
    ---@param col integer
    ---@return string[]
    local function syn_names(row, col)
      return api.nvim_win_call(win, function()
        return vim.tbl_map(function(id)
          return fn.synIDattr(id, 'name'):lower()
        end, fn.synstack(row, col))
      end)
    end
    -- do not attempt to match when the syntax item where the cursor is
    -- indicates there does not exist a matching parenthesis, e.g. for shells
    -- case statement: "case $var in foobar)"
    --
    -- add the check behind a filetype check, so it only needs to be
    -- evaluated for certain filetypes
    if vim.bo[buf].filetype == 'sh' then
      for _, name in ipairs(syn_names(c_lnum, c_col)) do
        if name:find('shsnglcase') ~= nil then
          return
        end
      end
    end
    -- Skip pairs in certain syntax types (string, comment, etc.).
    -- We match "escape" for special items, such as lispEscapeSpecial, and
    -- match "symbol" for lispBarSymbol.
    skip = function(row, col)
      for _, name in ipairs(syn_names(row, col)) do
        for _, skip_name in ipairs(skip_names) do
          if name:find(skip_name, 1, true) ~= nil then
            return true
          end
        end
      end
      return false
    end
    -- If the cursor is in one of the syntax types, then we want to find the
    -- pair within those syntax types (i.e., not skip).  Otherwise, the cursor
    -- is outside of the syntax types and we skip any pair inside them.
    if skip(c_lnum, c_col) then
      skip = function()
        return false
      end
    end
  end

  -- Limit the search to lines visible in the window.
  local info = api.nvim_win_get_info(win)

  -- Limit the search time to 300 msec to avoid a hang on very long lines.
  local timeout ---@type integer
  if insert then
    timeout = vim.b[buf].matchparen_insert_timeout or vim.g.matchparen_insert_timeout
  else
    timeout = vim.b[buf].matchparen_timeout or vim.g.matchparen_timeout
  end

  local m_lnum, m_col = find_pair(
    buf,
    c_lnum,
    c_col,
    c,
    c2,
    backward,
    backward and info.topline or info.botline,
    timeout,
    skip
  )

  -- If a match is found setup match highlighting.
  if m_lnum and m_col then
    local pos = { { m_lnum - 1, m_col - 1, #c2 } } ---@type [integer, integer, integer][]
    if tonumber(vim.g.matchparen_disable_cursor_hl) == 0 then
      table.insert(pos, 1, { c_lnum - 1, c_col - 1, #c })
    end
    show(win, { buf = buf, pos = pos })
  end
end

--- Removes the highlights of {win}.
---@param win? integer
function M.remove_matches(win)
  win = win or api.nvim_get_current_win()
  if shown[win] then
    show(win, nil)
  end
end

---@param tab? integer
function M.no_matchparen(tab)
  tab = tab or api.nvim_get_current_tabpage()
  for _, win in ipairs(api.nvim_tabpage_list_wins(tab)) do
    M.remove_matches(win)
  end
  vim.g.loaded_matchparen = nil
  pcall(api.nvim_clear_autocmds, { group = 'matchparen' })
end

---@param tab? integer
function M.do_matchparen(tab)
  if vim.g.loaded_matchparen == nil then
    M.enable()
  end
  tab = tab or api.nvim_get_current_tabpage()
  for _, win in ipairs(api.nvim_tabpage_list_wins(tab)) do
    M.highlight_matching_pair(win)
  end
end

return M
