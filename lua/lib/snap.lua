---@class snap.opts
---@field line1 integer First line in range
---@field line2 integer Second line in range
---@field full? boolean Whether to apply to the whole buffer
---@field file? string filename to take the snap from
---@field output? string directory or filename where to output the snap

---Get a snap from the code
---@param opts snap.opts options for the snap
local function snap(opts)
  if not vim.async then
    vim.notify('[Snap] requires Nvim 0.13 (vim.async)', vim.log.levels.WARN)
    return
  end

  if vim.fn.executable('codesnap') == 0 then
    vim.notify('[Snap] not executable "codesnap" found', vim.log.levels.ERROR)
    return
  end

  opts = opts or {}
  local file = opts.file or '%'

  if file == '%' then
    -- expand is different from empty string if buffer has a name
    if vim.fn.expand('%:p') ~= '' then
      file = vim.fn.expand('%:p')
    end
  else
    file = vim.fn.fnamemodify(vim.trim(file), ':p')
  end

  -- NOOP if got a directory
  if not file or vim.fn.isdirectory(file) == 1 then
    return
  end

  local output = (opts.output and type(opts.output) == 'string' and vim.fn.isdirectory(opts.output)) and opts.output
    or 'clipboard'
  local line1 = opts.line1
  local line2 = opts.line2
  local handle_wsl_img = false

  if vim.fn.has('wsl') == 1 and output == 'clipboard' then
    output = vim.fn.tempname() .. '.png'
    handle_wsl_img = true
  end

  local command = {
    'codesnap',
    '--output',
    output,
    '--has-line-number',
  }

  ---Run a command and wait for it inside the task.
  ---Resumes on the main loop, so the API can be used afterwards.
  ---@async
  ---@param cmd string[]
  ---@param step string Name shown if the command fails
  ---@return string? stdout nil if the command failed (already reported)
  local function run(cmd, step)
    local ok, result = vim.async.pawait(3, vim.system, cmd, { text = true })
    vim.async.await(1, vim.schedule)
    if not ok then
      vim.notify(('[Snap] %s could not start: %s'):format(step, result), vim.log.levels.ERROR)
      return nil
    end
    local completed = result --[[@as vim.SystemCompleted]]
    if completed.code ~= 0 then
      local detail = vim.trim(completed.stderr or '')
      detail = detail ~= '' and detail or ('exit code ' .. completed.code)
      vim.notify(('[Snap] %s failed: %s'):format(step, detail), vim.log.levels.ERROR)
      return nil
    end
    return completed.stdout or ''
  end

  ---Take the snap, then copy it to the Windows clipboard when running in WSL.
  ---@async
  ---@param command string[]
  local function take_snap(command)
    if not run(command, 'codesnap') then
      return
    end

    if handle_wsl_img then
      local img = run({ 'wslpath', '-w', output }, 'wslpath')
      local copied = img
        and run({
          'powershell.exe',
          '-NoLogo',
          '-NonInteractive',
          '-NoProfile',
          '-ExecutionPolicy',
          'bypass',
          '-windowstyle',
          'hidden',
          '-Command',
          ("Add-Type -AssemblyName System.Windows.Forms; [Windows.Forms.Clipboard]::SetImage($([System.Drawing.Image]::FromFile('%s')))"):format(
            vim.trim(img)
          ),
        }, 'copy to clipboard')
      if vim.uv.fs_stat(output) then
        pcall(vim.fs.rm, output)
      end
      if not copied then
        return
      end
    end

    vim.notify('[Snap] Snap completed', vim.log.levels.INFO)
  end

  -- Buffer is a file
  if vim.uv.fs_stat(file) then
    vim.list_extend(command, {
      '--from-file', file,
    })

    if not opts.full then
      vim.list_extend(command, {
        '--range', string.format('%d:%d', line1, line2),
      })
    end

    vim.async.run(take_snap, command)
    return
  end

  -- Buffer is not a file

  -- range is used for getting the code from the buffer
  -- Should use `vim.api.nvim_buf_get_lines`?
  local lines = opts.full and vim.fn.getline(1, '$') or vim.fn.getline(line1, line2)
  lines = type(lines) == 'string' and { lines } or lines
  ---@cast lines string[]
  local code = table.concat(lines, '\n')


  vim.list_extend(command, {
    '--from-code', code,
  })

  vim.async.run(take_snap, command)
end

return {
  snap = snap,
}
