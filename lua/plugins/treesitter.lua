---@module 'lazy'
---@module 'treesitter-context'

---@type LazyPluginSpec|LazyPluginSpec[]
return {
  {
    'nvim-treesitter/nvim-treesitter',
    branch = 'main',
    -- Loaded as a dependency of the deferred specs below or by its commands
    lazy = true,
    cmd = { 'TSInstall', 'TSInstallFromGrammar', 'TSUpdate', 'TSUninstall', 'TSLog' },
    build = ':TSUpdate',
    opts = {},
    -- config = function()
    --   require('config.treesitter').setup()
    -- end,
  },
  {
    'nvim-treesitter/nvim-treesitter-textobjects',
    branch = 'main',
    event = 'User DeferredReady',
    dependencies = {
      'nvim-treesitter/nvim-treesitter',
    },
    config = function()
      require('config.treesitter_textobjects').setup()
    end,
  },
  {
    'nvim-treesitter/nvim-treesitter-context',
    event = 'User DeferredReady',
    dependencies = {
      'nvim-treesitter/nvim-treesitter',
    },
    ---@type TSContext.UserConfig
    opts = {
      enable = true,
      max_lines = 7,
      min_window_height = 15,
    },
  },
  {
    'MeanderingProgrammer/treesitter-modules.nvim',
    event = 'User DeferredReady',
    dependencies = {
      'nvim-treesitter/nvim-treesitter',
    },
    config = function ()
      require('config.treesitter_modules').setup()
    end
  },
  {
    event = 'User DeferredReady',
    'CKolkey/ts-node-action',
    dependencies = {
      'nvim-treesitter/nvim-treesitter',
    },
    opts = {},
  },
}
