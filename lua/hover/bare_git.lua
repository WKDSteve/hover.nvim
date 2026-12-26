---@module 'hover.bare_git'
---@brief A commit id under the cursor.
---@description
--- `a1b2c3d` in a log, a review or a commit message, and `repo@a1b2c3d` as task notes write it, name a commit:
--- `hover.preview.git` says what it did.
---
--- Reading the form is free and happens here; asking git happens there. The form itself is
--- `lib.nvim.git.commit_ref`: 7 to 40 hex digits with a digit and a letter, so `deadbeef`, `facade` and `1234567` are
--- words and numbers. Behind `repo@` the form is explicit, and any hex digits count.
---
--- Two readings of the same line:
---
---   * **asked for** (`:Hover show`): that form, and also a run of hex digits it declines (`deadbeef`, one end of
---     `a1b2c3d..e4f5a6b`). Somebody who asks about it is owed an answer.
---   * **by itself** (`git.auto`): that form only, and not where the text around it says it is something else -- a
---     colour (`#a1b2c3d4`), a part of a path or an address, a value in a query, a number (`12e10000`). An id already
---     known to be no commit here is no target either, so whatever else has something to say about the place does.
---
---@see hover.preview.git

local M = {}

local api = vim.api

---@internal
--- The run of hex digits the cursor is inside, or nil: 7 to 40 of them, a letter among them, and no part of a word.
---@param line string
---@param col integer 0-based
---@return string|nil
local function hex_run_at(line, col)
  if type(line) ~= "string" or line == "" then
    return nil
  end
  if not line:sub(col + 1, col + 1):match("%x") then
    return nil
  end

  local first = col + 1
  while first > 1 and line:sub(first - 1, first - 1):match("%x") do
    first = first - 1
  end
  local last = col + 1
  while last < #line and line:sub(last + 1, last + 1):match("%x") do
    last = last + 1
  end

  -- The characters immediately outside the run decide whether this is a
  -- standalone token. `abcdefg` inside `xabcdefgy` is not an object id, and
  -- neither is the hex tail of an identifier like `color_ff00ff`.
  local before = first > 1 and line:sub(first - 1, first - 1) or ""
  local after = last < #line and line:sub(last + 1, last + 1) or ""
  if before:match("[%w_]") or after:match("[%w_]") then
    return nil
  end

  local run = line:sub(first, last)
  if #run < 7 or #run > 40 or not run:match("%a") then
    return nil
  end
  return run
end

---@internal
--- Whether the text around a reference leaves it a commit id: see "by itself" above.
---@param line string
---@param ref Lib.Git.CommitRefToken
---@return boolean
local function stands_alone(line, ref)
  local before = ref.first > 1 and line:sub(ref.first - 1, ref.first - 1) or ""
  local after = line:sub(ref.last + 1, ref.last + 1)
  if before:match("[#/\\&=%%%$+~]") or after:match("[/\\=%%&]") then
    return false
  end
  return ref.repo ~= nil or not ref.sha:match("^%d+[eE]%d+$")
end

--- The commit reference at a column of a line, by form alone.
---@param line string
---@param col integer 0-based
---@param opts? { force?: boolean } `force`: asked for.
---@return Lib.Git.CommitRef|nil
function M.ref_at(line, col, opts)
  local force = opts ~= nil and opts.force == true
  local ref = require("lib.nvim.git.commit_ref").token_at(line, col + 1)
  if ref and (force or stands_alone(line, ref)) then
    return { sha = ref.sha, repo = ref.repo, to = ref.to }
  end
  local run = force and hex_run_at(line, col) or nil
  return run and { sha = run } or nil
end

--- The commit reference under the cursor. No process is started here.
---@param bufnr? integer
---@param opts? { force?: boolean, at?: integer[] } `at`: `{ row, col }` to read instead of the cursor
---@return Hover.Source|nil
function M.under_cursor(bufnr, opts)
  if not bufnr or bufnr == 0 then
    bufnr = api.nvim_get_current_buf()
  end
  local win = api.nvim_get_current_win()
  if api.nvim_win_get_buf(win) ~= bufnr then
    return nil
  end

  local pos = opts and opts.at or api.nvim_win_get_cursor(win)
  local row, col = pos[1], pos[2]
  local line = api.nvim_buf_get_lines(bufnr, row - 1, row, false)[1]
  local ref = line and M.ref_at(line, col, opts)
  if not ref then
    return nil
  end

  local preview = require("hover.preview.git")
  local commit = preview.commit_of(ref, bufnr)
  if not (opts and opts.force) and preview.nothing_to_say(commit) then
    return nil
  end
  return {
    target = (ref.repo and ref.repo .. "@" or "") .. ref.sha,
    col = col,
    col_end = col,
    lnum = row,
    kind = "git",
    commit = commit,
  }
end

--- Exposed for the spec suite: the hex run on its own, without a buffer.
---@param line string
---@param col integer 0-based
---@return string|nil
function M.hex_run_at(line, col)
  return hex_run_at(line, col)
end

return M
