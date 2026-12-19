-- enable cache loader
vim.loader.enable()

require('nvimstart')
require('config.lazy')
-- Fire `User DeferredReady` right away when there is no delay (headless)
require('shared.deferred').on_plugins_ready()
-- Ignored device specific config
pcall(require, 'local')

