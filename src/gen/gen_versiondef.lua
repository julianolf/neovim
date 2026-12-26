-- Writes auto/versiondef_git.h with the version string from `git describe`.
-- Runs on every build, so the string follows commits and the dirty state.
--
-- Usage: gen_versiondef.lua <output> <repo root> <base version, vX.Y.Z> [override]

local output, root, base, override = arg[1], arg[2], arg[3], arg[4]

--- @return string
local function version()
  if override and override ~= '' then
    return override
  end
  local cmd = ('git -C %q --git-dir .git describe --dirty --match "v*.*.*" 2>/dev/null'):format(
    root
  )
  local pipe = io.popen(cmd)
  local describe = pipe and (pipe:read('*a') or ''):gsub('%s+$', '') or ''
  if pipe then
    pipe:close()
  end
  -- <tag>-<height>-g<hash>[-dirty]
  local height, hash, dirty = describe:match('^v[%d.]+%-(%d+)%-(g%x+)(%-?%a*)$')
  if not height then
    return base
  end
  return ('%s-dev-%s+%s%s'):format(base, height, hash, dirty)
end

local f = assert(io.open(output, 'w'))
f:write(('#define NVIM_VERSION_MEDIUM "%s"\n#define NVIM_VERSION_BUILD "zig"\n'):format(version()))
f:close()
