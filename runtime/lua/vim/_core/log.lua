local M = {}

--- Checks that the logfile is accessible.
function M.check_log_file()
  if vim.api.nvim_get_mode().mode:sub(1, 1) == 'c' then -- Ex mode
    return
  end

  local wanted = vim.env.__NVIM_LOG_FILE_WANT
  if not wanted then
    return
  end

  local actual = vim.env.NVIM_LOG_FILE

  local msg --[[@type string]]
  if not actual or actual == '' then
    msg = ('log: %q not accessible, logging disabled (stderr)'):format(wanted)
  elseif actual ~= wanted then
    msg = ('log: %q not accessible, logging to: %q'):format(wanted, actual)
  else
    return
  end

  vim.defer_fn(function()
    vim.notify(msg, vim.log.levels.WARN)
  end, 100)
end

return M
