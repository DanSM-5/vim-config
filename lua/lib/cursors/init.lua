-- Multicursor keymaps on top of the builtin multicursor (Nvim 0.13+,
-- `:h multicursor`), similar to vim-visual-multi.
--
-- Matches use the last search pattern with offset `e`, so `n`/`N` move between
-- match ends without touching cursors, and `Q` toggles a cursor anywhere.
--
-- Keymaps:
--   <M-n>        Start: search the word under the cursor (Visual: the selected
--                text) and go to its end. Again: leave a cursor and go to the
--                next match without a cursor (wraps around the buffer)
--   <M-N>        Like <M-n>, towards the previous match
--   <M-x>        Skip: remove the cursor here (if any), go to the next match
--   <M-X>        Skip towards the previous match
--   <C-Down>     Leave a cursor and move [count] lines down. Moving onto a
--                cursor removes it instead, so <C-Up> walks back (undo)
--   <C-Up>       Leave a cursor and move [count] lines up
--   \\A          Cursor on every match of the word (Visual: selected text)
--   <Esc>        Clear the cursors when there are any
--
-- Builtin keymaps (`:h mcursor`): `Q` toggle a cursor, `]C`/`[C` jump between
-- cursors, `gQ` restore the last cursors, `q=` follow mode, `zq` place
-- cursors with a motion, `g<C-A>` insert a counter, `<C-L>` clear.
--
-- Cursors on 'hlsearch' matches are drawn again as overlays (lib.cursors.render),
-- since the builtin cursor highlight is hidden under the search highlight.
--
-- Configuration (global variables, read when used):
--   g:lib_cursors_case        How matches treat case:
--                               'sensitive' (default) always match case
--                               'ignore'    never match case
--                               'option'    follow 'ignorecase'/'smartcase'
--   g:lib_cursors_highlights  Highlight definitions (`:h nvim_set_hl()`) by
--                             group, merged over the defaults below. Set a
--                             group to `false` to keep the colorscheme's, or
--                             the variable to `false` to keep all of them.
--                             Applied on setup and on |ColorScheme|.

local api = vim.api
local core = require('lib.cursors.core')

local M = {}

---Defaults, high contrast on one-dark (vim-visual-multi colors).
---@type table<string, vim.api.keyset.highlight>
M.default_highlights = {
  -- Cursor cell. Sets `fg` so text stays readable over 'hlsearch' matches.
  MCursor = { fg = '#dcdfe4', bg = '#39496e', ctermfg = 188, ctermbg = 239 },
  -- Per-cursor Visual selection.
  MCursorVisual = { fg = '#282c34', bg = '#61afef', ctermfg = 236, ctermbg = 75 },
}

function M.apply_highlights()
  local user = vim.g.lib_cursors_highlights
  if user == false then
    return
  end
  local groups = vim.tbl_extend('force', M.default_highlights, user or {})
  for name, def in pairs(groups) do
    if def then
      api.nvim_set_hl(0, name, def)
    end
  end
end

---@return boolean
function M.active()
  return core.active()
end

M.clear = core.clear

---Start the flow on {target}: make it the search pattern, go to its end.
---@param target lib.cursors.Target
local function start(target)
  core.disable_follow()
  core.set_search(target.pattern)
  core.set_cursor(target.pos)
end

