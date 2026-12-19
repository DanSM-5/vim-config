---@module 'markview'

return {
  setup = function ()
    -- Toggle :Markview

    ---@type markview.config
    local config = {
      preview = {
        enable = vim.g.is_termux == 1,
        icon_provider = 'internal',
      },
    }

    require('markview').setup(config)
    require('markview.extras.checkboxes').setup()

    -- Loaded on `User DeferredReady`, after markdown buffers may already be
    -- open. Its lazy-load hook runs before this setup(), so (re)attach here
    -- and apply the preview state from the config above.
    local actions = require('markview.actions')
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
      if vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].filetype == 'markdown' then
        actions.attach(buf) -- no-op when already attached
        if config.preview.enable then
          actions.enable(buf)
        else
          actions.disable(buf)
        end
      end
    end
  end,
}

