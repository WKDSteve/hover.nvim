-- TESTS/git_fixture.lua -- repositories for the commit hover's specs: real git, in a temporary folder, without the
-- configuration of the machine. Not a spec.

local F = {}

local uv = vim.uv
local null = vim.fn.has("win32") == 1 and "NUL" or "/dev/null"

F.windows = vim.fn.has("win32") == 1

--- The specs and the plugin under test see no configuration of the machine.
function F.isolate()
  vim.env.GIT_CONFIG_GLOBAL = null
  vim.env.GIT_CONFIG_NOSYSTEM = "1"
  for _, who in ipairs({ "AUTHOR", "COMMITTER" }) do
    vim.env["GIT_" .. who .. "_NAME"] = "Ada Example"
    vim.env["GIT_" .. who .. "_EMAIL"] = "ada@example.test"
    vim.env["GIT_" .. who .. "_DATE"] = "2026-01-02T03:04:05Z"
  end
end

---@return string
function F.tmp()
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")
  return vim.fs.normalize(assert(uv.fs_realpath(dir)))
end

---@param dir string
---@param ... string
---@return string stdout
function F.git(dir, ...)
  local res = vim.system({ "git", ... }, { cwd = dir, text = true }):wait()
  assert(res.code == 0, table.concat({ "git", ... }, " ") .. ": " .. (res.stderr or ""))
  return vim.trim(res.stdout or "")
end

---@param path string
---@param text string
function F.write(path, text)
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  local f = assert(io.open(path, "wb"))
  f:write(text)
  f:close()
end

--- A repository `<root>/<name>`.
---@return string dir
function F.repo(root, name)
  local dir = root .. "/" .. name
  vim.fn.mkdir(dir, "p")
  F.git(dir, "init", "-q", "-b", "main")
  return dir
end

--- A commit of one file; the id has a letter and a digit in its first nine digits.
---@return string short, string full
function F.commit(dir, message, file)
  for i = 1, 50 do
    F.write(dir .. "/" .. (file or "notes.md"), ("%s %d\n"):format(message, i))
    F.git(dir, "add", "-A")
    F.git(dir, "commit", "-q", "--allow-empty", "-m", message)
    local full = F.git(dir, "rev-parse", "HEAD")
    local short = full:sub(1, 9)
    if short:find("%d") and short:find("%a") and not short:match("^%d+[eE]%d+$") then
      return short, full
    end
  end
  error("no usable commit id")
end

--- Count the gits the editor starts, and keep their arguments.
---@return { calls: string[][], restore: fun() }
function F.watch()
  local real = vim.system
  local seen = { calls = {} }
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.system = function(cmd, ...)
    if type(cmd) == "table" and (cmd[1] or ""):match("[^/\\]*$"):match("^[^.]*") == "git" then
      seen.calls[#seen.calls + 1] = cmd
    end
    return real(cmd, ...)
  end
  seen.restore = function()
    vim.system = real
  end
  return seen
end

return F
