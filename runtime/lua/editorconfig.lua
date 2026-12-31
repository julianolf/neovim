--- @brief
--- EditorConfig is like 'modeline' for an entire (recursive) directory. When a file is opened,
--- after running |ftplugin|s and |FileType| autocommands, the EditorConfig feature searches all
--- parent directories of that file for `.editorconfig` files, parses them, and applies their
--- properties. For more information see https://editorconfig.org/.
---
--- Example `.editorconfig` file:
--- ```ini
--- root = true
---
--- [*]
--- charset = utf-8
--- end_of_line = lf
--- indent_size = 4
--- indent_style = space
--- max_line_length = 42
--- trim_trailing_whitespace = true
---
--- [*.{diff,md}]
--- trim_trailing_whitespace = false
--- ```

--- @brief [g:editorconfig]() [b:editorconfig]()
---
--- EditorConfig is enabled by default. To disable it, add to your config:
--- ```lua
--- vim.g.editorconfig = false
--- ```
---
--- (Vimscript: `let g:editorconfig = v:false`). It can also be disabled
--- per-buffer by setting the [b:editorconfig] buffer-local variable to `false`.
---
--- Nvim stores the applied properties in [b:editorconfig] if it is not `false`.

--- @brief [editorconfig-custom-properties]()
---
--- New properties can be added by adding a new entry to the "properties" table.
--- The table key is a property name and the value is a callback function which
--- accepts the number of the buffer to be modified, the value of the property
--- in the `.editorconfig` file, and (optionally) a table containing all of the
--- other properties and their values (useful for properties which depend on other
--- properties). The value is always a string and must be coerced if necessary.
--- Example:
---
--- ```lua
---
--- require('editorconfig').properties.foo = function(bufnr, val, opts)
---   if opts.charset and opts.charset ~= "utf-8" then
---     error("foo can only be set when charset is utf-8", 0)
---   end
---   vim.b[bufnr].foo = val
--- end
---
--- ```

--- @brief [editorconfig-properties]()
---
--- The following properties are supported by default:

local nvim_on = require('vim._core.util').nvim_on

--- @type table<string,fun(bufnr: integer, val: string, opts: table<string,string>)>
local properties = {}

--- Modified version of the builtin assert that does not include error position information
---
--- @param v any Condition
--- @param message string Error message to display if condition is false or nil
--- @return any v if not false or nil, otherwise an error is displayed
local function assert(v, message)
  return v or error(message, 0)
end

--- Show a warning message
--- @param msg string Message to show
local function warn(msg, ...)
  vim.notify_once(msg:format(...), vim.log.levels.WARN, {
    title = 'editorconfig',
  })
end

--- If "true", then stop searching for `.editorconfig` files in parent
--- directories. This property must be at the top-level of the
--- `.editorconfig` file (i.e. it must not be within a glob section).
--- It only controls the search and is excluded from property callbacks and [b:editorconfig].
function properties.root()
  -- Documentation only. The parser handles root separately.
end

--- One of `"utf-8"`, `"utf-8-bom"`, `"latin1"`, `"utf-16be"`, or `"utf-16le"`.
--- Sets the 'fileencoding' and 'bomb' options.
function properties.charset(bufnr, val)
  assert(
    vim.list_contains({ 'utf-8', 'utf-8-bom', 'latin1', 'utf-16be', 'utf-16le' }, val),
    'charset must be one of "utf-8", "utf-8-bom", "latin1", "utf-16be", or "utf-16le"'
  )
  if val == 'utf-8' or val == 'utf-8-bom' then
    vim.bo[bufnr].fileencoding = 'utf-8'
    vim.bo[bufnr].bomb = val == 'utf-8-bom'
  elseif val == 'utf-16be' then
    vim.bo[bufnr].fileencoding = 'utf-16'
  else
    vim.bo[bufnr].fileencoding = val
  end
end

--- One of `"lf"`, `"crlf"`, or `"cr"`.
--- These correspond to setting 'fileformat' to "unix", "dos", or "mac",
--- respectively.
function properties.end_of_line(bufnr, val)
  vim.bo[bufnr].fileformat = assert(
    ({ lf = 'unix', crlf = 'dos', cr = 'mac' })[val],
    'end_of_line must be one of "lf", "crlf", or "cr"'
  )
end

--- One of `"tab"` or `"space"`. Sets the 'expandtab' option.
function properties.indent_style(bufnr, val, opts)
  assert(val == 'tab' or val == 'space', 'indent_style must be either "tab" or "space"')
  vim.bo[bufnr].expandtab = val == 'space'
  if val == 'tab' and not opts.indent_size then
    vim.bo[bufnr].shiftwidth = 0
    vim.bo[bufnr].softtabstop = 0
  end
end

