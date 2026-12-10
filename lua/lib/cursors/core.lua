-- Cursor and search logic for `lib.cursors`, on top of the builtin multicursor
-- (Nvim 0.13+, `:h multicursor`). Cursors are extmarks in the
-- "nvim.multicursor" namespace (`:h mcursor-api`).
--
-- Positions are `{ row, col }`: 0-based row, 0-based byte column (extmark
-- coordinates). Matches are stored by the position of their last character,
-- which is where cursors are placed (search offset `/e`).

local api = vim.api

local M = {}

M.ns = api.nvim_create_namespace('nvim.multicursor')

---@alias lib.cursors.Pos [integer, integer]

---@param msg string
---@param level? integer
function M.notify(msg, level)
  vim.notify('[cursors] ' .. msg, level or vim.log.levels.INFO)
end

---@param buf? integer
---@return boolean
function M.active(buf)
  return #api.nvim_buf_get_extmarks(buf or 0, M.ns, 0, -1, { limit = 1 }) > 0
end

---@return lib.cursors.Pos
function M.cursor()
  local pos = api.nvim_win_get_cursor(0)
  return { pos[1] - 1, pos[2] }
end

---@param pos lib.cursors.Pos
function M.set_cursor(pos)
  api.nvim_win_set_cursor(0, { pos[1] + 1, pos[2] })
  -- Reveal the match if it is inside a closed fold.
  vim.cmd('normal! zv')
end

---@param pos lib.cursors.Pos
---@return integer[] ids
local function marks_at(pos)
  local marks = api.nvim_buf_get_extmarks(0, M.ns, pos, pos, {})
  return vim.tbl_map(function(m)
    return m[1]
  end, marks)
end

---@param pos lib.cursors.Pos
---@return boolean
function M.has(pos)
  return #marks_at(pos) > 0
end

---@param pos lib.cursors.Pos
function M.add(pos)
  if not M.has(pos) then
    api.nvim_buf_set_extmark(0, M.ns, pos[1], pos[2], {})
  end
end

---@param pos lib.cursors.Pos
function M.remove(pos)
  for _, id in ipairs(marks_at(pos)) do
    api.nvim_buf_del_extmark(0, M.ns, id)
  end
end

function M.clear()
  api.nvim_buf_clear_namespace(0, M.ns, 0, -1)
end

---Cursor-relative motions of the primary cursor must not move the other
---cursors while navigating matches (`:h 'follow'`).
function M.disable_follow()
  pcall(function()
    vim.bo.follow = false
  end)
end

---Case flag for a pattern built from {text}, from `g:lib_cursors_case`.
---@param text string
---@return string
local function case_flag(text)
  local mode = vim.g.lib_cursors_case or 'sensitive'
  if mode == 'ignore' then
    return [[\c]]
  elseif mode == 'option' then
    if vim.o.ignorecase and not (vim.o.smartcase and text:find('%u')) then
      return [[\c]]
    end
    return [[\C]]
  elseif mode ~= 'sensitive' then
    M.notify(('invalid g:lib_cursors_case %s, using "sensitive"'):format(vim.inspect(mode)), vim.log.levels.WARN)
  end
  return [[\C]]
end

---Byte length of the last character of {text}.
---@param text string
---@return integer
local function last_char_len(text)
  return #vim.fn.strcharpart(text, vim.fn.strchars(text) - 1)
end

---@class lib.cursors.Target
---@field pattern string Search pattern (very nomagic, explicit case flag).
---@field pos lib.cursors.Pos End of the match under the primary cursor.

