-- Deferred startup of treesitter and LSP.
--
-- Closing nvim right after opening it (`git commit --amend`, any $EDITOR
-- prompt, a quick peek) can hang when LSP servers and treesitter work are
-- still starting up. Everything that starts those is held back until
-- `delay` ms after VimEnter and released through `User DeferredReady`:
--
--   - lazy specs use `event = 'User DeferredReady'`
--   - `vim.treesitter.start()` is a no-op until then (core ftplugins for
--     lua/markdown/help/query call it directly on FileType)
--   - once ready, FileType is fired again for every loaded buffer so
--     FileType driven code attaches to buffers opened before that point
--
-- Delay:
--   - `$NVIM_DEFER_MS` when set (0 disables the delay)
--   - 0 when headless (`--headless`)
--   - 2000 otherwise
--
-- With a delay of 0 `DeferredReady` fires as soon as lazy.nvim is set up
-- (see `on_plugins_ready`) so headless runs and `-c` commands get
-- treesitter and LSP like before.

local M = {}

---@return boolean
local function is_headless()
  return vim.list_contains(vim.v.argv, '--headless')
end

---@return integer
local function get_delay()
  local env = tonumber(vim.env.NVIM_DEFER_MS)
  if env then
    return math.max(0, math.floor(env))
  end
  return is_headless() and 0 or 2000
end

M.delay = get_delay()
M.ready = false
M.event = 'DeferredReady'

-- Gate vim.treesitter.start until ready. FileType is replayed on ready,
-- which calls it again through ftplugins / treesitter-modules.
local ts_start = vim.treesitter.start
---@diagnostic disable-next-line: duplicate-set-field
vim.treesitter.start = function(...)
  if M.ready then
    return ts_start(...)
  end
end

---Fire FileType again for every loaded buffer that has a filetype.
local function replay_filetype()
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    local ft = vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].filetype or ''
    local bt = vim.bo[buf].buftype
    -- Only file and help buffers: leave plugin/UI buffers (ui2 cmd/msg/pager,
    -- fzf, terminals, ...) alone.
    if ft ~= '' and ft ~= 'bigfile' and (bt == '' or bt == 'help') then
      vim.api.nvim_buf_call(buf, function()
        -- `pattern = ft` so FileType autocmds match against the filetype
        -- (with `buffer` they would match against the buffer name).
        pcall(vim.api.nvim_exec_autocmds, 'FileType', { pattern = ft, modeline = false })
      end)
    end
  end
end

---Release deferred plugins. Safe to call more than once.
function M.fire()
  if M.ready or vim.v.exiting ~= vim.NIL then
    return
  end

  M.ready = true
  vim.g.deferred_ready = true
  -- lazy.nvim loads every spec with `event = 'User DeferredReady'`
  vim.api.nvim_exec_autocmds('User', { pattern = M.event, modeline = false })

  -- Nothing to replay when fired during startup (no buffers loaded yet).
  -- `vim.lsp.enable()` already attaches loaded buffers by itself.
  if vim.v.vim_did_enter == 1 then
    replay_filetype()
  end
end

---Run `callback` once ready (right away if already ready).
---@param callback fun()
function M.on_ready(callback)
  if M.ready then
    callback()
    return
  end
  vim.api.nvim_create_autocmd('User', {
    pattern = M.event,
    once = true,
    callback = function()
      callback()
    end,
  })
end

---Call after lazy.nvim setup. Without a delay, fire right away so
---`-c` commands and headless runs see treesitter and LSP.
function M.on_plugins_ready()
  if M.delay == 0 then
    M.fire()
  end
end

vim.api.nvim_create_autocmd('VimEnter', {
  group = vim.api.nvim_create_augroup('DeferredReady', { clear = true }),
  once = true,
  desc = 'Release deferred treesitter/LSP startup',
  callback = function()
    if M.ready then
      return
    end
    if M.delay == 0 then
      vim.schedule(M.fire)
    else
      vim.defer_fn(M.fire, M.delay)
    end
  end,
})

return M