--- A number indicating the size of a single indent. Alternatively, use the
--- value "tab" to use the value of the tab_width property. Sets the
--- 'shiftwidth' and 'softtabstop' options. If this value is not "tab" and
--- the tab_width property is not set, 'tabstop' is also set to this value.
function properties.indent_size(bufnr, val, opts)
  if val == 'tab' then
    vim.bo[bufnr].shiftwidth = 0
    vim.bo[bufnr].softtabstop = 0
  else
    local n = assert(vim._tointeger(val), 'indent_size must be an integer')
    vim.bo[bufnr].shiftwidth = n
    vim.bo[bufnr].softtabstop = -1
    if not opts.tab_width then
      vim.bo[bufnr].tabstop = n
    end
  end
end

--- The display size of a single tab character. Sets the 'tabstop' option.
function properties.tab_width(bufnr, val)
  vim.bo[bufnr].tabstop = assert(vim._tointeger(val), 'tab_width must be an integer')
end

--- A number indicating the maximum length of a single
--- line. Sets the 'textwidth' option.
function properties.max_line_length(bufnr, val)
  local n = vim._tointeger(val)
  if n then
    vim.bo[bufnr].textwidth = n
  else
    assert(val == 'off', 'max_line_length must be an integer or "off"')
    vim.bo[bufnr].textwidth = 0
  end
end

--- When `"true"`, trailing whitespace is automatically removed when the buffer is written.
function properties.trim_trailing_whitespace(bufnr, val)
  assert(
    val == 'true' or val == 'false',
    'trim_trailing_whitespace must be either "true" or "false"'
  )
  if val == 'true' then
    nvim_on('BufWritePre', 'nvim.editorconfig', { buf = bufnr }, function()
      local mode = vim.api.nvim_get_mode().mode
      if mode:sub(1, 1) == 'i' or mode:sub(1, 1) == 'R' or mode:sub(1, 2) == 'ni' then
        return
      end
      local view = vim.api.nvim_win_get_view(0)
      vim.api.nvim_command('silent! undojoin')
      vim.api.nvim_command('silent keepjumps keeppatterns %s/\\s\\+$//e')
      vim.api.nvim_win_set_view(0, view)
    end)
  else
    vim.api.nvim_clear_autocmds({
      event = 'BufWritePre',
      group = 'nvim.editorconfig',
      buf = bufnr,
    })
  end
end

--- `"true"` or `"false"` to ensure the file always has a trailing newline as its last byte.
--- Sets the 'fixendofline' and 'endofline' options.
function properties.insert_final_newline(bufnr, val)
  assert(val == 'true' or val == 'false', 'insert_final_newline must be either "true" or "false"')
  vim.bo[bufnr].fixendofline = val == 'true'

  -- 'endofline' can be read to detect if the file contains a final newline,
  -- so only change 'endofline' right before writing the file
  local endofline = val == 'true'
  if vim.bo[bufnr].endofline ~= endofline then
    nvim_on('BufWritePre', 'nvim.editorconfig', { buf = bufnr, once = true }, function()
      vim.bo[bufnr].endofline = endofline
    end)
  end
end

--- A code of the format ss or ss-TT, where ss is an ISO 639 language code and TT is an ISO 3166 territory identifier.
--- Sets the 'spelllang' option.
function properties.spelling_language(bufnr, val)
  local error_msg =
    'spelling_language must be of the format ss or ss-TT, where ss is an ISO 639 language code and TT is an ISO 3166 territory identifier.'

  assert(val:len() == 2 or val:len() == 5, error_msg)

  local language_code = val:sub(1, 2):lower()
  assert(language_code:match('%l%l'), error_msg)
  if val:len() == 2 then
    vim.bo[bufnr].spelllang = language_code
  else
    assert(val:sub(3, 3) == '-', error_msg)

    local territory_code = val:sub(4, 5):lower()
    assert(territory_code:match('%l%l'), error_msg)
    vim.bo[bufnr].spelllang = language_code .. '_' .. territory_code
  end
end

