---@module 'hover.tasks'
--- The hover over a task id or a group symbol, where tasks.nvim is installed.
---
--- What an id names is asked of `tasks_nvim.resolve`, the same interface gopath.nvim jumps through, so the hover
--- shows exactly the places a jump would go to. tasks.nvim is a soft dependency: without it nothing is registered.

local M = {}

--- How many lines of a group's explanation the float shows.
local GROUP_LINES = 12

---@param path string
---@return string[]
local function explanation(path)
  local f = io.open(path, "r")
  if not f then
    return {}
  end
  local out, front, n = {}, false, 0
  for line in f:lines() do
    n = n + 1
    line = (line:gsub("\r$", ""))
    if line == "---" and (n == 1 or front) then
      front = not front
    elseif not front and (#out > 0 or line ~= "") then
      out[#out + 1] = line
      if #out >= GROUP_LINES then
        break
      end
    end
  end
  f:close()
  return out
end

--- One block per target: its title, what it is, and the file.
---@param target Tasks.ResolveTarget
---@param status string|nil
---@return string[]
local function block(target, status)
  if target.kind == "group" then
    local out = { target.title, target.path }
    vim.list_extend(out, explanation(target.path))
    return out
  end
  local state = target.kind == "done" and ("done" .. (target.date and (" " .. target.date) or ""))
    or (status or "open")
  return { target.title, state, target.path }
end

---@param path string
---@return string|nil status of the task file's frontmatter
local function status_of(path)
  local f = io.open(path, "r")
  if not f then
    return nil
  end
  local status, n = nil, 0
  for line in f:lines() do
    n = n + 1
    line = (line:gsub("\r$", ""))
    if n > 1 and line == "---" or n > 40 then
      break
    end
    status = status or line:match("^status:%s*([%w_%-]+)")
  end
  f:close()
  return status
end

---@param bufnr integer
---@param row integer 1-based
---@param col integer 0-based
---@return Hover.Content|nil
function M.position(bufnr, row, col)
  local targets, token = require("tasks_nvim.resolve").resolve_at(bufnr, row, col)
  if #targets == 0 then
    return nil
  end
  local lines = {}
  for i, target in ipairs(targets) do
    if i > 1 then
      lines[#lines + 1] = ""
    end
    vim.list_extend(lines, block(target, target.kind == "task" and status_of(target.path) or nil))
  end
  return { lines = lines, title = token }
end

--- Register the provider, if tasks.nvim can be loaded.
---@return boolean registered
function M.setup()
  if not pcall(require, "tasks_nvim.resolve") then
    return false
  end
  require("hover.registry").register("hover.tasks", { positions = { M.position } })
  return true
end

return M
