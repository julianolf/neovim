--- ShaDa file viewer and editor: converts ShaDa data to readable text and back. See |ft-shada|.
---
--- Values are kept with their msgpack types (64-bit integers, strings with NUL bytes, maps with
--- any keys, ext) so that writing a listing back gives the same data.

local api = vim.api
local ffi = require('ffi')

local M = {}

-- ---------------------------------------------------------------------------------------------
-- Values
-- ---------------------------------------------------------------------------------------------

--- A msgpack value with its type.
--- - integer: `v` is a number, or an int64_t/uint64_t cdata when it does not fit a double.
--- - string: `v` holds the bytes; `bin` marks a msgpack bin (as opposed to str).
--- - map: `v` holds `{ key, value }` pairs in order.
--- - ext: `code` is the ext type, `v` holds the bytes.
--- @alias nvim.shada.Int number|ffi.cdata* A number, or an int64_t/uint64_t cdata.

--- @class (private) nvim.shada.Value
--- @field t 'nil'|'boolean'|'integer'|'float'|'string'|'array'|'map'|'ext'
--- @field v any
--- @field bin? boolean
--- @field code? integer

local NIL = { t = 'nil' } ---@type nvim.shada.Value
local TRUE = { t = 'boolean', v = true } ---@type nvim.shada.Value
local FALSE = { t = 'boolean', v = false } ---@type nvim.shada.Value

--- @param v nvim.shada.Int
--- @return nvim.shada.Value
local function int(v)
  return { t = 'integer', v = v }
end

--- @param s string
--- @param bin? boolean
--- @return nvim.shada.Value
local function str(s, bin)
  return { t = 'string', v = s, bin = bin }
end

local uint64_t = ffi.typeof('uint64_t')
local int64_t = ffi.typeof('int64_t')
local TWO53 = 2 ^ 53
local INT64_MAX = uint64_t(0x7fffffff) * 0x100000000 + 0xffffffff ---@type nvim.shada.Int

--- Integer value of {v} as a number when exact, else as a cdata.
--- @param v nvim.shada.Int
--- @return nvim.shada.Int
local function exact(v)
  local n = tonumber(v) --[[@as number]]
  if n > -TWO53 and n < TWO53 then
    return n
  end
  return v
end

--- @param v nvim.shada.Value
--- @return boolean
local function is_uint(v)
  return v.t == 'integer' and v.v >= 0
end

--- Whether {v} is the plain integer {n} (like `is#` in Vimscript).
--- @param v nvim.shada.Value
--- @param n number
local function is_int(v, n)
  return v.t == 'integer' and type(v.v) == 'number' and v.v == n
end

--- Whether a map decodes to a plain dict in |msgpackparse()|: all keys are non-empty strings
--- without NUL bytes, and no key repeats. Plain maps are printed with sorted keys.
--- @param pairs_ [nvim.shada.Value, nvim.shada.Value][]
--- @return table<string, nvim.shada.Value>?
local function plain_map(pairs_)
  local dict = {} ---@type table<string, nvim.shada.Value>
  for _, kv in ipairs(pairs_) do
    local k = kv[1]
    if k.t ~= 'string' or k.v == '' or k.v:find('\0', 1, true) or dict[k.v] then
      return nil
    end
    dict[k.v] = kv[2]
  end
  return dict
end

-- ---------------------------------------------------------------------------------------------
-- msgpack decoding and encoding
-- ---------------------------------------------------------------------------------------------

local f32 = ffi.new('union { uint32_t u; float f; }') --[[@as { u: number, f: number }]]
local f64 = ffi.new('union { uint64_t u; double d; }') --[[@as { u: nvim.shada.Int, d: number }]]

--- @param data string
--- @param pos integer
--- @param n integer
--- @return integer
local function be(data, pos, n)
  local v = 0
  for i = pos, pos + n - 1 do
    v = v * 256 + data:byte(i)
  end
  return v --[[@as integer]]
end

--- @param data string
--- @param pos integer
--- @return nvim.shada.Int # uint64_t
local function be64(data, pos)
  return uint64_t(be(data, pos, 4)) * 4294967296 + be(data, pos + 4, 4)
end