--- Converts an EditorConfig glob to a Vim regex matching a path relative to the directory of the
--- `.editorconfig` file. `*` and `?` stay within a path segment, `**` matches across segments.
---
--- @param glob string EditorConfig glob
--- @return string regex Regular expression
local function glob2regpat(glob)
  if not glob:find('/') then
    glob = '**/' .. glob
  end
  glob = glob:gsub('^/', '')
  local out = { '^' } ---@type string[]
  local nested = 0
  local i = 1
  while i <= #glob do
    local c = glob:sub(i, i)
    if c == '*' then
      local stars = glob:match('^%*+', i)
      i = i + #stars - 1
      if #stars == 1 then
        out[#out + 1] = '[^/]*'
      elseif
        glob:sub(i + 1, i + 1) == '/' and (i == #stars or glob:sub(i - #stars, i - #stars) == '/')
      then
        -- "**/" matches zero or more whole directories.
        out[#out + 1] = '\\%(.*/\\)\\='
        i = i + 1
      else
        out[#out + 1] = '.*'
      end
    elseif c == '?' then
      out[#out + 1] = '[^/]'
    elseif c == '[' and glob:find(']', i + 1, true) then
      local close = glob:find(']', i + 1, true) --[[@as integer]]
      local class = glob:sub(i + 1, close - 1):gsub('^!', '^')
      out[#out + 1] = '[' .. class:gsub('\\', '\\\\') .. ']'
      i = close
    elseif c == '{' then
      local _, close, a, b = glob:find('^{(%-?%d+)%.%.(%-?%d+)}', i)
      if close then
        -- "{a..b}" matches the integers from a to b.
        local na, nb = tonumber(a) or 0, tonumber(b) or 0
        local lo, hi = math.min(na, nb), math.max(na, nb)
        assert(hi - lo <= 1000, 'number range too large')
        local nums = {} ---@type string[]
        for num = lo, hi do
          nums[#nums + 1] = tostring(num)
        end
        out[#out + 1] = '\\%(' .. table.concat(nums, '\\|') .. '\\)'
        i = close
      else
        nested = nested + 1
        out[#out + 1] = '\\%('
      end
    elseif c == '}' and nested > 0 then
      nested = nested - 1
      out[#out + 1] = '\\)'
    elseif c == ',' and nested > 0 then
      out[#out + 1] = '\\|'
    else
      if c == '\\' and i < #glob then
        i = i + 1
        c = glob:sub(i, i)
      end
      out[#out + 1] = c:find('[\\.*[~^$]') and ('\\' .. c) or c
    end
    i = i + 1
  end
  assert(nested == 0, 'unbalanced "{"')
  return table.concat(out) .. '$'
end

--- Parse a single line in an EditorConfig file
--- @param line string Line
--- @return string? glob pattern if the line contains a pattern
--- @return string? key if the line contains a key-value pair
--- @return string? value if the line contains a key-value pair
local function parse_line(line)
  if not line:find('^%s*[^ #;]') then
    return
  end

  --- @type string?
  local glob = line:match('^%s*%[(.*)%]%s*$')
  if glob then
    return glob
  end

  local key, val = line:match('^%s*([^:= ][^:=]-)%s*[:=]%s*(.-)%s*$')
  if key ~= nil and val ~= nil then
    return nil, key:lower(), val:lower()
  end
end

--- Parse options from an `.editorconfig` file
--- @param filepath string File path of the file to apply EditorConfig settings to
--- @param dir string Current directory
--- @return table<string,string> options to apply to the given file
--- @return boolean is_root Whether to stop searching parent directories
local function parse(filepath, dir)
  local pat --- @type vim.regex?
  local opts = {} --- @type table<string,string>
  local base = dir:gsub('/$', '')
  local relpath = filepath:sub(#base + 2)
  local is_root = false
  local f = io.open(dir .. '/.editorconfig')
  if f then
    for line in f:lines() do
      --- @cast line string
      local glob, key, val = parse_line(line)
      if glob then
        local ok, regex = pcall(function()
          return vim.regex(glob2regpat(glob))
        end)
        if ok then
          pat = regex
        else
          pat = nil
          warn('editorconfig: Error occurred while parsing glob pattern "%s": %s', glob, regex)
        end
      elseif key ~= nil and val ~= nil then
        if key == 'root' then
          assert(val == 'true' or val == 'false', 'root must be either "true" or "false"')
          is_root = val == 'true'
        elseif pat and pat:match_str(relpath) then
          opts[key] = val
        end
      end
    end
    f:close()
  end
  return opts, is_root
end

local M = {}

-- Exposed for use in syntax/editorconfig.vim`
M.properties = properties

--- @private
--- Configure the given buffer with options from an `.editorconfig` file
--- @param buf integer Buffer number to configure
function M.config(buf)
  buf = buf or vim.api.nvim_get_current_buf()
  if not vim.api.nvim_buf_is_valid(buf) then
    return
  end

  local path = vim.fs.normalize(vim.api.nvim_buf_get_name(buf))
  if vim.bo[buf].buftype ~= '' or not vim.bo[buf].modifiable or path == '' then
    return
  end

  local opts = {} --- @type table<string,string>
  for parent in vim.fs.parents(path) do
    local parent_opts, is_root = parse(path, parent)
    for k, v in pairs(parent_opts) do
      if opts[k] == nil then
        opts[k] = v
      end
    end

    if is_root then
      break
    end
  end

  local applied = {} --- @type table<string,string>
  for opt, val in pairs(opts) do
    if val ~= 'unset' then
      local func = M.properties[opt]
      if func then
        local ok, err = pcall(func, buf, val, opts)
        if ok then
          applied[opt] = val
        else
          warn('editorconfig: invalid value for option %s: %s. %s', opt, val, err)
        end
      end
    end
  end

  vim.b[buf].editorconfig = applied
end

return M
