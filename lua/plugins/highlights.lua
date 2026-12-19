return {
  {
    'brenoprata10/nvim-highlight-colors',
    event = 'VeryLazy',
    config = function ()
      require('config.nvim_hl_colors').setup()
    end
  },
  {
    'OXY2DEV/helpview.nvim',
    event = 'User DeferredReady',
    dependencies = {
      'nvim-treesitter/nvim-treesitter',
    },
    config = function ()
      -- Loaded after VimEnter: do what its VimEnter (highlight groups) and
      -- BufEnter (attach) autocmds would have done for what is already open.
      require('helpview.highlights').setup()
      vim.g.__helpview_hl_group_map = vim.api.nvim_get_hl(0, {})

      local helpview = require('helpview')
      for _, buf in ipairs(vim.api.nvim_list_bufs()) do
        if
          vim.api.nvim_buf_is_loaded(buf)
          and vim.bo[buf].filetype == 'help'
          and helpview.can_attach(buf)
        then
          helpview.actions.attach(buf)
        end
      end
    end,
  },
  {
    'OXY2DEV/markview.nvim',
    -- Re-attaches loaded buffers in config.nvim_markview
    event = 'User DeferredReady',
    dependencies = {
      'nvim-treesitter/nvim-treesitter',
      'nvim-tree/nvim-web-devicons',
    },
    config = function ()
      require('config.nvim_markview').setup()
    end,
  },
  {
    'folke/todo-comments.nvim',
    event = 'VeryLazy',
    dependencies = { 'nvim-lua/plenary.nvim' },
    opts = {
      -- your configuration comes here
      -- or leave it empty to use the default settings
      -- refer to the configuration section below
    },
  },
}