---Whole-word pattern for the keyword under the cursor (like `*`).
---@return lib.cursors.Target?
function M.target_word()
  local pos = M.cursor()
  local line = api.nvim_get_current_line()
  -- Keyword that contains the cursor column (nothing if not on a keyword).
  local found = vim.fn.matchstrpos(line, [[\k*\%]] .. (pos[2] + 1) .. [[c\k\+]])
  local word, start = found[1], found[2]
  if word == '' then
    M.notify('no word under the cursor')
    return nil
  end
  return {
    pattern = [[\V]] .. case_flag(word) .. [[\<]] .. vim.fn.escape(word, [[\/]]) .. [[\>]],
    pos = { pos[1], start + #word - last_char_len(word) },
  }
end

---Literal pattern for the charwise Visual selection. Leaves Visual mode.
---@return lib.cursors.Target?
function M.target_selection()
  local mode = vim.fn.mode()
  local lines = vim.fn.getregion(vim.fn.getpos('v'), vim.fn.getpos('.'), { type = mode })
  vim.cmd.normal({ vim.keycode('<Esc>'), bang = true })
  if mode ~= 'v' or #lines ~= 1 or lines[1] == '' then
    M.notify('only single-line charwise selections are supported')
    return nil
  end
  local text = lines[1]
  local last = vim.fn.getpos("'>")
  return {
    pattern = [[\V]] .. case_flag(text) .. vim.fn.escape(text, [[\/]]),
    -- `'>` is on the first byte of the last selected character.
    pos = { last[2] - 1, last[3] - 1 },
  }
end

---All matches of {pattern} in the current buffer, sorted, as end positions.
---@param pattern string
---@return lib.cursors.Pos[]
function M.matches(pattern)
  local result = {} ---@type lib.cursors.Pos[]
  for _, m in ipairs(vim.fn.matchbufline('%', pattern, 1, '$')) do
    if m.text ~= '' then
      result[#result + 1] = { m.lnum - 1, m.byteidx + #m.text - last_char_len(m.text) }
    end
  end
  return result
end

---@param a lib.cursors.Pos
---@param b lib.cursors.Pos
---@return boolean
local function before(a, b)
  return a[1] < b[1] or (a[1] == b[1] and a[2] < b[2])
end

---@param a lib.cursors.Pos
---@param b lib.cursors.Pos
---@return boolean
local function same(a, b)
  return a[1] == b[1] and a[2] == b[2]
end

---Next match after {from} in {direction}, wrapping around the buffer.
---@param matches lib.cursors.Pos[]
---@param from lib.cursors.Pos
---@param forward boolean
---@param skip? fun(pos: lib.cursors.Pos): boolean Matches to skip.
---@return lib.cursors.Pos?
function M.next_match(matches, from, forward, skip)
  local n = #matches
  if n == 0 then
    return nil
  end
  -- Index of the first candidate in {direction} (before wrapping).
  local first = forward and 1 or n
  for i = 1, n do
    local m = matches[i]
    if forward and before(from, m) then
      first = i
      break
    elseif not forward and before(m, from) then
      first = i
    end
  end
  if not forward and not before(matches[first], from) then
    first = n -- Nothing before {from}: wrap to the last match.
  end
  for k = 0, n - 1 do
    local i = forward and ((first - 1 + k) % n + 1) or ((first - 1 - k) % n + 1)
    local m = matches[i]
    if not same(m, from) and not (skip and skip(m)) then
      return m
    end
  end
  return nil
end

---@param matches lib.cursors.Pos[]
---@param pos lib.cursors.Pos
---@return boolean
function M.contains(matches, pos)
  for _, m in ipairs(matches) do
    if same(m, pos) then
      return true
    end
  end
  return false
end

---Makes {pattern} the last search pattern with offset `e`, so `n`/`N` jump to
---match ends too, and highlights the matches ('hlsearch'). The view is kept.
---@param pattern string
function M.set_search(pattern)
  local view = vim.fn.winsaveview()
  -- A search command is the only way to set the offset. Assigning `@/` would
  -- reset it, so only do that if the search fails.
  local ok = pcall(vim.api.nvim_command, 'silent keepjumps normal! /' .. pattern .. '/e\r')
  vim.fn.winrestview(view)
  if not ok or vim.fn.getreg('/') ~= pattern then
    vim.fn.setreg('/', pattern)
  end
  vim.v.hlsearch = 1
  vim.b.lib_cursors_pattern = pattern
end

---Pattern of the running `<M-n>` flow, if it is still the last search pattern.
---@return string?
function M.current_pattern()
  local pattern = vim.b.lib_cursors_pattern
  if pattern and pattern == vim.fn.getreg('/') then
    return pattern
  end
  return nil
end

return M
