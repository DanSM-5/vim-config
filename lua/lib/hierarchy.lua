---@alias hierarchy.Direction
---| 'outcoming'
---| 'incoming'

local method = 'textDocument/prepareCallHierarchy'

local Hierarchy = {}

Hierarchy.reference_tree = {}
Hierarchy.depth = 3
Hierarchy.current_item = nil
---@type vim.async.Task?
Hierarchy.task = nil
Hierarchy.refs_buf = nil
Hierarchy.refs_ns = vim.api.nvim_create_namespace('function_references')
Hierarchy.line_data = {}
Hierarchy.expanded_nodes = {}

function Hierarchy.safe_call(fn, ...)
  local status, result = pcall(fn, ...)
  if not status then
    vim.schedule(function()
      vim.notify('Function call error (handled): ' .. tostring(result), vim.log.levels.DEBUG)
    end)
    return nil
  end
  return result
end

---@param item lsp.CallHierarchyItem
---@param parent_node table
local function create_reference_node(item, parent_node)
  --- Check if the item is an exact self-reference
  if
    item.name == parent_node.name
    and item.uri == parent_node.uri
    and item.selectionRange.start.line == parent_node.selectionRange.start.line
  then
    return nil
  end

  -- Return existing node if it exists
  local current_node = parent_node.references[item.name]
  if current_node then
    return current_node
  end

  current_node = {
    name = item.name,
    uri = item.uri,
    range = item.range,
    selectionRange = item.selectionRange,
    references = {},
    display = item.name
      .. ' ['
      .. vim.fn.fnamemodify(item.uri, ':t')
      .. ':'
      .. (item.selectionRange.start.line + 1)
      .. ']',
  }
  parent_node.references[item.name] = current_node

  return current_node
end

---@class hierarchy.Walk
---@field client vim.lsp.Client
---@field bufnr integer
---@field method vim.lsp.protocol.Method.ClientToServer.Request
---@field field 'to'|'from' Field of each call result that holds the next item
---@field depth integer Deepest level added to the tree (root is level 1)
---@field limit vim.async.Semaphore Caps the LSP requests in flight

---@type table<hierarchy.Direction, { method: string, field: 'to'|'from' }>
local CALLS = {
  outcoming = { method = 'callHierarchy/outgoingCalls', field = 'to' },
  incoming = { method = 'callHierarchy/incomingCalls', field = 'from' },
}

-- Max concurrent call-hierarchy requests sent to the server.
local MAX_REQUESTS = 8

---Send an LSP request and suspend the current task until it answers.
---Closing the task cancels the request.
---@async
---@param client vim.lsp.Client
---@param lsp_method string
---@param params table
---@param bufnr integer
---@return lsp.ResponseError? err
---@return any result
local function request(client, lsp_method, params, bufnr)
  ---@param done fun(err?: lsp.ResponseError, result?: any)
  ---@return vim.async.Closable?
  local function send(done)
    local ok, id = client:request(lsp_method, params, function(err, result)
      done(err, result)
    end, bufnr)
    if not ok or not id then
      done({ code = vim.lsp.protocol.ErrorCodes.InternalError, message = lsp_method .. ': request not sent' })
      return nil
    end
    return {
      close = function(_, callback)
        client:cancel_request(id)
        if callback then
          callback()
        end
      end,
    }
  end

  local err, result = vim.async.await(send)
  local response_err = err --[[@as lsp.ResponseError?]]
  return response_err, result
end

---Add `item` to the tree under `parent` and walk its calls in child tasks.
---The task finishes once every child task has finished.
---@async
---@param walk hierarchy.Walk
---@param item lsp.CallHierarchyItem
---@param level integer
---@param parent table
local function walk_calls(walk, item, level, parent)
  local node = parent
  if level > 1 then
    local created = create_reference_node(item, parent)
    -- Exact self-reference: its calls are already being walked under `parent`
    if not created then
      return
    end
    node = created
  end

  if level >= walk.depth then
    return
  end

  local err, result
  ---@async
  local function send_calls()
    err, result = request(walk.client, walk.method, { item = item }, walk.bufnr)
  end
  walk.limit:with(send_calls)
  if err then
    vim.notify(('[Hierarchy] %s'):format(err.message), vim.log.levels.DEBUG)
    return
  end

  for _, call in ipairs(result or {}) do
    ---@async
    local function child()
      walk_calls(walk, call[walk.field], level + 1, node)
    end
    vim.async.run(child)
  end
end