--- Decodes the msgpack object at {pos} of {data}.
--- @param data string
--- @param pos integer
--- @return nvim.shada.Value
--- @return integer pos Position after the object.
local function decode(data, pos)
  local b = data:byte(pos)
  if not b then
    error('msgpack: unexpected end of data', 0)
  end
  pos = pos + 1

  --- @param n integer
  --- @param bin boolean
  local function bytes(n, bin)
    if pos + n - 1 > #data then
      error('msgpack: unexpected end of data', 0)
    end
    return str(data:sub(pos, pos + n - 1), bin), pos + n
  end

  --- @param n integer
  local function array(n)
    local items = {} ---@type nvim.shada.Value[]
    for i = 1, n do
      items[i], pos = decode(data, pos)
    end
    return { t = 'array', v = items }, pos
  end

  --- @param n integer
  local function map(n)
    local items = {} ---@type [nvim.shada.Value, nvim.shada.Value][]
    for i = 1, n do
      local k, v
      k, pos = decode(data, pos)
      v, pos = decode(data, pos)
      items[i] = { k, v }
    end
    return { t = 'map', v = items }, pos
  end

  --- @param n integer
  local function ext(n)
    local code = data:byte(pos)
    code = code >= 128 and code - 256 or code
    pos = pos + 1
    local v
    v, pos = bytes(n, false)
    return { t = 'ext', code = code, v = v.v }, pos
  end

  if b <= 0x7f then
    return int(b), pos
  elseif b <= 0x8f then
    return map(b - 0x80)
  elseif b <= 0x9f then
    return array(b - 0x90)
  elseif b <= 0xbf then
    return bytes(b - 0xa0, false)
  elseif b >= 0xe0 then
    return int(b - 256), pos
  elseif b == 0xc0 then
    return NIL, pos
  elseif b == 0xc2 then
    return FALSE, pos
  elseif b == 0xc3 then
    return TRUE, pos
  elseif b >= 0xc4 and b <= 0xc6 then
    local n = bit.lshift(1, b - 0xc4)
    local len = be(data, pos, n)
    pos = pos + n
    return bytes(len, true)
  elseif b >= 0xc7 and b <= 0xc9 then
    local n = bit.lshift(1, b - 0xc7)
    local len = be(data, pos, n)
    pos = pos + n
    return ext(len)
  elseif b == 0xca then
    f32.u = be(data, pos, 4)
    return { t = 'float', v = tonumber(f32.f) }, pos + 4
  elseif b == 0xcb then
    f64.u = be64(data, pos)
    return { t = 'float', v = tonumber(f64.d) }, pos + 8
  elseif b >= 0xcc and b <= 0xcf then
    local n = bit.lshift(1, b - 0xcc)
    if n == 8 then
      return int(exact(be64(data, pos))), pos + 8
    end
    return int(be(data, pos, n)), pos + n
  elseif b >= 0xd0 and b <= 0xd3 then
    local n = bit.lshift(1, b - 0xd0)
    if n == 8 then
      return int(exact(int64_t(be64(data, pos)))), pos + 8
    end
    local v = be(data, pos, n)
    if v >= 2 ^ (8 * n - 1) then
      v = (v - 2 ^ (8 * n)) --[[@as integer]]
    end
    return int(v), pos + n
  elseif b >= 0xd4 and b <= 0xd8 then
    return ext(bit.lshift(1, b - 0xd4))
  elseif b >= 0xd9 and b <= 0xdb then
    local n = bit.lshift(1, b - 0xd9)
    local len = be(data, pos, n)
    pos = pos + n
    return bytes(len, false)
  elseif b == 0xdc or b == 0xdd then
    local n = b == 0xdc and 2 or 4
    local len = be(data, pos, n)
    pos = pos + n
    return array(len)
  elseif b == 0xde or b == 0xdf then
    local n = b == 0xde and 2 or 4
    local len = be(data, pos, n)
    pos = pos + n
    return map(len)
  end
  error(('msgpack: invalid byte 0x%02x'):format(b), 0)
end

--- @param v nvim.shada.Int
--- @param n integer
--- @return string
local function be_bytes(v, n)
  local out = {} ---@type string[]
  if type(v) == 'number' and n <= 4 then
    for i = n, 1, -1 do
      out[i] = string.char((v % 256) --[[@as integer]])
      v = math.floor(v / 256)
    end
  else
    local u = uint64_t(v) ---@type nvim.shada.Int
    for i = n, 1, -1 do
      out[i] = string.char(tonumber(u % 256) --[[@as integer]])
      u = u / 256
    end
  end
  return table.concat(out)
end

--- @param len integer
--- @param fix integer? Base byte of the fix format, if any.
--- @param fixmax integer
--- @param b8 integer? Byte of the 8-bit length format, if any.
--- @param b16 integer
--- @param b32 integer
--- @return string
local function head(len, fix, fixmax, b8, b16, b32)
  if fix and len <= fixmax then
    return string.char(fix + len)
  elseif b8 and len <= 0xff then
    return string.char(b8, len)
  elseif len <= 0xffff then
    return string.char(b16) .. be_bytes(len, 2)
  end
  return string.char(b32) .. be_bytes(len, 4)
end

