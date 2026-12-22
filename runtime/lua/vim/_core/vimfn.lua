-- Lua implementations of "vimfn" builtin functions (via `func_lua`).
--
-- Functions defined here are pure Lua, they don't have any explicit C impl, so they are named with
-- the "f_xx" convention, for discoverability.

local M = {}

--- Returns the hostname of the machine.
--- @return string
function M.f_hostname()
  return vim.uv.os_gethostname() or ''
end

--- Returns all environment variables as a dictionary.
--- @return table<string, string>
function M.f_environ()
  local env = vim.uv.os_environ() or {} ---@type table<string, string>
  return env
end

return M
