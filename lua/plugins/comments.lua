return {
  {
    'numToStr/Comment.nvim',
    -- ts-context-commentstring requires nvim-treesitter when loaded.
    -- Builtin `gc` commenting works until then.
    event = 'User DeferredReady',
    dependencies = {
      'JoosepAlviste/nvim-ts-context-commentstring',
    },
    config = function ()
      require('config.nvim_comments').setup()
    end
  }
}
