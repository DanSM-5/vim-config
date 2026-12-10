-- Keeps multicursors visible over 'hlsearch' matches.
--
-- The builtin paints each cursor cell with an `MCursor` highlight, but the
-- search highlight is drawn above it, so cursors on a match are invisible.
-- Since `<C-n>` places every cursor on a match, this draws the cursor cell
-- again as an overlay (drawn above the search highlight) while 'hlsearch'
-- is showing. Cursors past the end of line are already overlays (builtin).

local api = vim.api

local M = {}

local ns = api.nvim_create_namespace('lib.cursors.render')
local cursors_ns = api.nvim_create_namespace('nvim.multicursor')
-- Selection-end cursors, shown instead during a Visual selection (builtin).
local visual_ns = api.nvim_create_namespace('nvim.multicursor.cursor')

---@param buf integer
---@return integer
local function display_ns(buf)
  if #api.nvim_buf_get_extmarks(buf, visual_ns, 0, -1, { limit = 1 }) > 0 then
    return visual_ns
  end
  return cursors_ns
end

local function on_win(_, _, buf, top, bot)
  if vim.v.hlsearch == 0 or not vim.o.hlsearch then
    return
  end
  local marks = api.nvim_buf_get_extmarks(buf, display_ns(buf), { top, 0 }, { bot + 1, 0 }, {})
  local last = api.nvim_buf_line_count(buf)
  for _, m in ipairs(marks) do
    local row, col = m[2], m[3]
    if row < last then -- Marks may be stale (undo/redo).
      local line = api.nvim_buf_get_lines(buf, row, row + 1, true)[1]
      local char = vim.fn.strpart(line, col, 1, 1)
      if char ~= '' then
        api.nvim_buf_set_extmark(buf, ns, row, col, {
          ephemeral = true,
          -- A <Tab> would be drawn as "^I": cover its first cell instead.
          virt_text = { { char == '\t' and ' ' or char, 'MCursor' } },
          virt_text_pos = 'overlay',
          priority = 4098, -- Above the builtin cursor highlight.
        })
      end
    end
  end
end

function M.enable()
  api.nvim_set_decoration_provider(ns, { on_win = on_win })
end

return M