function Hierarchy.build_reference_lines(node, lines, indent, expanded_nodes)
  indent = indent or 0
  lines = lines or {}
  expanded_nodes = expanded_nodes or {}

  local icon = '󰅲'

  if node.name:match('[Dd]ebug') then
    icon = '⭐'
  end

  local has_refs = node.references and next(node.references) ~= nil

  local prefix = string.rep('  ', indent)
  local expanded = expanded_nodes[node.name .. node.uri]

  if has_refs then
    prefix = prefix .. (expanded and '▼ ' or '▶ ')
  else
    prefix = prefix .. '  '
  end

  local location = ''
  if node.uri then
    location = ' [' .. vim.fn.fnamemodify(node.uri, ':t') .. ':' .. (node.selectionRange.start.line + 1) .. ']'
  end

  table.insert(lines, {
    text = prefix .. icon .. ' ' .. node.name .. location,
    node = node,
    indent = indent,
    has_refs = has_refs,
  })

  if expanded and has_refs then
    for _, child in pairs(node.references) do
      Hierarchy.build_reference_lines(child, lines, indent + 1, expanded_nodes)
    end
  end

  return lines
end

function Hierarchy.display_custom_ui()
  if not Hierarchy.reference_tree or vim.tbl_isempty(Hierarchy.reference_tree.references) then
    vim.notify('No function references found', vim.log.levels.INFO)
    return
  end

  if not Hierarchy.refs_buf or not vim.api.nvim_buf_is_valid(Hierarchy.refs_buf) then
    Hierarchy.refs_buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_name(Hierarchy.refs_buf, 'FunctionReferences')

    local function safe_set_buf_option(buf, name, value)
      pcall(vim.api.nvim_set_option_value, name, value, { buf = buf })
    end

    safe_set_buf_option(Hierarchy.refs_buf, 'buftype', 'nofile')
    safe_set_buf_option(Hierarchy.refs_buf, 'bufhidden', 'hide')
    safe_set_buf_option(Hierarchy.refs_buf, 'swapfile', false)
    safe_set_buf_option(Hierarchy.refs_buf, 'modifiable', false)
    safe_set_buf_option(Hierarchy.refs_buf, 'filetype', 'FunctionReferences')

    vim.api.nvim_create_autocmd('BufWinLeave', {
      buffer = Hierarchy.refs_buf,
      callback = function()
        if Hierarchy.refs_buf and vim.api.nvim_buf_is_valid(Hierarchy.refs_buf) then
          vim.api.nvim_buf_set_var(Hierarchy.refs_buf, 'expanded_nodes', {})
        end
      end,
      once = true,
    })
  else
    vim.api.nvim_set_option_value('modifiable', true, { buf = Hierarchy.refs_buf })
    vim.api.nvim_buf_set_lines(Hierarchy.refs_buf, 0, -1, false, {})
  end

  local expanded_nodes = {}
  if Hierarchy.refs_buf and vim.api.nvim_buf_is_valid(Hierarchy.refs_buf) then
    if vim.api.nvim_buf_is_loaded(Hierarchy.refs_buf) then
      local ok, nodes = pcall(vim.api.nvim_buf_get_var, Hierarchy.refs_buf, 'expanded_nodes')
      if ok then
        expanded_nodes = nodes
      end
    end
  end

  expanded_nodes[Hierarchy.reference_tree.name .. Hierarchy.reference_tree.uri] = true

  local lines = Hierarchy.build_reference_lines(Hierarchy.reference_tree, {}, 0, expanded_nodes)

  local text_lines = {}
  for _, line in ipairs(lines) do
    table.insert(text_lines, line.text)
  end

  vim.api.nvim_set_option_value('modifiable', true, { buf = Hierarchy.refs_buf })
  vim.api.nvim_buf_set_lines(Hierarchy.refs_buf, 0, -1, false, text_lines)
  vim.api.nvim_set_option_value('modifiable', false, { buf = Hierarchy.refs_buf })

  pcall(vim.api.nvim_buf_set_var, Hierarchy.refs_buf, 'line_data', lines)
  pcall(vim.api.nvim_buf_set_var, Hierarchy.refs_buf, 'expanded_nodes', expanded_nodes)

  Hierarchy.line_data = lines
  Hierarchy.expanded_nodes = expanded_nodes

  vim.api.nvim_buf_clear_namespace(Hierarchy.refs_buf, Hierarchy.refs_ns, 0, -1)
  for i, line in ipairs(lines) do
    local icon_start = line.text:find('󰅲') or line.text:find('⭐')
    if icon_start then
      vim.hl.range(Hierarchy.refs_buf, Hierarchy.refs_ns, 'Special', { i - 1, icon_start - 1 }, { i - 1, icon_start })
    end

    local name_start = line.text:find(line.node.name)
    if name_start then
      vim.hl.range(
        Hierarchy.refs_buf,
        Hierarchy.refs_ns,
        'Function',
        { i - 1, name_start - 1 },
        { i - 1, name_start + #line.node.name - 1 }
      )
    end

    local loc_start = line.text:find(' %[')
    if loc_start then
      vim.hl.range(Hierarchy.refs_buf, Hierarchy.refs_ns, 'Comment', { i - 1, loc_start - 1 }, { i - 1, -1 })
    end
  end

  ---@type vim.keymap.set.Opts
  local keymap_opts = { noremap = true, silent = true, buffer = Hierarchy.refs_buf }
  vim.keymap.set('n', '<CR>', function ()
    Hierarchy.toggle_reference_node()
  end, keymap_opts)

  vim.keymap.set('n', '<2-LeftMouse>', function ()
    Hierarchy.toggle_reference_node()
  end, keymap_opts)

  vim.keymap.set('n', 'gd', function ()
    Hierarchy.goto_function_definition()
  end, keymap_opts)

  local win_width = math.floor(vim.api.nvim_get_option_value('columns', {}) * 0.4)

  local win_id = nil
  for _, wid in ipairs(vim.api.nvim_list_wins()) do
    local buf = vim.api.nvim_win_get_buf(wid)
    if buf == Hierarchy.refs_buf then
      win_id = wid
      break
    end
  end

  if not win_id then
    vim.cmd('vsplit')
    win_id = vim.api.nvim_get_current_win()
    vim.api.nvim_win_set_buf(win_id, Hierarchy.refs_buf)
    vim.api.nvim_win_set_width(win_id, win_width)
  end

  local function safe_set_win_option(win, name, value)
    pcall(vim.api.nvim_set_option_value, name, value, { win = win })
  end

  safe_set_win_option(win_id, 'wrap', false)
  safe_set_win_option(win_id, 'number', false)
  safe_set_win_option(win_id, 'relativenumber', false)
  safe_set_win_option(win_id, 'signcolumn', 'no')

  vim.api.nvim_set_option_value('filetype', 'FunctionReferences', { buf = Hierarchy.refs_buf })

  pcall(function()
    vim.cmd('setlocal statusline=REFERENCES:\\ ' .. Hierarchy.reference_tree.name:gsub('\\', '\\\\'):gsub(' ', '\\ '))
  end)

  vim.api.nvim_win_set_cursor(win_id, { 1, 0 })
end

function Hierarchy.toggle_reference_node()
  local bufnr = vim.api.nvim_get_current_buf()
  if bufnr ~= Hierarchy.refs_buf then
    return
  end

  local line_nr = vim.api.nvim_win_get_cursor(0)[1]

  local line_data
  local ok, buf_line_data = pcall(vim.api.nvim_buf_get_var, bufnr, 'line_data')
  if ok and buf_line_data and buf_line_data[line_nr] then
    line_data = buf_line_data
  else
    line_data = Hierarchy.line_data
  end

  if not line_data or not line_data[line_nr] then
    return
  end

  local item = line_data[line_nr]
  if not item.has_refs then
    Hierarchy.goto_function_definition()
    return
  end

  local expanded_nodes
  local ok2, buf_expanded_nodes = pcall(vim.api.nvim_buf_get_var, bufnr, 'expanded_nodes')
  if ok2 and buf_expanded_nodes then
    expanded_nodes = buf_expanded_nodes
  else
    expanded_nodes = Hierarchy.expanded_nodes or {}
  end

  local node_id = item.node.name .. item.node.uri
  expanded_nodes[node_id] = not expanded_nodes[node_id]

  pcall(vim.api.nvim_buf_set_var, bufnr, 'expanded_nodes', expanded_nodes)
  Hierarchy.expanded_nodes = expanded_nodes

  Hierarchy.redraw_references_buffer()

  vim.api.nvim_win_set_cursor(0, { line_nr, 0 })
end

function Hierarchy.redraw_references_buffer()
  if not Hierarchy.refs_buf or not vim.api.nvim_buf_is_valid(Hierarchy.refs_buf) then
    return
  end

  local expanded_nodes
  local ok, buf_expanded_nodes = pcall(vim.api.nvim_buf_get_var, Hierarchy.refs_buf, 'expanded_nodes')
  if ok and buf_expanded_nodes then
    expanded_nodes = buf_expanded_nodes
  else
    expanded_nodes = Hierarchy.expanded_nodes or {}
  end

  local lines = Hierarchy.build_reference_lines(Hierarchy.reference_tree, {}, 0, expanded_nodes)

  local text_lines = {}
  for _, line in ipairs(lines) do
    table.insert(text_lines, line.text)
  end

  vim.api.nvim_set_option_value('modifiable', true, { buf = Hierarchy.refs_buf })
  vim.api.nvim_buf_set_lines(Hierarchy.refs_buf, 0, -1, false, text_lines)
  vim.api.nvim_set_option_value('modifiable', false, { buf = Hierarchy.refs_buf })

  pcall(vim.api.nvim_buf_set_var, Hierarchy.refs_buf, 'line_data', lines)
  Hierarchy.line_data = lines

  vim.api.nvim_buf_clear_namespace(Hierarchy.refs_buf, Hierarchy.refs_ns, 0, -1)
  for i, line in ipairs(lines) do
    local icon_start = line.text:find("󰅲") or line.text:find("⭐")
    if icon_start then
      vim.hl.range(Hierarchy.refs_buf, Hierarchy.refs_ns, 'Special', { i - 1, icon_start - 1 }, { i - 1, icon_start })
    end

    local name_start = line.text:find(line.node.name)
    if name_start then
      vim.hl.range(
        Hierarchy.refs_buf,
        Hierarchy.refs_ns,
        'Function',
        { i - 1, name_start - 1 },
        { i - 1, name_start + #line.node.name - 1 }
      )
    end

    local loc_start = line.text:find(' %[')
    if loc_start then
      vim.hl.range(Hierarchy.refs_buf, Hierarchy.refs_ns, 'Comment', { i - 1, loc_start - 1 }, { i - 1, -1 })
    end
  end
end

function Hierarchy.goto_function_definition()
  local bufnr = vim.api.nvim_get_current_buf()
  if bufnr ~= Hierarchy.refs_buf then
    return
  end

  local line_nr = vim.api.nvim_win_get_cursor(0)[1]

  local line_data
  local ok, buf_line_data = pcall(vim.api.nvim_buf_get_var, bufnr, 'line_data')
  if ok and buf_line_data and buf_line_data[line_nr] then
    line_data = buf_line_data
  else
    line_data = Hierarchy.line_data
  end

  if not line_data or not line_data[line_nr] then
    return
  end

  local item = line_data[line_nr]
  local node = item.node

  if node and node.uri and node.selectionRange then
    local filename = vim.uri_to_fname(node.uri)

    local jump_cmd = 'edit +' .. (node.selectionRange.start.line + 1) .. ' ' .. vim.fn.fnameescape(filename)

    vim.cmd(jump_cmd)

    if node.selectionRange.start.character then
      vim.api.nvim_win_set_cursor(0, { node.selectionRange.start.line + 1, node.selectionRange.start.character })
    end
  end
end

---@param direction hierarchy.Direction Direction to search inwards or outwards
---@param depth? integer How deep to search in the calls
---@param client_id? integer Optional client instance to use
function Hierarchy.find_recursive_calls(direction, depth, client_id)
  if not vim.async then
    vim.notify('[Hierarchy] requires Nvim 0.13 (vim.async)', vim.log.levels.WARN)
    return
  end

  local calls = CALLS[direction]
  if not calls then
    vim.notify("Invalid direction specified. Use 'incoming' or 'outcoming'.", vim.log.levels.ERROR)
    return
  end

  local client = (client_id and vim.lsp.get_client_by_id(client_id)) or vim.lsp.get_clients({ method = method })[1]
  if not client then
    vim.notify('No LSP client found for call hierarchy', vim.log.levels.ERROR)
    return
  end

  -- A new search replaces a running one (and cancels its requests)
  if Hierarchy.task and not Hierarchy.task:completed() then
    Hierarchy.task:close()
  end

  Hierarchy.depth = depth or 3
  local bufnr = vim.api.nvim_get_current_buf()
  local params = vim.lsp.util.make_position_params(0, client.offset_encoding)

  ---@async
  local function search()
    local err, result = request(client, method, params, bufnr)
    if err or not result or vim.tbl_isempty(result) then
      vim.notify('Could not prepare call hierarchy', vim.log.levels.ERROR)
      return
    end

    ---@type lsp.CallHierarchyItem
    local item = result[1]
    local tree = {
      name = item.name,
      uri = item.uri,
      range = item.range,
      selectionRange = item.selectionRange,
      references = {},
      display = item.name
        .. ' ['
        .. vim.fn.fnamemodify(item.uri, ':t')
        .. ':'
        .. (item.selectionRange.start.line + 1)
        .. ']',
      expanded = false,
    }

    ---@type hierarchy.Walk
    local walk = {
      client = client,
      bufnr = bufnr,
      method = calls.method,
      field = calls.field,
      depth = Hierarchy.depth,
      limit = vim.async.semaphore(MAX_REQUESTS),
    }
    ---@async
    local function walk_root()
      walk_calls(walk, item, 1, tree)
    end
    -- Awaiting the walk task waits for all of its child tasks
    vim.async.await(vim.async.run(walk_root))

    Hierarchy.current_item = item
    Hierarchy.reference_tree = tree
    Hierarchy.display_custom_ui()
  end

  local task = vim.async.run(search)
  Hierarchy.task = task

  task:on_complete(function(err)
    if Hierarchy.task == task then
      Hierarchy.task = nil
    end
    if err and err ~= 'closed' then
      vim.notify('[Hierarchy] ' .. tostring(err), vim.log.levels.ERROR)
    end
  end)
end

return Hierarchy
