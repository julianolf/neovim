-- Writes a compile_commands.json for clangd and other tools.
--
-- Usage: gen_compile_commands.lua <output> <directory> <flags and -I paths...> -- <files...>

local output = assert(arg[1])
local directory = assert(arg[2])

local flags = {} --- @type string[]
local files = {} --- @type string[]
local in_files = false
for i = 3, #arg do
  local a = arg[i]
  if a == '--' then
    in_files = true
  elseif in_files then
    files[#files + 1] = a
  elseif a ~= '' then
    flags[#flags + 1] = a
  end
end

--- @param s string
local function json_string(s)
  return '"'
    .. s:gsub('[%c"\\]', function(c)
      return string.format('\\u%04x', c:byte())
    end)
    .. '"'
end

local entries = {} --- @type string[]
for _, file in ipairs(files) do
  local args = { json_string('clang') }
  for _, f in ipairs(flags) do
    args[#args + 1] = json_string(f)
  end
  args[#args + 1] = json_string('-c')
  args[#args + 1] = json_string(file)
  entries[#entries + 1] = ('  {"directory": %s, "file": %s, "arguments": [%s]}'):format(
    json_string(directory),
    json_string(file),
    table.concat(args, ', ')
  )
end

local f = assert(io.open(output, 'w'))
f:write('[\n', table.concat(entries, ',\n'), '\n]\n')
f:close()