--- Encodes {v} like |msgpackdump()|.
--- @param v nvim.shada.Value
--- @param out string[]
local function encode(v, out)
  local t = v.t
  if t == 'nil' then
    out[#out + 1] = '\192'
  elseif t == 'boolean' then
    out[#out + 1] = v.v and '\195' or '\194'
  elseif t == 'integer' then
    local n = v.v
    if n >= 0 then
      if n <= 0x7f then
        out[#out + 1] = string.char(tonumber(n) --[[@as integer]])
      elseif n <= 0xff then
        out[#out + 1] = '\204' .. be_bytes(n, 1)
      elseif n <= 0xffff then
        out[#out + 1] = '\205' .. be_bytes(n, 2)
      elseif n <= 0xffffffff then
        out[#out + 1] = '\206' .. be_bytes(n, 4)
      else
        out[#out + 1] = '\207' .. be_bytes(n, 8)
      end
    elseif n >= -32 then
      out[#out + 1] = string.char(256 + n)
    elseif n >= -0x80 then
      out[#out + 1] = '\208' .. be_bytes(256 + n, 1)
    elseif n >= -0x8000 then
      out[#out + 1] = '\209' .. be_bytes(0x10000 + n, 2)
    elseif n >= -0x80000000 then
      out[#out + 1] = '\210' .. be_bytes(0x100000000 + n, 4)
    else
      out[#out + 1] = '\211' .. be_bytes(int64_t(n), 8)
    end
  elseif t == 'float' then
    f64.d = v.v
    out[#out + 1] = '\203' .. be_bytes(f64.u, 8)
  elseif t == 'string' then
    if v.bin then
      out[#out + 1] = head(#v.v, nil, 0, 0xc4, 0xc5, 0xc6)
    else
      out[#out + 1] = head(#v.v, 0xa0, 31, 0xd9, 0xda, 0xdb)
    end
    out[#out + 1] = v.v
  elseif t == 'array' then
    out[#out + 1] = head(#v.v, 0x90, 15, nil, 0xdc, 0xdd)
    for _, item in
      ipairs(v.v --[[@as nvim.shada.Value[] ]])
    do
      encode(item, out)
    end
  elseif t == 'map' then
    out[#out + 1] = head(#v.v, 0x80, 15, nil, 0xde, 0xdf)
    for _, kv in
      ipairs(v.v --[[@as [nvim.shada.Value, nvim.shada.Value][] ]])
    do
      encode(kv[1], out)
      encode(kv[2], out)
    end
  elseif t == 'ext' then
    local code = string.char(assert(v.code) % 256)
    local len = #v.v
    local fix = ({ [1] = 0xd4, [2] = 0xd5, [4] = 0xd6, [8] = 0xd7, [16] = 0xd8 })[len]
    if fix then
      out[#out + 1] = string.char(fix) .. code
    else
      out[#out + 1] = head(len, nil, 0, 0xc7, 0xc8, 0xc9) .. code
    end
    out[#out + 1] = v.v
  end
end

--- @param v nvim.shada.Value
--- @return string
local function dump(v)
  local out = {} ---@type string[]
  encode(v, out)
  return table.concat(out)
end

-- ---------------------------------------------------------------------------------------------
-- Text format of values (|shada-value|)
-- ---------------------------------------------------------------------------------------------

--- Formats a float like |string()|.
--- @param f number
--- @return string
local function fmt_float(f)
  if f ~= f then
    return 'nan'
  elseif f == math.huge then
    return 'inf'
  elseif f == -math.huge then
    return '-inf'
  end
  --- Removes trailing zeroes, but keeps the one just after the dot.
  --- @param m string
  local function trim(m)
    m = m:gsub('0+$', '')
    return m:sub(-1) == '.' and m .. '0' or m
  end
  local a = math.abs(f)
  if (a >= 0.001 and a < 1e7) or a == 0 then
    return trim(('%f'):format(f))
  end
  local m, sign, exp = ('%e'):format(f):match('^(.-)e%+?(%-?)0*(%d+)$')
  return trim(assert(m)) .. 'e' .. sign .. exp
end

--- Formats an integer; integers beyond int64 as `0x` and 16 hex digits.
--- @param n nvim.shada.Int
--- @return string
local function fmt_int(n)
  if type(n) == 'number' then
    return ('%d'):format(n)
  end
  if ffi.istype(uint64_t, n) and n > INT64_MAX then
    return ('0x%016x'):format(n)
  end
  return (tostring(n):gsub('U?LL$', ''))
end

--- @param s string
--- @return string
local function fmt_str(s)
  return '"'
    .. s:gsub('[\\"%z\n]', { ['\\'] = '\\\\', ['"'] = '\\"', ['\0'] = '\\0', ['\n'] = '\\n' })
    .. '"'
end

local fmt_value ---@type fun(v: nvim.shada.Value): string

--- @param pairs_ [nvim.shada.Value, nvim.shada.Value][]
--- @return string
local function fmt_map(pairs_)
  local items = {} ---@type string[]
  local dict = plain_map(pairs_)
  if dict then
    local keys = vim.tbl_keys(dict)
    table.sort(keys)
    for _, k in ipairs(keys) do
      items[#items + 1] = fmt_str(k) .. ': ' .. fmt_value(dict[k])
    end
  else
    for _, kv in ipairs(pairs_) do
      items[#items + 1] = fmt_value(kv[1]) .. ': ' .. fmt_value(kv[2])
    end
    table.sort(items)
  end
  return '{' .. table.concat(items, ', ') .. '}'
end

--- Formats {v} in the text format that |ft-shada| listings use.
--- @param v nvim.shada.Value
--- @return string
function fmt_value(v)
  local t = v.t
  if t == 'nil' then
    return 'NIL'
  elseif t == 'boolean' then
    return v.v and 'TRUE' or 'FALSE'
  elseif t == 'integer' then
    return fmt_int(v.v)
  elseif t == 'float' then
    return fmt_float(v.v)
  elseif t == 'string' then
    return fmt_str(v.v)
  elseif t == 'array' then
    local items = {} ---@type string[]
    for i, item in
      ipairs(v.v --[[@as nvim.shada.Value[] ]])
    do
      items[i] = fmt_value(item)
    end
    return '[' .. table.concat(items, ', ') .. ']'
  elseif t == 'map' then
    return fmt_map(v.v)
  end
  return ('+(%d)'):format(v.code) .. fmt_str(v.v)
end

local ESCAPES = {
  ['\\'] = '\\',
  ['"'] = '"',
  n = '\n',
  ['0'] = '\0',
  t = '\t',
  r = '\r',
  e = '\27',
  b = '\b',
  f = '\f',
}

--- Parses a value written by fmt_value().
--- @param s string
--- @param names table<string, integer> Names of integer constants.
--- @return nvim.shada.Value
local function parse_value(s, names)
  local pos = 1

  local function skip_space()
    pos = s:find('[^%s]', pos) or #s + 1
  end

  local function fail(kind, msg)
    error(('%s:%s: %s'):format(kind, msg, s:sub(pos)), 0)
  end

  local value ---@type fun(): nvim.shada.Value

  --- Parses the quoted string at pos.
  local function quoted()
    local e = pos + 1
    local out = {} ---@type string[]
    while true do
      local c = s:sub(e, e)
      if c == '' then
        fail('"-invalid', 'Invalid string')
      elseif c == '"' then
        break
      elseif c == '\\' then
        local x = s:sub(e + 1, e + 1)
        if x == '' then
          fail('"-invalid', 'Invalid string')
        end
        out[#out + 1] = ESCAPES[x] or x
        e = e + 2
      else
        local plain = s:find('[\\"]', e) or #s + 1
        out[#out + 1] = s:sub(e, plain - 1)
        e = plain
      end
    end
    pos = e + 1
    return table.concat(out)
  end

  function value()
    skip_space()
    local c = s:sub(pos, pos)
    if c == '' then
      fail('empty', 'Parsed string is empty')
    elseif c:match('[%a_]') then
      local name = assert(s:match('^[%w_]+', pos))
      pos = pos + #name
      if name == 'NIL' then
        return NIL
      elseif name == 'TRUE' then
        return TRUE
      elseif name == 'FALSE' then
        return FALSE
      elseif name == 'nan' then
        return { t = 'float', v = 0 / 0 }
      elseif name == 'inf' then
        return { t = 'float', v = math.huge }
      elseif names[name] then
        return int(names[name])
      end
      pos = pos - #name
      fail('name-unknown', 'Unknown name ' .. name)
    elseif c == '-' and s:match('^%-inf', pos) then
      pos = pos + 4
      return { t = 'float', v = -math.huge }
    elseif c == '-' and s:match('^%-nan', pos) then
      pos = pos + 4
      return { t = 'float', v = 0 / 0 }
    elseif c:match('%d') or (c == '-' and s:match('^%-%d', pos)) then
      local neg = c == '-'
      if neg then
        pos = pos + 1
      end
      if s:match('^0x', pos) then
        local hex = s:match('^%x+', pos + 2)
        if not hex then
          pos = pos + 2
          fail('0x-empty', 'Must have number after 0x')
        elseif #hex > 16 then
          pos = pos + 2
          fail('0x-long', 'Must have at most 16 hex digits')
        end
        pos = pos + 2 + #hex
        local u = uint64_t(0) ---@type nvim.shada.Int
        for i = 1, #hex do
          u = u * 16 + assert(tonumber(hex:sub(i, i), 16))
        end
        if neg then
          return int(exact(-int64_t(u)))
        end
        return int(exact(u))
      end
      local digits = assert(s:match('^%d+', pos))
      pos = pos + #digits
      if s:sub(pos, pos) == '.' then
        local dec = s:match('^%.%d+e[+-]?%d+', pos) or s:match('^%.%d+', pos)
        if not dec then
          fail('0.-nodigits', 'Decimal dot must be followed by digit(s)')
        end
        pos = pos + #dec
        local f = assert(tonumber(digits .. dec))
        return { t = 'float', v = neg and -f or f }
      end
      local n = int64_t(0) ---@type nvim.shada.Int
      for i = 1, #digits do
        n = (n * 10 + (digits:byte(i) - 48)) --[[@as nvim.shada.Int]]
      end
      return int(exact(neg and -n or n))
    elseif c == '"' or c == '=' or c == '+' then
      local code ---@type integer?
      if c == '=' then
        pos = pos + 1
      elseif c == '+' then
        local num = s:match('^%+%((%-?%d+)%)"', pos)
        if not num then
          fail('"-invalid', 'Invalid string')
        end
        code = assert(tonumber(num)) --[[@as integer]]
        pos = pos + #num + 3
      end
      if s:sub(pos, pos) ~= '"' then
        fail('"-invalid', 'Invalid string')
      end
      local bytes = quoted()
      if code then
        return { t = 'ext', code = code, v = bytes }
      end
      return str(bytes)
    elseif c == '[' then
      pos = pos + 1
      local items = {} ---@type nvim.shada.Value[]
      skip_space()
      if s:sub(pos, pos) == ']' then
        pos = pos + 1
        return { t = 'array', v = items }
      end
      while true do
        items[#items + 1] = value()
        skip_space()
        local sep = s:sub(pos, pos)
        pos = pos + 1
        if sep == ']' then
          return { t = 'array', v = items }
        elseif sep ~= ',' then
          pos = pos - 1
          fail('unknown', 'Invalid non-space character')
        end
      end
    elseif c == '{' then
      pos = pos + 1
      local items = {} ---@type [nvim.shada.Value, nvim.shada.Value][]
      skip_space()
      if s:sub(pos, pos) == '}' then
        pos = pos + 1
        return { t = 'map', v = items }
      end
      while true do
        local k = value()
        skip_space()
        if s:sub(pos, pos) ~= ':' then
          fail('unknown', 'Invalid non-space character')
        end
        pos = pos + 1
        items[#items + 1] = { k, value() }
        skip_space()
        local sep = s:sub(pos, pos)
        pos = pos + 1
        if sep == '}' then
          return { t = 'map', v = items }
        elseif sep ~= ',' then
          pos = pos - 1
          fail('unknown', 'Invalid non-space character')
        end
      end
    elseif c == "'" then
      local num = s:match("^'\\(%d+)'", pos)
      if num then
        pos = pos + #num + 3
        return int(assert(tonumber(num)))
      end
      local b = s:byte(pos + 1)
      local n = not b and 0 or b >= 0xf0 and 4 or b >= 0xe0 and 3 or b >= 0xc0 and 2 or 1
      if n == 0 or s:sub(pos + 1 + n, pos + 1 + n) ~= "'" then
        fail('char-invalid', 'Invalid integer character literal format')
      end
      -- Code point of the (UTF-8) character.
      local code = n == 1 and b or b % 2 ^ (7 - n)
      for k = 2, n do
        code = code * 64 + s:byte(pos + k) % 64
      end
      pos = pos + n + 2
      return int(code)
    end
    fail('unknown', 'Invalid non-space character')
  end

  local v = value()
  skip_space()
  if pos <= #s then
    fail('unknown', 'Invalid non-space character')
  end
  return v --[[@as nvim.shada.Value]]
end

--- Compares values: map key order does not matter.
--- @param a nvim.shada.Value
--- @param b nvim.shada.Value
--- @return boolean
local function equal(a, b)
  if a.t ~= b.t then
    return false
  elseif a.t == 'array' then
    if #a.v ~= #b.v then
      return false
    end
    for i = 1, #a.v do
      if not equal(a.v[i], b.v[i]) then
        return false
      end
    end
    return true
  elseif a.t == 'map' then
    if #a.v ~= #b.v then
      return false
    end
    local used = {} ---@type table<integer, true>
    for _, akv in
      ipairs(a.v --[[@as [nvim.shada.Value, nvim.shada.Value][] ]])
    do
      local found = false
      for j, bkv in
        ipairs(b.v --[[@as [nvim.shada.Value, nvim.shada.Value][] ]])
      do
        if not used[j] and equal(akv[1], bkv[1]) and equal(akv[2], bkv[2]) then
          used[j], found = true, true
          break
        end
      end
      if not found then
        return false
      end
    end
    return true
  elseif a.t == 'float' then
    return a.v == b.v or (a.v ~= a.v and b.v ~= b.v)
  elseif a.t == 'ext' then
    return a.code == b.code and a.v == b.v
  end
  return a.v == b.v
end

-- ---------------------------------------------------------------------------------------------
-- ShaDa entries
-- ---------------------------------------------------------------------------------------------

local ENTRY_NAMES = {
  'header',
  'search_pattern',
  'replacement_string',
  'history_entry',
  'register',
  'variable',
  'global_mark',
  'jump',
  'buffer_list',
  'local_mark',
  'change',
}

local ENTRY_TYPES = {} ---@type table<string, integer>
for i, name in ipairs(ENTRY_NAMES) do
  ENTRY_TYPES[name] = i
end

--- Keys of the entries that are maps, in listing order (the header lists only its own keys).
local MAP_ENTRIES = {
  search_pattern = { 'sp', 'sh', 'ss', 'sb', 'sm', 'sc', 'sl', 'se', 'so', 'su' },
  register = { 'n', 'rc', 'rw', 'rt', 'ru' },
  global_mark = { 'n', 'f', 'l', 'c' },
  local_mark = { 'f', 'n', 'l', 'c' },
  jump = { 'f', 'l', 'c' },
  change = { 'f', 'l', 'c' },
  header = {},
}

local BUFFER_LIST_KEYS = { 'f', 'l', 'c' }

--- Items of the entries that are arrays: description and type.
local FIXED_ARRAY_ENTRIES = {
  replacement_string = { { ':s replacement string', 'bin' } },
  history_entry = {
    { 'history type', 'histtype' },
    { 'contents', 'bin' },
    { 'separator', 'intchar' },
  },
  variable = { { 'name', 'bin' }, { 'value', 'any' } },
}

local ENUMS = {
  histtype = { CMD = 0, SEARCH = 1, EXPR = 2, INPUT = 3, DEBUG = 4 },
  regtype = { CHARACTERWISE = 0, LINEWISE = 1, BLOCKWISE = 2 },
}

local REV_ENUMS = {} ---@type table<string, table<integer, string>>
local ENUM_NAMES = {} ---@type table<string, integer> All enum names, for parse_value().
for enum, values in pairs(ENUMS) do
  REV_ENUMS[enum] = {}
  for k, v in pairs(values) do
    REV_ENUMS[enum][v] = k
    ENUM_NAMES[k] = v
  end
end

--- Marks a required key.
local REQUIRED = {}

--- Description, type and default of the standard map keys.
local STANDARD_KEYS = {
  sm = { 'magic value', 'boolean', TRUE },
  sc = { 'smartcase value', 'boolean', FALSE },
  sl = { 'has line offset', 'boolean', FALSE },
  se = { 'place cursor at end', 'boolean', FALSE },
  so = { 'offset value', 'integer', int(0) },
  su = { 'is last used', 'boolean', TRUE },
  ss = { 'is :s pattern', 'boolean', FALSE },
  sh = { 'v:hlsearch value', 'boolean', FALSE },
  sp = { 'pattern', 'bin', REQUIRED },
  sb = { 'search backward', 'boolean', FALSE },
  rt = { 'type', 'regtype', int(ENUMS.regtype.CHARACTERWISE) },
  rw = { 'block width', 'uint', int(0) },
  rc = { 'contents', 'binarray', REQUIRED },
  ru = { 'is_unnamed', 'boolean', FALSE },
  n = { 'name', 'intchar', int(('"'):byte()) },
  l = { 'line number', 'uint', int(1) },
  c = { 'column', 'uint', int(0) },
  f = { 'file name', 'bin', REQUIRED },
}

local REQUIRES_NAME = { local_mark = true, global_mark = true, register = true }

local TIME_FORMAT = '%Y-%m-%dT%H:%M:%S'

--- Timestamps by their formatted text, to write back the exact value that was listed.
local time_cache = {} ---@type table<string, nvim.shada.Value>

--- @param ts nvim.shada.Value
--- @return string
local function strftime(ts)
  local text = os.date(TIME_FORMAT, tonumber(ts.v)) --[[@as string]]
  time_cache[text] = ts
  return text
end

--- @param text string
--- @return nvim.shada.Value
local function strptime(text)
  if time_cache[text] then
    return time_cache[text]
  end
  local y, mo, d, h, mi, s = text:match('^(%d+)%-(%d+)%-(%d+)T(%d+):(%d+):(%d+)$')
  local ts = os.time({
    year = assert(tonumber(y)) --[[@as integer]],
    month = assert(tonumber(mo)) --[[@as integer]],
    day = assert(tonumber(d)) --[[@as integer]],
    hour = assert(tonumber(h)) --[[@as integer]],
    min = assert(tonumber(mi)) --[[@as integer]],
    sec = assert(tonumber(s)) --[[@as integer]],
  })
  return int(ts)
end

--- Checks that {val} matches {typ}.
--- @param typ string
--- @param val nvim.shada.Value
--- @return string? # Error message, nil if it matches.
local function check_type(typ, val)
  local vtype = val.t
  if vtype == typ then
    return nil
  end
  if ENUMS[typ] then
    local msg = check_type('uint', val)
    if msg then
      return msg
    end
    if type(val.v) ~= 'number' or not REV_ENUMS[typ][val.v] then
      local items = {} ---@type string[]
      for v, name in pairs(REV_ENUMS[typ]) do
        items[#items + 1] = ('%d (%s)'):format(v, name)
      end
      table.sort(items)
      return 'Unexpected enum value: expected one of ' .. table.concat(items, ', ')
    end
    return nil
  elseif typ == 'uint' then
    if vtype ~= 'integer' then
      return 'Expected integer'
    elseif not is_uint(val) then
      return 'Value is negative'
    end
    return nil
  elseif typ == 'bin' then
    if vtype ~= 'string' then
      return 'Expected binary string'
    elseif val.v:find('\0', 1, true) then
      return 'Expected no NUL bytes'
    end
    return nil
  elseif typ == 'intchar' then
    return check_type('uint', val)
  elseif typ == 'binarray' then
    if vtype ~= 'array' then
      return 'Expected array value'
    end
    for _, item in
      ipairs(val.v --[[@as nvim.shada.Value[] ]])
    do
      if item.t ~= 'string' then
        return 'Expected array of binary strings'
      end
    end
    for _, item in
      ipairs(val.v --[[@as nvim.shada.Value[] ]])
    do
      if item.v:find('\0', 1, true) then
        return 'Expected no NUL bytes'
      end
    end
    return nil
  elseif typ == 'boolean' then
    return 'Expected boolean'
  elseif typ == 'integer' then
    return 'Expected integer'
  elseif typ == 'any' then
    return nil
  end
  return 'Internal error: unknown type ' .. typ
end

--- Formats {v}, with the names of enum values and character literals for {typ}.
--- @param typ string|integer
--- @param v nvim.shada.Value
--- @return string
local function shada_string(typ, v)
  local n = v.t == 'integer' and type(v.v) == 'number' and v.v or nil ---@type number?
  if n and ENUMS[typ] and REV_ENUMS[typ][n] then
    return REV_ENUMS[typ][n]
  elseif n and typ == 'intchar' and n >= 0 and n <= 127 then
    if n >= 32 and n <= 126 then
      return "'" .. string.char(n --[[@as integer]]) .. "'"
    end
    return "'\\" .. n .. "'"
  end
  return fmt_value(v)
end

--- @param s string
--- @param width integer
--- @return string
local function pad(s, width)
  return s .. (' '):rep(width - #s)
end

--- Lists a map entry.
--- @param dict table<string, nvim.shada.Value>
--- @param default_keys string[]
--- @param name string
--- @return string[]
local function convert_map(dict, default_keys, name)
  local ret = {} ---@type string[]
  local keys = vim.list_extend({}, default_keys) ---@type string[]
  local extra = vim.tbl_keys(dict)
  table.sort(extra)
  for _, k in ipairs(extra) do
    if not vim.list_contains(keys, k) then
      keys[#keys + 1] = k
    end
  end
  local max_key_len = 3 ---@type integer
  local max_desc_len = 0 ---@type integer
  local descriptions = {} ---@type [string, string|0, any][]
  for i, k in ipairs(keys) do
    descriptions[i] = STANDARD_KEYS[k] or { '', 0, 0 }
    max_key_len = math.max(max_key_len, #k)
    max_desc_len = math.max(max_desc_len, #descriptions[i][1])
  end
  local key_header = 'Key' .. ('_'):rep(max_key_len - 3)
  if max_desc_len == 0 then
    ret[#ret + 1] = ('  %% %s  Value'):format(key_header)
  else
    max_desc_len = math.max(max_desc_len, #'Description') --[[@as integer]]
    local desc_header = 'Description' .. ('_'):rep(max_desc_len - #'Description')
    ret[#ret + 1] = ('  %% %s  %s  Value'):format(key_header, desc_header)
  end
  local msg ---@type string?
  for i, key in ipairs(keys) do
    local description, typ, default = unpack(descriptions[i])
    if name ~= 'local_mark' and key == 'n' then
      default = REQUIRED
    end
    local value = dict[key] or default
    if key == 'n' and not REQUIRES_NAME[name] and value == REQUIRED then
      -- Optional name missing: nothing to list.
    elseif value == REQUIRED then
      ret[#ret + 1] = '  # Required key missing: ' .. key
    elseif max_desc_len == 0 then
      ret[#ret + 1] = '  + ' .. pad(key, max_key_len) .. '  ' .. fmt_value(value)
    else
      local is_default = value == default
        or (
          type(default) == 'table'
          and default.t == 'integer'
          and value.t == 'integer'
          and type(value.v) == 'number'
          and value.v == default.v
        )
      if typ ~= 0 and not is_default then
        msg = check_type(typ --[[@as string]], value)
        if msg then
          ret[#ret + 1] = '  # ' .. msg
        end
      end
      local strval = shada_string(typ, value)
      if value.t == 'array' and not msg then
        local shift = 2 + 2 + max_key_len + 2 + max_desc_len + 2 ---@type integer
        if shift + api.nvim_strwidth(strval) > 80 then
          strval = '@'
        end
      end
      ret[#ret + 1] = '  + '
        .. pad(key, max_key_len)
        .. '  '
        .. pad(description, max_desc_len)
        .. '  '
        .. strval
      if strval == '@' then
        for _, item in
          ipairs(value.v --[[@as nvim.shada.Value[] ]])
        do
          ret[#ret + 1] = '  | - ' .. fmt_value(item)
        end
      end
    end
  end
  return ret
end

--- @class (private) nvim.shada.Entry
--- @field type nvim.shada.Value
--- @field timestamp nvim.shada.Value
--- @field length nvim.shada.Value
--- @field data nvim.shada.Value

--- Lists one entry.
--- @param entry nvim.shada.Entry
--- @return string[]
local function convert_entry(entry)
  local typ = entry.type.v
  local name ---@type string
  if ffi.istype(uint64_t, typ) and typ > INT64_MAX then
    name = 'unknown_(' .. fmt_int(typ) .. ')'
  else
    local known = type(typ) == 'number' and ENTRY_NAMES[
      typ --[[@as integer]]
    ] or nil
    name = known or ('unknown_(0x%x)'):format(typ)
  end
  local title = name:sub(1, 1):upper() .. name:sub(2):gsub('_', ' ')
  local ret = { ('%s with timestamp %s:'):format(title, strftime(entry.timestamp)) }
  local data = entry.data

  --- @param what string
  local function unexpected(what)
    ret[#ret + 1] = ('  # Unexpected type: %s instead of %s'):format(data.t, what)
    ret[#ret + 1] = '  = ' .. fmt_value(data)
    return ret
  end

  if name:match('^unknown_%(.*%)$') then
    ret[#ret + 1] = '  = ' .. fmt_value(data)
  elseif FIXED_ARRAY_ENTRIES[name] then
    if data.t ~= 'array' then
      return unexpected('array')
    end
    local fixed = FIXED_ARRAY_ENTRIES[name]
    local max_desc_len = #'Description'
    for _, item in ipairs(fixed) do
      max_desc_len = math.max(max_desc_len, #item[1])
    end
    ret[#ret + 1] = '  @ ' .. 'Description' .. ('_'):rep(max_desc_len - #'Description') .. '  Value'
    local not_search = name == 'history_entry'
      and not (data.v[1] and is_int(data.v[1], ENUMS.histtype.SEARCH))
    for i, value in
      ipairs(data.v --[[@as nvim.shada.Value[] ]])
    do
      local item = fixed[i] or { '', 0 } ---@type [string, string|0]
      local desc, ityp = item[1], item[2] --[[@as string|0]]
      if i == 3 and not_search then
        desc, ityp = '', 0
      end
      if ityp ~= 0 then
        local msg = check_type(ityp --[[@as string]], value)
        if msg then
          ret[#ret + 1] = '  # ' .. msg
        end
      end
      ret[#ret + 1] = '  - ' .. pad(desc, max_desc_len) .. '  ' .. shada_string(ityp, value)
    end
    if #data.v < #fixed and not (not_search and #data.v == 2) then
      ret[#ret + 1] = '  # Expected more elements in list'
    end
  elseif MAP_ENTRIES[name] then
    if data.t ~= 'map' then
      return unexpected('map')
    end
    local dict = plain_map(data.v)
    if not dict then
      ret[#ret + 1] = '  # Entry is a special dict which is unexpected'
      ret[#ret + 1] = '  = ' .. fmt_value(data)
      return ret
    end
    vim.list_extend(ret, convert_map(dict, MAP_ENTRIES[name], name))
  elseif name == 'buffer_list' then
    if data.t ~= 'array' then
      return unexpected('array')
    end
    local dicts = {} ---@type table<string, nvim.shada.Value>[]
    for i, item in
      ipairs(data.v --[[@as nvim.shada.Value[] ]])
    do
      dicts[i] = item.t == 'map' and plain_map(item.v) or nil
      if not dicts[i] then
        ret[#ret + 1] = '  # Expected array of maps'
        ret[#ret + 1] = '  = ' .. fmt_value(data)
        return ret
      end
    end
    for i, dict in ipairs(dicts) do
      if i > 1 then
        ret[#ret + 1] = ''
      end
      vim.list_extend(ret, convert_map(dict, BUFFER_LIST_KEYS, name))
    end
  end
  return ret
end

local ENTRY_KEYS = { 'type', 'timestamp', 'length', 'data' }

--- Groups decoded values into entries.
--- @param values nvim.shada.Value[]
--- @return nvim.shada.Entry[]
local function to_entries(values)
  local ret = {} ---@type nvim.shada.Entry[]
  for first = 1, #values, 4 do
    local n = #ret + 1
    for k = 1, 3 do
      local key, v = ENTRY_KEYS[k], values[first + k - 1]
      if v and not is_uint(v) then
        error(
          ('not-uint:Entry %d has %s element which is not an unsigned integer'):format(n, key),
          0
        )
      elseif key == 'type' and v and v.v == 0 then
        error(('zero-uint:Entry %d has %s element which is zero'):format(n, key), 0)
      end
    end
    if not values[first + 3] then
      error(('incomplete:Entry %d has no data'):format(n), 0)
    end
    local typ, timestamp, length, data =
      values[first], values[first + 1], values[first + 2], values[first + 3]
    ---@cast typ -?
    ---@cast timestamp -?
    ---@cast length -?
    ---@cast data -?
    ret[n] = { type = typ, timestamp = timestamp, length = length, data = data }
  end
  return ret
end

--- Lists ShaDa data as text.
--- @param data string ShaDa file contents.
--- @return string[] lines
function M.get_strings(data)
  local values = {} ---@type nvim.shada.Value[]
  local pos = 1
  while pos <= #data do
    values[#values + 1], pos = decode(data, pos)
  end
  local ret = {} ---@type string[]
  for _, entry in ipairs(to_entries(values)) do
    vim.list_extend(ret, convert_entry(entry))
  end
  return ret
end

--- Parses the lines of one listed entry.
--- @param lines string[]
--- @return nvim.shada.Entry
local function convert_strings(lines)
  local title, time =
    assert(lines[1]):match('^(.-) with timestamp (%d%d%d%d%-%d%d%-%d%dT%d%d:%d%d:%d%d):$')
  if not title then
    error('invalid-header:Header has invalid format: ' .. lines[1], 0)
  end
  local name = title:sub(1, 1):lower() .. title:sub(2):gsub(' ', '_') ---@type string
  local etype ---@type nvim.shada.Value
  local edata ---@type nvim.shada.Value?
  local empty_default = NIL
  if name:match('^unknown_%(.*%)$') then
    local num = name:sub(10, -2)
    etype = int(assert(tonumber(num) or tonumber(num:lower():gsub('^0x', ''), 16)))
  elseif ENTRY_TYPES[name] then
    etype = int(ENTRY_TYPES[name])
    if MAP_ENTRIES[name] then
      empty_default = { t = 'map', v = {} }
    elseif FIXED_ARRAY_ENTRIES[name] or name == 'buffer_list' then
      empty_default = { t = 'array', v = {} }
    end
  else
    error('invalid-type:Unknown type ' .. name, 0)
  end
  local timestamp = strptime(assert(time))

  local i = 2
  while i <= #lines do
    local line = assert(lines[i])
    local kind = line:sub(3, 3)
    local data ---@type nvim.shada.Value
    if kind == '=' then
      data = parse_value(line:sub(5), ENUM_NAMES)
      i = i + 1
    elseif kind == '%' then
      if name == 'buffer_list' and not edata then
        edata = { t = 'array', v = {} }
      end
      local key_hdr, desc_hdr = line:match('^  %% (Key_*)(  Description_*)  Value')
      if not key_hdr then
        key_hdr, desc_hdr = line:match('^  %% (Key_*)()  Value'), ''
      end
      if not key_hdr then
        error('invalid-map-header:Invalid mapping header: ' .. line, 0)
      end
      local key_len, desc_skip_len = #key_hdr, #desc_hdr
      i = i + 1
      data = { t = 'map', v = {} }
      while i <= #lines and assert(lines[i]):sub(3, 3) == '+' do
        local l = assert(lines[i]):sub(5)
        i = i + 1
        local key = l:sub(1, key_len):gsub(' *$', '')
        local strval = l:sub(key_len + desc_skip_len + 3)
        local val ---@type nvim.shada.Value
        if strval == '@' then
          val = { t = 'array', v = {} }
          while i <= #lines and assert(lines[i]):sub(3, 3) == '|' do
            local item = assert(lines[i])
            if item:sub(5, 5) ~= '-' then
              error('invalid-array:Expected hyphen-minus at column 5: ' .. item, 0)
            end
            table.insert(val.v, parse_value(item:sub(6), ENUM_NAMES))
            i = i + 1
          end
        else
          val = parse_value(strval, ENUM_NAMES)
        end
        local std = STANDARD_KEYS[key]
        if not (std and std[3] ~= REQUIRED and equal(std[3], val)) then
          table.insert(data.v, { str(key), val })
        end
      end
    elseif kind == '@' then
      local desc_hdr = line:match('^  @ (Description_*  )Value')
        or line:match('^  @ ()Value') and ''
      if not desc_hdr then
        error('invalid-array-header:Invalid array header: ' .. line, 0)
      end
      i = i + 1
      data = { t = 'array', v = {} }
      while i <= #lines and assert(lines[i]):sub(3, 3) == '-' do
        table.insert(data.v, parse_value(assert(lines[i]):sub(5 + #desc_hdr), ENUM_NAMES))
        i = i + 1
      end
    else
      error('invalid-line:Unrecognized line: ' .. line, 0)
    end
    if not edata then
      edata = data
    elseif edata.t == 'array' then
      table.insert(edata.v, data)
    else
      edata = { t = 'array', v = { edata, data } }
    end
  end
  edata = edata or empty_default
  return { type = etype, timestamp = timestamp, length = int(#dump(edata)), data = edata }
end

--- Parses a listing into entries.
--- @param lines string[]
--- @return nvim.shada.Entry[]
local function strings_to_entries(lines)
  local groups = {} ---@type string[][]
  for _, line in ipairs(lines) do
    if not line:match('^%s*#') and not line:match('^%s*$') then
      if line:sub(1, 1) ~= ' ' then
        groups[#groups + 1] = {}
      end
      if not groups[#groups] then
        error('invalid-header:Header has invalid format: ' .. line, 0)
      end
      table.insert(groups[#groups], line)
    end
  end
  local ret = {} ---@type nvim.shada.Entry[]
  for i, group in ipairs(groups) do
    ret[i] = convert_strings(group)
  end
  return ret
end

--- Converts a listing back to ShaDa data.
--- @param lines string[]
--- @return string data ShaDa file contents.
function M.get_binstrings(lines)
  local entries = strings_to_entries(lines)
  if vim.g['shada#keep_old_header'] == 0 or vim.g['shada#keep_old_header'] == false then
    entries = vim.tbl_filter(function(e)
      return not is_int(e.type, ENTRY_TYPES.header)
    end, entries)
  end
  local add_header = vim.g['shada#add_own_header']
  if add_header ~= 0 and add_header ~= false then
    local data = {
      t = 'map',
      v = {
        { str('generator'), str('shada.vim', true) },
        { str('version'), int(vim.v.version) },
      },
    }
    table.insert(entries, 1, {
      type = int(ENTRY_TYPES.header),
      timestamp = int(os.time()),
      length = int(#dump(data)),
      data = data,
    })
  end
  local out = {} ---@type string[]
  for _, e in ipairs(entries) do
    encode(e.type, out)
    encode(e.timestamp, out)
    encode(e.length, out)
    encode(e.data, out)
  end
  return table.concat(out)
end

return M