---Leave a cursor at the current match and go to the next/previous match that
---has no cursor. Starts the flow when not on a match of the current pattern.
---@param forward boolean
function M.add_next(forward)
  local pos = core.cursor()
  local pattern = core.current_pattern()
  local matches = pattern and core.matches(pattern) or {}
  if not core.contains(matches, pos) then
    local target = core.target_word()
    if target then
      start(target)
    end
    return
  end
  core.disable_follow()
  core.add(pos)
  local next = core.next_match(matches, pos, forward, core.has)
  if not next then
    core.notify(('all %d matches have a cursor'):format(#matches))
    return
  end
  core.set_cursor(next)
end

---Remove the cursor here (if any) and go to the next/previous match.
---@param forward boolean
function M.skip(forward)
  local pos = core.cursor()
  core.remove(pos)
  local pattern = core.current_pattern()
  if not pattern then
    -- Not in a <M-n> flow: behave like `n`/`N` on the last search pattern.
    local ok, err = pcall(vim.cmd.normal, { forward and 'n' or 'N', bang = true })
    if not ok then
      core.notify(tostring(err):gsub('^.-:(E%d+)', '%1'), vim.log.levels.WARN)
    end
    return
  end
  local next = core.next_match(core.matches(pattern), pos, forward)
  if next then
    core.set_cursor(next)
  end
end

---Leave a cursor and move [count] lines down/up. When the destination already
---has a cursor, it is removed instead and no cursor is left behind, so
---<C-Up> after <C-Down> walks back and undoes the placement.
---@param down boolean
function M.add_line(down)
  local line = api.nvim_win_get_cursor(0)[1]
  local last = api.nvim_buf_line_count(0)
  local count = math.min(vim.v.count1, down and last - line or line - 1)
  if count <= 0 then
    return
  end
  core.disable_follow()
  local from = core.cursor()
  vim.cmd.normal({ count .. (down and 'j' or 'k'), bang = true })
  local to = core.cursor()
  if core.has(to) then
    -- Walking back over placed cursors: take them back instead of leaving
    -- a new one behind.
    core.remove(to)
  else
    core.add(from)
  end
end

---Place a cursor on every match of the word under the cursor (or the Visual
---selection). The primary cursor goes to the end of its own match.
---@param visual boolean
function M.add_all(visual)
  local target = visual and core.target_selection() or core.target_word()
  if not target then
    return
  end
  start(target)
  local matches = core.matches(target.pattern)
  local primary = core.cursor()
  for _, pos in ipairs(matches) do
    if pos[1] ~= primary[1] or pos[2] ~= primary[2] then
      core.add(pos)
    end
  end
  core.notify(('%d cursors'):format(#matches))
end

---Start the flow from the Visual selection.
function M.start_visual()
  local target = core.target_selection()
  if target then
    start(target)
  end
end

local function set_keymaps()
  local map = vim.keymap.set
  map('n', '<M-n>', function()
    M.add_next(true)
  end, { desc = '[Cursors] Add cursor and go to next match' })
  map('x', '<M-n>', M.start_visual, { desc = '[Cursors] Start from selection' })
  map('n', '<M-N>', function()
    M.add_next(false)
  end, { desc = '[Cursors] Add cursor and go to previous match' })
  map('n', '<M-x>', function()
    M.skip(true)
  end, { desc = '[Cursors] Remove cursor and go to next match' })
  map('n', '<M-X>', function()
    M.skip(false)
  end, { desc = '[Cursors] Remove cursor and go to previous match' })
  map('n', '<C-Down>', function()
    M.add_line(true)
  end, { desc = '[Cursors] Add cursor and move down' })
  map('n', '<C-Up>', function()
    M.add_line(false)
  end, { desc = '[Cursors] Add cursor and move up' })
  map('n', [[\\A]], function()
    M.add_all(false)
  end, { desc = '[Cursors] Add cursors on all matches of word' })
  map('x', [[\\A]], function()
    M.add_all(true)
  end, { desc = '[Cursors] Add cursors on all matches of selection' })
  map('n', '<Esc>', function()
    return core.active() and '<Cmd>lua require("lib.cursors").clear()<CR>' or '<Esc>'
  end, { expr = true, desc = '[Cursors] Clear cursors' })
end

function M.setup()
  if vim.fn.has('nvim-0.13.0') == 0 then
    return
  end
  M.apply_highlights()
  require('lib.cursors.render').enable()
  api.nvim_create_autocmd('ColorScheme', {
    group = api.nvim_create_augroup('lib.cursors', { clear = true }),
    desc = '[Cursors] Apply multicursor highlights',
    callback = M.apply_highlights,
  })
  set_keymaps()
end

return M
