if vim.g.loaded_2html_plugin ~= nil then
  return
end
vim.g.loaded_2html_plugin = true

vim.api.nvim_create_user_command('TOhtml', function(args)
  local outfile = args.args ~= '' and args.args or vim.api.nvim_tempname() .. '.html'
  local html = require('tohtml').tohtml(0, { range = { args.line1, args.line2 } })
  local f = assert(io.open(outfile, 'w'))
  f:write(table.concat(html, '\n'), '\n')
  f:close()
  vim.cmd.split(outfile)
  vim.bo.filetype = 'html'
end, { bar = true, nargs = '?', range = '%', complete = 'file' })
