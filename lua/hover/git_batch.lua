---@module 'hover.git_batch'
---@brief Is this a commit? Asked of a git that is already running.
---@description
--- Resting on a word that looks like a commit id must not cost a git start each time. Starting a process is work of
--- the main thread (measured on Linux: 1 ms per start, 3 to 5 ms under load, and the lookup by
--- `commit_ref.resolve_async` is three of them); a line written to a git that is already up is 0.01 ms, and the answer is there after 0.1 ms.
---
--- So there is one `git cat-file --batch-check` per repository, started by the first question and ended after
--- `IDLE_MS` without another one -- not kept for the session, because it holds the pack files open and Windows does not
--- let anyone delete or repack those. It reads its questions from a pipe, so it ends with Neovim however Neovim ends:
--- the pipe closes, also on a KILL.
---
--- Only hex digits are ever written to it.
---
---@see hover.preview.git

local git = require("lib.nvim.git")

local M = {}

local uv = vim.uv or vim.loop

--- A process nobody asked anything for this long is ended.
M.IDLE_MS = 30000
--- An answer that takes longer is none (a repository on a drive that went to sleep).
M.TIMEOUT_MS = 3000
--- At most this many repositories at a time.
M.MAX = 4

---@alias Hover.GitBatchStatus "local"|"missing"|"ambiguous"|"failed"

---@class Hover.GitBatchQuestion
---@field done boolean
---@field answer fun(status: Hover.GitBatchStatus, full: string|nil)

---@class Hover.GitBatchProc
---@field handle vim.SystemObj
---@field queue Hover.GitBatchQuestion[] Asked and not answered, oldest first: git answers in that order.
---@field rest string The part of a line that has arrived.
---@field used integer
---@field idle uv.uv_timer_t

---@type table<string, Hover.GitBatchProc>
local procs = {}

---@param question Hover.GitBatchQuestion
---@param status Hover.GitBatchStatus
---@param full string|nil
local function settle(question, status, full)
  if not question.done then
    question.done = true
    question.answer(status, full)
  end
end

--- End `proc`; whoever still waits for it gets `failed`.
---@param dir string
---@param proc Hover.GitBatchProc
local function stop(dir, proc)
  if procs[dir] == proc then
    procs[dir] = nil
  end
  if not proc.idle:is_closing() then
    proc.idle:stop()
    proc.idle:close()
  end
  pcall(function()
    proc.handle:kill(15)
  end)
  local waiting = proc.queue
  proc.queue = {}
  for _, question in ipairs(waiting) do
    settle(question, "failed")
  end
end

--- One line of git: `<id> commit <size>`, `<asked> missing` or `<asked> ambiguous`.
---@param proc Hover.GitBatchProc
---@param line string
local function on_line(proc, line)
  local question = table.remove(proc.queue, 1)
  if not question then
    return
  end
  local full = line:match("^(%x+) commit %d+$")
  if full then
    settle(question, "local", full)
  elseif line:match(" ambiguous$") then
    settle(question, "ambiguous")
  else
    settle(question, "missing")
  end
end

--- The environment of the process: without the variables that would point git at another repository, and never a
--- question or a request to a remote (a partial clone fetches a missing object by itself).
---@return table<string, string>
local function environment()
  local env = vim.fn.environ()
  for _, name in ipairs(git.session_env()) do
    env[name] = nil
  end
  env.GIT_TERMINAL_PROMPT = "0"
  env.GIT_NO_LAZY_FETCH = "1"
  -- For a git before 2.44, which does not know that name; unlike `protocol.allow` no repository can overrule it.
  env.GIT_ALLOW_PROTOCOL = "none"
  return env
end

---@param dir string
---@return Hover.GitBatchProc|nil
local function start(dir)
  local count, oldest = 0, nil
  for other, proc in pairs(procs) do
    count = count + 1
    if not oldest or proc.used < procs[oldest].used then
      oldest = other
    end
  end
  if oldest and count >= M.MAX then
    stop(oldest, procs[oldest])
  end

  ---@type Hover.GitBatchProc
  local proc = { queue = {}, rest = "", used = 0, idle = assert(uv.new_timer()) }
  local env = environment()
  local argv = {
    "git",
    "-c",
    "protocol.allow=never",
    "-c",
    "core.fsmonitor=false",
    "--no-optional-locks",
    "-C",
    dir,
    "cat-file",
    "--batch-check",
  }
  local ok, handle = pcall(vim.system, require("hover.start_argv")(argv, { env = env }), {
    env = env,
    clear_env = true,
    stdin = true,
    stderr = false,
    stdout = function(_, data)
      if not data then
        return
      end
      vim.schedule(function()
        proc.rest = proc.rest .. data
        while true do
          local line, rest = proc.rest:match("^([^\n]*)\n(.*)$")
          if not line then
            break
          end
          proc.rest = rest
          on_line(proc, line)
        end
      end)
    end,
  }, function()
    vim.schedule(function()
      stop(dir, proc)
    end)
  end)
  if not ok then
    proc.idle:close()
    return nil
  end
  proc.handle = handle
  procs[dir] = proc
  return proc
end

--- Whether `sha` is a commit of the repository at `dir`. `on_answer` runs on the main loop, once, and never before
--- this function has returned.
---@param dir string
---@param sha string
---@param on_answer fun(status: Hover.GitBatchStatus, full: string|nil)
---@return fun() cancel Nobody waits for the answer any more.
function M.check(dir, sha, on_answer)
  ---@type Hover.GitBatchQuestion
  local question = { done = false, answer = on_answer }
  local function cancel()
    question.done = true
  end
  local proc = type(sha) == "string" and sha:match("^%x+$") and (procs[dir] or start(dir)) or nil
  if proc then
    proc.queue[#proc.queue + 1] = question
    proc.used = uv.hrtime()
    if not pcall(proc.handle.write, proc.handle, sha .. "^{commit}\n") then
      vim.schedule(function()
        stop(dir, proc)
      end)
    end
    proc.idle:stop()
    proc.idle:start(
      M.IDLE_MS,
      0,
      vim.schedule_wrap(function()
        stop(dir, proc)
      end)
    )
    vim.defer_fn(function()
      -- Not only this question: the answers come in order, so the ones after it wait for it.
      if not question.done and vim.tbl_contains(proc.queue, question) then
        stop(dir, proc)
      end
    end, M.TIMEOUT_MS)
  else
    vim.schedule(function()
      settle(question, "failed")
    end)
  end
  return cancel
end

--- The process ids of the running gits, by repository (`:checkhealth`, specs).
---@return table<string, integer>
function M.running()
  local out = {}
  for dir, proc in pairs(procs) do
    out[dir] = proc.handle.pid
  end
  return out
end

--- End them all.
---@return nil
function M.stop_all()
  for _, dir in ipairs(vim.tbl_keys(procs)) do
    stop(dir, procs[dir])
  end
end

return M
