-- Must load first: gates treesitter/LSP startup behind `User DeferredReady`
require('shared.deferred')
require('shared.treesitter').load()
require('shared.autocmd')
require('shared.commands')
require('shared.big_files').load()
require('shared.maps').load()
require('shared.configs')
-- Multicursor keymaps on the builtin 0.13 multicursor (`:h lib-cursors`).
-- Replaces vim-visual-multi in Neovim. Does nothing before 0.13.
require('lib.cursors').setup()

-- Help tags for this config's doc/*.txt (`:h lib-cursors`, `:h eunuch`).
-- doc/tags is generated, not tracked: rebuild it when missing or stale.
do
  local doc = vim.fs.joinpath(vim.fn.stdpath('config') --[[@as string]], 'doc')
  if vim.fn.isdirectory(doc) == 1 then
    local tags = vim.uv.fs_stat(vim.fs.joinpath(doc, 'tags'))
    for name in vim.fs.dir(doc) do
      local stat = name:match('%.txt$') and vim.uv.fs_stat(vim.fs.joinpath(doc, name))
      if stat and (not tags or stat.mtime.sec >= tags.mtime.sec) then
        pcall(vim.cmd.helptags, vim.fn.fnameescape(doc))
        break
      end
    end
  end
end

require('config.lib_image').setup()
-- require('debugger').setup()
