-- NOTE: Do NOT set. It is a mess with some windows like fzf floating window
-- if vim.fn.exists('&winborder') == 1 then
--   vim.o.winborder = 'rounded'
-- end

vim.o.emoji = true

if vim.fn.has('nvim-0.12.0') == 1 then
  -- enable UI2
  local has_013 = vim.fn.has('nvim-0.13.0') == 1
  if has_013 then
    -- 0.13 moved `msg.cmd.height` and `msg.msg.timeout` into 'messagesopt'.
    -- maxheight: max expanded cmdline height for messages (% of 'lines').
    -- timeout: time (ms) a message is visible in the message window.
    vim.opt.messagesopt:append({ 'maxheight:50', 'timeout:4000' })
  end
  require('vim._core.ui2').enable({
    enable = true,
    msg = { -- Options related to the message module.
      ---@type string|table<string, 'cmd'|'msg'|'pager'> Default message target
      ---or table mapping |ui-messages| kinds and triggers to a target.
      targets = 'cmd',
      -- Options related to messages in the cmdline window (pre 0.13).
      cmd = not has_013 and {
        height = 0.5, -- Maximum height while expanded for messages beyond 'cmdheight'.
      } or nil,
      dialog = { -- Options related to dialog window.
        height = 0.5, -- Maximum height.
      },
      msg = { -- Options related to msg window.
        height = 0.5, -- Maximum height.
        -- Time a message is visible in the message window (pre 0.13).
        timeout = not has_013 and 4000 or nil,
      },
      pager = { -- Options related to message window.
        height = 0.5, -- Maximum height.
      },
    },
  })
  -- Built-in plugins
  -- vim.cmd.packadd('nvim.difftool')
  -- vim.cmd.packadd('nvim.tohtml')
  -- vim.cmd.packadd('nvim.undotree')
end
