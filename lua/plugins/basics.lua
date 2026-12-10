---@module 'lazy'

---@type LazyPluginSpec[]
return {
  {
    -- Raplace text using motions and prevent saving replaced text
    -- Mapped to `cr` for motions
    'inkarkat/vim-ReplaceWithRegister',
    event = 'VeryLazy',
  },
  {
    -- Functions to copy to clipboard using motions
    'DanSM-5/vim-system-copy',
  },
  {
    -- Helper function to make functions/keymaps dot repeatable
    'tpope/vim-repeat',
  },
  {
    -- Add `Repeatable` command to improve vim-repeat ergonomics
    'kreskij/Repeatable.vim',
    dependencies = {
      'tpope/vim-repeat',
    },
    cmd = { 'Repeatable' },
  },
  {
    -- Allow move in camel case, snake case and kebab case
    'bkad/CamelCaseMotion',
    event = 'VeryLazy',
  },
  {
    -- Improve '*' and '#' functionality
    'haya14busa/vim-asterisk',
    event = 'VeryLazy',
  },
  {
    -- Request save file as sudo
    'lambdalisue/vim-suda',
    cmd = { 'SudaRead', 'SudaWrite' }
  },
  {
    -- Smooth scroll functions
    'psliwka/vim-smoothie',
    event = 'VeryLazy',
  },
  {
    -- Undotree UI
    'mbbill/undotree',
    lazy = true,
    keys = {
      { '<leader>u', '<cmd>UndotreeToggle<cr>', desc = '[Undotree]: Toggle Undotree' }
    },
    cmd = { 'UndotreeToggle', 'UndotreeShow' },
    -- config = function ()
    --   vim.keymap.set('n', '<leader>u', vim.cmd.UndotreeToggle, { desc = '[UndoTree] Toggle undo tree' })
    -- end
  },
  {
    -- Serve files similar to live-server in vscode
    'hat0uma/prelive.nvim',
    cmd = {
      'PreLiveGo',
      'PreLiveStatus',
      'PreLiveClose',
      'PreLiveCloseAll',
      'PreLiveLog',
    },
    config = function ()
      require('config.nvim_prelive').setup()
    end,
  },
  {
    -- Auto closing html/jsx tags
    'windwp/nvim-ts-autotag',
    ft = {
      'astro',
      'glimmer',
      'handlebars',
      'html',
      'javascript',
      'jsx',
      'markdown',
      'php',
      'rescript',
      'svelte',
      'tsx',
      'twig',
      'typescript',
      'vue',
      'xml',
    },
    config = function ()
      require('nvim-ts-autotag').setup({
        opts = {
          -- Defaults
          enable_close = true, -- Auto close tags
          enable_rename = true, -- Auto rename pairs of tags
          enable_close_on_slash = false, -- Auto close on trailing </
        },
      })
    end,
  },
  {
    -- split lines with different modes
    'wurli/split.nvim',
    keys = {
      'gs',
      'gss',
      'gS',
      'gSS'
     },
    opts = {},
  },
  {
    -- Add option to Diff changes with swap file
    'chrisbra/Recover.vim',
  }
}

