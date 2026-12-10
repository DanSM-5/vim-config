require('shared.treesitter').load()
require('shared.autocmd')
require('shared.commands')
require('shared.big_files').load()
require('shared.maps').load()
require('shared.configs')
-- Multicursor keymaps on the builtin 0.13 multicursor (`:h lib-cursors`).
-- Replaces vim-visual-multi in Neovim. Does nothing before 0.13.
require('lib.cursors').setup()
require('config.lib_image').setup()
-- require('debugger').setup()
