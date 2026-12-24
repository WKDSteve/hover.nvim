---@module 'hover.ask_program'
--- Asks before the system's handler runs a program that is named by the text of a buffer.
---
--- `lib.nvim.fs.open.is_program` knows which files the system runs instead of showing them. The question
--- names the full path, starts on "No" and ignores keys typed before it was there (`dialog.yesno`,
--- `unprompted`). For a file the user picked there is nothing to ask: such callers do not come here.

local M = {}

---@param path string
---@return string
local function absolute(path)
  if path:match("^[/\\]") or path:match("^%a:[/\\]") then
    return path
  end
  return (vim.uv.cwd() or ".") .. "/" .. path
end

---Call `open`: at once for a file that is only shown, after a yes for one the system would run.
---@param path string  A path as it is on disk; a web address is passed through
---@param open fun(): boolean
---@return boolean|nil ok  what `open` returned; nil while the question is open; false when nobody can be asked
function M.before(path, open)
  local stat = vim.uv.fs_stat(path)
  -- `example.com` or `https://example.com/a.exe`: an address, unless a file is called that
  if not stat and (path:match("^%a[%w+.-]+:") or path:match("^www%.")) then
    return open()
  end
  if not require("lib.nvim.fs.open.is_program").path(path) then
    return open()
  end

  local full = absolute(path)
  local names = vim.fn.strtrans(full)
  local real = stat and vim.uv.fs_realpath(path)
  if real and vim.fs.normalize(real) ~= vim.fs.normalize(full) then
    names = names .. "\nwhich is\n" .. vim.fn.strtrans(real)
  end

  if #vim.api.nvim_list_uis() == 0 then
    require("hover.notify").warn("not started, nobody can be asked: " .. names)
    return false
  end
  require("lib.nvim.ui.dialog").yesno(
    "The system runs this file instead of showing it:\n" .. names .. "\nStart it?",
    "start it",
    function(yes)
      if yes then
        open()
      end
    end,
    { unprompted = true, kind = "warn", title = "Start a program" }
  )
  return nil
end

return M
