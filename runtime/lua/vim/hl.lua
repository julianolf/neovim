local api = vim.api

local M = {}

--- Table with default priorities used for highlighting:
--- - `syntax`: `50`, used for standard syntax highlighting
--- - `treesitter`: `100`, used for treesitter-based highlighting
--- - `semantic_tokens`: `125`, used for LSP semantic token highlighting
--- - `diagnostics`: `150`, used for code analysis such as diagnostics
--- - `user`: `200`, used for user-triggered highlights such as LSP document
---   symbols or `hl_op` autocommands
M.priorities = {
  syntax = 50,
  treesitter = 100,
  semantic_tokens = 125,
  diagnostics = 150,
  user = 200,
}

--- @class vim.hl.range.Opts
--- @inlinedoc
---
--- Type of range. See [getregtype()]
--- (default: `'v'` i.e. charwise)
--- @field regtype? string
---
--- Indicates whether the range is end-inclusive
--- (default: `false`)
--- @field inclusive? boolean
---
--- Highlight priority
--- (default: `vim.hl.priorities.user`)
--- @field priority? integer
---
--- Time in ms before highlight is cleared
--- (default: -1 no timeout)
--- @field timeout? integer

--- Apply highlight group to range of text.
---
---@param buf integer Buffer number to apply highlighting to
---@param ns integer Namespace to add highlight to
---@param hlgroup integer|integer[]|string|string[] Highlight group used for the text range.
--- See the `hl_group` option in |nvim_buf_set_extmark()|.
---@param start [integer,integer]|string Start of region as a (line, column) tuple, a mark name
--- like `"'["`, `"."` (cursor) or `"v"` (start of the Visual area)
---@param finish [integer,integer]|string End of region, like {start}
---@param opts? vim.hl.range.Opts
--- @return uv.uv_timer_t? range_timer A timer which manages how much time the
--- highlight has left
--- @return fun()? range_clear A function which allows clearing the highlight manually.
--- nil is returned if timeout is not specified
function M.range(buf, ns, hlgroup, start, finish, opts)
  -- Resolve buf=0 so the deferred `range_hl_clear` works correctly even after buffer-switch.
  buf = vim._resolve_bufnr(buf)
  opts = opts or {}
  local regtype = opts.regtype or 'v'
  local inclusive = opts.inclusive or false
  local priority = opts.priority or M.priorities.user
  local timeout = opts.timeout or -1

  local v_maxcol = vim.v.maxcol

  --- (1,0)-indexed position of {pos}: a (0,0)-indexed tuple, or a position name.
  --- @param pos [integer,integer]|string
  --- @return [integer,integer]
  local function resolve(pos)
    if pos == '.' then
      return api.nvim_win_get_cursor(0)
    elseif pos == 'v' then
      return api.nvim_get_visual().start
    elseif type(pos) == 'string' then
      local name = pos:match("^'(.)$")
      if not name then
        error(('invalid position: %s'):format(pos))
      end
      return api.nvim_buf_get_mark(buf, name)
    end
    local col = pos[2]
    return { pos[1] + 1, (col == -1 or col == v_maxcol) and v_maxcol or col }
  end

  local pos1, pos2 = resolve(start), resolve(finish)
  local buf_line_count = api.nvim_buf_line_count(buf)
  for _, pos in ipairs({ pos1, pos2 }) do
    pos[1] = math.min(pos[1], buf_line_count)
    if pos[1] <= 0 or pos[2] < 0 then
      return
    end
    if pos[2] ~= v_maxcol then
      pos[2] = math.min(pos[2], #api.nvim_buf_get_lines(buf, pos[1] - 1, pos[1], true)[1])
    end
  end

  -- For non-blockwise selection, use a single extmark and only compute its bounds.
  local bounds = regtype == 'v' or regtype == 'V'
  local region = api.nvim_buf_get_region_pos(buf, pos1, pos2, {
    type = regtype,
    exclusive = not inclusive,
    eol = true,
    bounds = bounds,
  })

  local extmarks = {} --- @type integer[]
  for i, res in ipairs(region) do
    local end_row, end_col = res[2][1] - 1, res[2][2] + 1
    if
      i == 1
      and bounds
      and (
        regtype == 'V'
        or res[2][1] == pos1[1] and pos1[2] == v_maxcol
        or res[2][1] == pos2[1] and pos2[2] == v_maxcol
      )
    then
      -- Up to the end of the line: include the newline.
      end_row, end_col = end_row + 1, 0
    end
    table.insert(
      extmarks,
      api.nvim_buf_set_extmark(buf, ns, res[1][1] - 1, res[1][2], {
        hl_group = hlgroup,
        end_row = end_row,
        end_col = end_col,
        priority = priority,
        strict = false,
      })
    )
  end

  local range_hl_clear = function()
    if not api.nvim_buf_is_valid(buf) then
      return
    end
    for _, mark in ipairs(extmarks) do
      api.nvim_buf_del_extmark(buf, ns, mark)
    end
  end

  if timeout ~= -1 then
    local range_timer = vim.defer_fn(range_hl_clear, timeout)
    return range_timer, range_hl_clear
  end
end

---@class (private) vim.hl.OnEventState
---@field timer? uv.uv_timer_t Timer to clear the highlight.
---@field clear? fun() Function to clear the highlight immediately.

--- @type { [string]: vim.hl.OnEventState }
local hl_op_state = {}

local events_ns = api.nvim_create_namespace('nvim.hl.events')

--- Highlights the affected text region during a |TextYankPost| or |TextPutPost| event.
---
--- Add this to your `init.vim`:
---
--- ```vim
--- autocmd TextYankPost * silent! lua vim.hl.hl_op {higroup='Visual', timeout=300}
--- autocmd TextPutPost  * silent! lua vim.hl.hl_op {higroup='Visual', timeout=300}
--- ```
---
--- @param opts table|nil Optional parameters
---              - event     (default: vim.v.event) Event structure.
---              - higroup   (default: "IncSearch") Highlight group for the text region.
---              - on_macro  (default: false) Highlight during |macro| execution.
---              - on_visual (default: true) Highlight during |Visual| mode.
---              - priority  (default: |vim.hl.priorities|`.user`) Integer priority.
---              - timeout   (default: 150) Time in ms before highlight is cleared.
function M.hl_op(opts)
  vim.validate('opts', opts, 'table', true)
  opts = opts or {}
  local event = opts.event or vim.v.event
  local on_macro = opts.on_macro or false
  local on_visual = (opts.on_visual ~= false)

  if not on_macro and api.nvim_get_macro_state().executing ~= '' then
    return
  elseif
    event.regtype == ''
    or (event.operator ~= 'y' and event.operator ~= 'p' and event.operator ~= 'P')
  then
    return
  elseif not on_visual and event.visual then
    return
  end

  local state_key = event.operator == 'y' and 'yank' or 'put'
  local hlgroup = opts.higroup or 'IncSearch'

  local bufnr = api.nvim_get_current_buf()
  local winid = api.nvim_get_current_win()

  local state = hl_op_state[state_key]
  -- Multicursor cascade: accumulate per-cursor, don't cancel the previous event's highlight.
  local cascading = vim.v.cascading
  if state ~= nil and state.timer and not state.timer:is_closing() and not cascading then
    state.timer:close()
    assert(state.clear)
    state.clear()
  end

  api.nvim__ns_set(events_ns, { wins = { winid } })
  local timer, clear = M.range(bufnr, events_ns, hlgroup, "'[", "']", {
    regtype = event.regtype,
    inclusive = true,
    priority = opts.priority or M.priorities.user,
    timeout = opts.timeout or 150,
  })

  hl_op_state[state_key] = {
    timer = timer,
    clear = clear,
  }
end

--- @deprecated Use |vim.hl.hl_op()| instead.
--- @param opts? table
function M.on_yank(opts)
  vim.deprecate('vim.hl.on_yank', 'vim.hl.hl_op', '0.14')
  return M.hl_op(opts)
end

return M
