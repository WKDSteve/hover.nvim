---@module 'hover.bindings.middle_click'
---@brief The middle mouse button over the float: nothing is pasted into the buffer behind it.
---@description
--- The float is not focusable, so Neovim gives a middle click on it to the window underneath, and there it pastes the
--- clipboard. While a hover is up the button is therefore held, and a click that lands on the float ends there. A
--- click beside it is not ours: the key is handed back and typed again, so it pastes, or does what the reader mapped
--- it to, and is held again once that has run.
---
--- Normal and Visual mode, the two a hover can be up in and that paste. Quick clicks have names of their own
--- (`<2-MiddleMouse>` to `<4-MiddleMouse>`), and each of them pastes too; with Shift, Ctrl or Alt nothing is pasted.
---
---@see hover.bindings.keymaps

local M = {}

local KEYS = { "<MiddleMouse>", "<2-MiddleMouse>", "<3-MiddleMouse>", "<4-MiddleMouse>" }
local MODES = { "n", "x" }
local DESC = "hover: no paste behind the float"

---@class Hover.MiddleClick.Held
---@field mode string
---@field lhs string
---@field saved table|nil The global mapping it displaced.
---@field buf integer|nil The buffer whose own mapping of the key is covered as well.
---@field buf_saved table|nil

---@type Hover.MiddleClick.Held[]
local _held = {}

---@type integer Moves with every `release`: a key handed on is taken again only for the same float.
local _turn = 0

---@internal
--- Put back what each held key displaced.
---@return nil
local function give_back()
  local held = _held
  _held = {}
  for _, k in ipairs(held) do
    pcall(vim.keymap.del, k.mode, k.lhs)
    if k.saved then
      pcall(vim.fn.mapset, k.mode, false, k.saved)
    end
    if k.buf and vim.api.nvim_buf_is_valid(k.buf) then
      pcall(vim.keymap.del, k.mode, k.lhs, { buffer = k.buf })
      -- `mapset` puts a buffer-local dict back into the *current* buffer, which by now may be another one.
      vim.api.nvim_buf_call(k.buf, function()
        pcall(vim.fn.mapset, k.mode, false, k.buf_saved)
      end)
    end
  end
end

---@internal
--- Whether the click landed on the float, seen from outside of it. Inside an entered float (`:Hover focus`) the
--- button belongs to the reader again.
---@return boolean
local function on_float()
  local float = require("hover.float")
  local ok, pos = pcall(vim.fn.getmousepos)
  return ok
    and type(pos) == "table"
    and not float.is_focused()
    and float.contains(pos.screenrow, pos.screencol)
end

---@internal
---@param mode string
---@param lhs string
---@param rhs fun()
---@return nil
local function hold(mode, lhs, rhs)
  local map = vim.fn.maparg(lhs, mode, false, true)
  ---@type table|nil
  local saved = (type(map) == "table" and map.lhs ~= nil) and map or nil
  -- A buffer-local mapping wins over a global one, so it is covered in its buffer; the global one it hides is looked
  -- up by its raw lhs.
  local buf, buf_saved = nil, nil
  if saved and saved.buffer == 1 then
    buf, buf_saved, saved = vim.api.nvim_get_current_buf(), saved, nil
    for _, m in ipairs(vim.api.nvim_get_keymap(mode)) do
      if m.lhsraw == buf_saved.lhsraw then
        saved = m
        break
      end
    end
  end

  vim.keymap.set(mode, lhs, rhs, { desc = DESC, nowait = true, silent = true })
  if buf then
    vim.keymap.set(mode, lhs, rhs, { buffer = buf, desc = DESC, nowait = true, silent = true })
  end
  _held[#_held + 1] = { mode = mode, lhs = lhs, saved = saved, buf = buf, buf_saved = buf_saved }
end

--- Hold the middle button for the float on screen.
---@param seen table<string, boolean> normal-mode keys the hover has already taken for something else
---@return nil
function M.guard(seen)
  give_back()
  for _, lhs in ipairs(KEYS) do
    local function rhs()
      if on_float() then
        return
      end
      give_back()
      vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(lhs, true, false, true), "im", false)
      local turn = _turn
      vim.schedule(function()
        if turn == _turn and require("hover.float").is_open() then
          M.guard(seen)
        end
      end)
    end
    for _, mode in ipairs(MODES) do
      if not (mode == "n" and seen[lhs]) then
        hold(mode, lhs, rhs)
      end
    end
  end
end

--- Let go of the middle button, restoring the mappings it displaced.
---@return nil
function M.release()
  _turn = _turn + 1
  give_back()
end

return M
