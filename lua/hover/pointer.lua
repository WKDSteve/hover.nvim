---@module 'hover.pointer'
---@brief The "mouse" trigger: what the pointer stands on, `delay_ms` after it last moved.
---@description
--- The moves are read with `vim.on_key`, not mapped: a `<MouseMove>` mapping of the user or of another plugin
--- stays theirs. They arrive only while `'mousemoveevent'` is on, which is never set here -- the option is global,
--- and whoever set it may also put it back (a status line with hover, a menu).

local M = {}

local api = vim.api
local ns = api.nvim_create_namespace("hover.pointer")
local MOVE = vim.keycode("<MouseMove>")

---@type table|nil Set while listening.
local debounced
local waiting = false

---@internal
--- Whether a float that takes no focus lies over the cell: `getmousepos()` looks through those.
---@param row integer 1-based screen row
---@param col integer 1-based screen column
---@return boolean
local function covered(row, col)
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    local cfg = api.nvim_win_get_config(win)
    if cfg.relative ~= "" and not cfg.focusable and not cfg.hide then
      local pos = api.nvim_win_get_position(win)
      local ring = (cfg.border and cfg.border ~= "none") and 2 or 0
      if
        row > pos[1]
        and row <= pos[1] + cfg.height + ring
        and col > pos[2]
        and col <= pos[2] + cfg.width + ring
      then
        return true
      end
    end
  end
  return false
end

---@internal
--- The character of a buffer under the pointer. nil over anything else: a status line, a window bar, a number or
--- sign column, a closed fold, the empty cells behind a line or below the last one, a float lying on top.
---@param mouse table what `getmousepos()` returned
---@return Hover.Pointer|nil
local function character_at(mouse)
  local win = mouse.winid
  if win == 0 or mouse.line == 0 then
    return nil
  end
  if api.nvim_win_get_config(win).relative == "" and covered(mouse.screenrow, mouse.screencol) then
    return nil
  end
  local info = vim.fn.getwininfo(win)[1]
  if mouse.winrow - info.winbar > info.height or mouse.wincol <= info.textoff then
    return nil
  end
  local folded = api.nvim_win_call(win, function()
    return vim.fn.foldclosed(mouse.line) ~= -1
  end)
  -- `line` and `column` are the nearest character; only the one drawn on this very cell counts.
  local at = vim.fn.screenpos(win, mouse.line, mouse.column)
  if folded or at.row ~= mouse.screenrow then
    return nil
  end
  if mouse.screencol < at.col or mouse.screencol > at.endcol then
    return nil
  end
  local buf = api.nvim_win_get_buf(win)
  local line = api.nvim_buf_get_lines(buf, mouse.line - 1, mouse.line, false)[1]
  if not line or mouse.column > #line then
    return nil
  end
  return {
    win = win,
    buf = buf,
    row = mouse.line,
    col = mouse.column - 1,
    screenrow = mouse.screenrow,
    screencol = mouse.screencol,
  }
end

--- Where the pointer is right now: the character under it, if it is on one, and
--- what `getmousepos()` said. For an answer that comes late, which may only
--- open while the pointer is still on the place it was asked about.
---@return Hover.Pointer|nil at
---@return table mouse
function M.under()
  local mouse = vim.fn.getmousepos()
  return character_at(mouse), mouse
end

---@internal
--- The pointer has rested: show what is under it.
local function rested()
  local mode = api.nvim_get_mode().mode
  if not (mode:match("^n") or mode:match("^[vV\22]")) then
    return
  end
  if not require("hover.config").is_auto() then
    return
  end
  local mouse = vim.fn.getmousepos()
  -- On the float itself: the reader is looking at it.
  if require("hover.float").contains(mouse.screenrow, mouse.screencol) then
    return
  end
  local at = character_at(mouse)
  local hover = require("hover")
  if at and require("hover.bindings.autocmds").watches_pointer(at.buf) then
    hover.show({ pointer = at })
  else
    hover.unpoint()
  end
end

---@internal
--- Whether the configuration asks for the pointer at all.
---@return boolean
local function wanted()
  local config = require("hover.config")
  return config.is_auto() and vim.tbl_contains(config.get().trigger or {}, "mouse")
end

---@internal
--- Runs on every key, so it does next to nothing for one: two comparisons while nothing waits.
---@param key string
---@param typed? string
local function listen(key, typed)
  typed = typed or key
  if typed == MOVE then
    waiting = true
    debounced.call()
  elseif waiting and typed ~= "" then
    -- The reader went on with the keyboard: what was about to open is not asked for any more.
    waiting = false
    debounced.cancel()
  end
end

--- Start listening, if the "mouse" trigger is configured. Safe to call for every buffer: there is one listener.
---@return nil
function M.watch()
  if debounced or not wanted() then
    return
  end
  debounced = require("lib.nvim.debounce").new(function()
    waiting = false
    rested()
  end, require("hover.config").get().delay_ms or 250)
  vim.on_key(function(key, typed)
    -- A listener that raises is removed by Neovim.
    pcall(listen, key, typed)
  end, ns)
end

--- Stop listening.
---@return nil
function M.stop()
  if debounced then
    debounced.cancel()
    debounced, waiting = nil, false
    vim.on_key(nil, ns)
  end
end

--- The configuration changed: a listener that is running follows it, or goes.
---@return nil
function M.sync()
  if debounced then
    M.stop()
    M.watch()
  end
end

return M
