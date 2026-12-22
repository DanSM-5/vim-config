local BIG_FILE_SIZE = 1.5 * 1024 * 1024 -- 1.5MB
-- Minified/single line files are slow well below BIG_FILE_SIZE
local LONG_LINES_MIN_SIZE = 100 * 1024 -- 100KB, ignore small files
local LONG_LINES_AVERAGE = 1000 -- average bytes per line
local FILETYPE = 'bigfile'

---@param path string
---@param buf number
---@return boolean
local function is_big_file(path, buf)
  local size = vim.fn.getfsize(path)
  if size > BIG_FILE_SIZE then
    return true
  end
  return size > LONG_LINES_MIN_SIZE and size / vim.api.nvim_buf_line_count(buf) > LONG_LINES_AVERAGE
end

return {
  load = function()
    -- Disable certain features when opening large files
    local big_file = vim.api.nvim_create_augroup('BigFile', { clear = true })
    vim.filetype.add({
      pattern = {
        ['.*'] = {
          function(path, buf)
            return vim.bo[buf]
                and vim.bo[buf].filetype ~= FILETYPE
                and path
                and is_big_file(path, buf)
                and FILETYPE
              or nil
          end,
        },
      },
    })

    vim.api.nvim_create_autocmd({ 'FileType' }, {
      group = big_file,
      pattern = FILETYPE,
      ---Turn off features that affect working in big files
      ---@param evt { buf: number }
      callback = function(evt)
        local path = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(evt.buf), ':p:~:.')
        vim.notify(('Warnging: Big file detected: "%s"'):format(path), vim.log.levels.WARN)

        -- Detach gitsigns
        local ok_signs, signs = pcall(require, 'gitsigns.attach')
        if ok_signs then
          signs.detach(evt.buf)
        end

        vim.api.nvim_buf_call(evt.buf, function()
          -- Disable treesitter (`:TSBufDisable` does not exist on the
          -- nvim-treesitter `main` branch)
          vim.schedule(function()
            pcall(vim.treesitter.stop, evt.buf)
          end)
          -- vim.cmd('syntax off')
          local ft = vim.filetype.match({ buf = evt.buf }) or ''

          vim.schedule(function()
            pcall(function()
              vim.bo[evt.buf].syntax = ft
            end)
          end)

          -- Turn off all lsp clients in buffer
          local clients = vim.lsp.get_clients({ bufnr = evt.buf })
          for _, client in ipairs(clients) do
            pcall(vim.lsp.buf_detach_client, evt.buf, client.id)
          end
        end)

        -- vim.opt_local.foldmethod = 'manual'
        -- vim.opt_local.spell = false
        -- vim.schedule(function()
        --   vim.bo[ev.buf].syntax = vim.filetype.match({ buf = ev.buf }) or ''
        -- end)
      end,
    })
  end,
}
