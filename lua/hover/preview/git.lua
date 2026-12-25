---@module 'hover.preview.git'
---@brief What a commit did, for a commit id under the cursor.
---@description
--- Subject, author, date and `--stat`: the summary a reader of a log wants. `repo@id` is looked up in that
--- repository (`lib.nvim.git.commit_ref`: a folder of that name below `$REPOS_DIR`), a bare id in the repository the
--- buffer belongs to -- not in Neovim's working directory, which may be another project's history.
---
--- **Nothing here waits for git.** Asked for, the id is resolved by `commit_ref.resolve_async`. By itself (`git.auto`)
--- a bare id is first put to `hover.git_batch`, because most things that look like an id are none and that question
--- costs no process start; only a commit that exists costs one (`git show`). What was found is kept, by repository and
--- id: a commit does not change. A miss is kept for `MISS_MS`, and only for the hover that opens by itself.
---
--- **A miss is only told to somebody who asked**, or where the text itself says "commit" (`repo@id` of a repository
--- that is here). A bare hex word that is no commit opens nothing.
---
--- **The repository is not trusted.** Its own configuration can name programs for git to run: a `textconv`, an
--- external diff, `gpg.program` behind `log.showSignature`, a pager, `core.fsmonitor`, hooks. `git show` runs here with
--- all of them off, whichever lib.nvim is installed, and where another plugin or a fetch would run one, `scan` reads
--- the names of the settings first. Messages are shown as text, without control characters.
---
--- `commit_ref.lines_async` is not used: it returns no handle, so a git could not be ended when the reader leaves or
--- Neovim quits, and it gives message and files in one list, which `fit` shortens separately.
---
--- **The network is touched by a key and nothing else** (`git_keys.fetch`): it fetches from the remote `origin` as the
--- repository has it. The web address of a missing commit is only written down.
---
---@see hover.bare_git
---@see hover.git_batch

local batch = require("hover.git_batch")
local commit_ref = require("lib.nvim.git.commit_ref")
local git = require("lib.nvim.git")
local keymaps = require("hover.bindings.keymaps")
local notify = require("hover.notify")

local M = {}

local api = vim.api
local uv = vim.uv or vim.loop

--- How long "no such commit" stays true: a commit, a pull or a fetch elsewhere changes it.
M.MISS_MS = 30000

local REMOTE = "origin"

--- The gits started here that have not ended.
---@type table<{ stop: fun(), is_finished?: fun(): boolean }, true>
local running = {}
local exit_hooked = false

--- End every git started here, the one that answers questions included.
---@return nil
function M.stop_all()
  for handle in pairs(running) do
    pcall(handle.stop)
  end
  running = {}
  batch.stop_all()
end

--- How long quitting waits for the gits it ends.
local EXIT_MS = 2000

---@internal
--- End them all and wait for it: on Windows a `taskkill` does it, which dies with Neovim when that does not wait, and
--- the `git remote-http` below a fetch would go on.
local function at_exit()
  local handles = vim.tbl_keys(running)
  M.stop_all()
  if #handles > 0 then
    vim.wait(EXIT_MS, function()
      for _, handle in ipairs(handles) do
        if handle.is_finished and not handle.is_finished() then
          return false
        end
      end
      return true
    end, 10)
  end
end

---@internal
--- `git.run_async`, ended with Neovim: a process of `vim.system` goes on when Neovim quits, and a fetch can take a
--- minute.
---@param args string[]
---@param opts Lib.Git.RunOpts
---@param on_done fun(res: Lib.Git.RunResult)
---@return { stop: fun() }
local function run(args, opts, on_done)
  if not exit_hooked then
    exit_hooked = true
    require("lib.nvim.bindings.autocmd").create("VimLeavePre", at_exit, {
      group = "HoverGit",
      desc = "hover: end the gits still running at exit",
    })
  end
  local handle
  handle = git.run_async(args, opts, function(res)
    running[handle] = nil
    on_done(res)
  end)
  running[handle] = true
  return handle
end

---@alias Hover.CommitStatus "local"|"missing"|"ambiguous"|"no_repo"|"failed"

--- A commit reference and where to look for it.
---@class Hover.Commit
---@field sha string
---@field repo? string The name in front of `@`.
---@field to? string The end of a range; the hover shows its start.
---@field root? string The repository of the buffer (never set with `repo`).

--- What is known about one.
---@class Hover.CommitRecord
---@field status Hover.CommitStatus
---@field dir? string
---@field full? string
---@field url? string Web page of a missing commit.
---@field fetch? boolean `origin` can be asked for it.
---@field unsafe? string The setting of the repository that keeps the fetch from being offered.
---@field head? string[]
---@field body? string[]
---@field stat? string[]
---@field other? boolean An object that is no commit (a file, a tree), shown to somebody who asked for its id.
---@field at integer When it was looked up.

---@type { get: fun(self: table, key: string): Hover.CommitRecord|nil, put: fun(self: table, key: string, value: any) }|nil
local store = nil

local function records()
  if not store then
    store = require("lib.lua.memo.lru").new(256)
    require("hover.cache").on_reset(M.forget)
  end
  return store
end

--- Forget what was looked up.
---@return nil
function M.forget()
  store = store and require("lib.lua.memo.lru").new(256) or nil
end

---@param commit Hover.Commit
---@return string
local function key_of(commit)
  local where = commit.repo and ("@%s\0%s"):format(commit.repo, vim.env.REPOS_DIR or "")
    or commit.root
  return ("%s\0%s"):format(where or "", commit.sha:lower())
end

--- The repository the buffer belongs to, by looking for `.git` upwards. A buffer without a file (or with a name that
--- is none, `fugitive://...`) belongs to the working directory. A network path is not walked.
---@param bufnr integer|nil
---@return string|nil
local function root_of(bufnr)
  local dir
  if bufnr and api.nvim_buf_is_valid(bufnr) then
    local name = api.nvim_buf_get_name(bufnr)
    if name ~= "" and not name:match("^%a[%w+.-]+://") then
      dir = vim.fs.dirname(name)
    end
  end
  dir = dir or uv.cwd()
  if not dir or require("hover.classify").is_network_path(dir) then
    return nil
  end
  return vim.fs.root(dir, ".git")
end

--- `ref` as read from `bufnr`.
---@param ref Lib.Git.CommitRef
---@param bufnr integer|nil
---@return Hover.Commit
function M.commit_of(ref, bufnr)
  return {
    sha = ref.sha,
    repo = ref.repo,
    to = ref.to,
    root = not ref.repo and root_of(bufnr) or nil,
  }
end

--- The record of `commit` that still holds: a commit for good, a miss for `MISS_MS`.
---@param commit Hover.Commit
---@param on_screen? boolean Also a miss older than that: what a float that is up says.
---@return Hover.CommitRecord|nil
function M.known(commit, on_screen)
  local record = records():get(key_of(commit))
  if
    record
    and (on_screen or record.status == "local" or (uv.hrtime() - record.at) / 1e6 < M.MISS_MS)
  then
    return record
  end
  return nil
end

---@param commit Hover.Commit
---@param record Hover.CommitRecord
---@return boolean
local function silent(commit, record)
  if record.status == "local" then
    return false
  end
  return not (commit.repo and record.status == "missing")
end

--- Whether a hover that opens by itself has nothing to show for `commit`, as far as is known without asking git.
---@param commit Hover.Commit
---@return boolean
function M.nothing_to_say(commit)
  if not commit.repo and not commit.root then
    return true
  end
  local record = M.known(commit)
  return record ~= nil and silent(commit, record)
end

--- A line of git as text: no escape sequences, no control characters, none that turn the direction of the text.
---@param line string
---@return string
local function plain(line)
  return (
    line
      :gsub("\27%[[%d;:?]*[ -/]*[@-~]", "")
      :gsub("\t", "    ")
      :gsub("%c", "")
      :gsub("\194[\128-\159]", "")
      :gsub("\226\128[\142\143\170-\174]", "")
      :gsub("\226\129[\166-\169]", "")
  )
end

---@param text string
---@return string[]
local function plain_lines(text)
  local lines = vim.split(text, "\n", { plain = true })
  for i, line in ipairs(lines) do
    lines[i] = plain(line)
  end
  while lines[1] and lines[1]:match("^%s*$") do
    table.remove(lines, 1)
  end
  while #lines > 0 and lines[#lines]:match("^%s*$") do
    lines[#lines] = nil
  end
  return lines
end

--- `git show` of a commit with everything off that a repository could make it run.
---@param dir string
---@param full string The whole id, as git gave it.
---@param patch boolean
---@param on_done fun(res: Lib.Git.RunResult)
---@return { stop: fun() }
local function show(dir, full, patch, on_done)
  local args = {
    "-c",
    "core.fsmonitor=false",
    "-c",
    "log.showSignature=false",
    "show",
    "--no-color",
    "--no-ext-diff",
    "--no-textconv",
    "--no-show-signature",
    "--encoding=UTF-8",
    "--date=short",
    "--stat",
    "--format=commit %H%nAuthor: %an <%ae>%nDate:   %ad%x00%B%x00",
  }
  if patch then
    args[#args + 1] = "--patch"
  end
  args[#args + 1] = full
  args[#args + 1] = "--"
  return run(args, {
    dir = dir,
    read_only = true,
    no_lazy_fetch = true,
    max_output_bytes = (patch and 8 or 1) * 1024 * 1024,
    timeout_ms = 15000,
  }, on_done)
end

---@internal
--- Settings of the repository itself that name a program. `fetch`: one a fetch would start, or a file it would write
--- (`http.saveCookies` overwrites `http.cookieFile`, any file of the user); `view`: one a plain
--- `git show -p` would start (gopath.nvim shows a commit with that).
local PROGRAMS = {
  fetch = {
    "^core%.sshcommand$",
    "^core%.askpass$",
    "^core%.gitproxy$",
    "^core%.alternaterefscommand$",
    "^credential%..*helper$",
    "^remote%..*%.uploadpack$",
    "^remote%..*%.vcs$",
    "^fetch%.bundleuri$",
    "^http%..*savecookies$",
  },
  view = { "^diff%..*%.textconv$", "^log%.showsignature$" },
}

--- Read the names of the settings the repository brings itself. Reading them starts none of them.
---@param dir string
---@param on_done fun(found: { fetch?: string, view?: string, remote: boolean }|nil) nil: could not be read
local function scan(dir, on_done)
  local args = { "config", "--list", "--show-scope", "--name-only", "-z" }
  run(args, { dir = dir, read_only = true, timeout_ms = 5000 }, function(res)
    if not res.ok then
      return on_done(nil)
    end
    local found = { remote = false }
    for scope, name in res.stdout:gmatch("(%Z*)%z(%Z*)%z") do
      if name == "remote." .. REMOTE .. ".url" then
        found.remote = true
      end
      if scope == "local" or scope == "worktree" then
        for use, patterns in pairs(PROGRAMS) do
          for _, pattern in ipairs(patterns) do
            if name:lower():match(pattern) then
              found[use] = found[use] or name
            end
          end
        end
      end
    end
    on_done(found)
  end)
end

---@param commit Hover.Commit
---@return string
local function name_of(commit)
  return (commit.repo and commit.repo .. "@" or "") .. commit.sha:sub(1, 8)
end

--- At most `max` lines of a commit. A long message is cut before the list of files is, and of a long list the line
--- that sums it up stays.
---@param record Hover.CommitRecord
---@param max integer
---@return string[]
local function fit(record, max)
  local head, body, stat = record.head or {}, record.body or {}, record.stat or {}
  local room = max - #head - 2
  if #body + #stat > room then
    local for_stat = math.min(#stat, math.max(math.floor(room / 2), room - #body))
    if for_stat < #stat and for_stat >= 2 then
      local cut = vim.list_slice(stat, 1, for_stat - 2)
      cut[#cut + 1] = " …"
      cut[#cut + 1] = stat[#stat]
      stat = cut
    end
    local for_body = room - #stat
    if for_body < #body and for_body >= 1 then
      body = vim.list_slice(body, 1, for_body - 1)
      body[#body + 1] = "…"
    end
  end
  local lines = vim.list_extend({}, head)
  for _, part in ipairs({ body, stat }) do
    if #part > 0 then
      lines[#lines + 1] = #lines > 0 and "" or nil
      vim.list_extend(lines, part)
    end
  end
  return vim.list_slice(lines, 1, max)
end

--- What the float shows for a record.
---@param commit Hover.Commit
---@param record Hover.CommitRecord
---@param max integer
---@return Hover.Content
local function content_of(commit, record, max)
  -- `transient`: the store above keeps it, by repository. `hover.cache` knows the id only.
  local content = { title = name_of(commit), transient = true }
  local where = record.dir and vim.fs.basename(record.dir) or ""
  if record.status == "local" then
    content.lines = fit(record, max)
  elseif record.status == "missing" then
    content.lines = { ("no such object in %s"):format(where) }
    if record.url then
      content.lines[2] = record.url
      content.copy_lines = { record.url }
    end
    if record.unsafe then
      content.lines[#content.lines + 1] = ("not fetched from here: the repository sets %s"):format(
        plain(record.unsafe)
      )
    elseif record.fetch then
      local keys = keymaps.keylist((require("hover.config").get().git_keys or {}).fetch)
      if keys[1] then
        content.lines[#content.lines + 1] = ("%s fetches from %s"):format(keys[1], REMOTE)
      end
      content.git_fetch = true
    end
  elseif record.status == "ambiguous" then
    content.lines = { ("more than one object in %s starts with this"):format(where) }
  elseif record.status == "no_repo" then
    content.lines = {
      commit.repo and ("no repository %s here"):format(commit.repo) or "not in a git repository",
    }
  else
    content.lines = { "git show failed" }
  end
  return content
end

--- Preview the commit `target` names.
---
--- Asked for (`opts.requested`) it always answers through `on_result`, with a sentence where there is no commit. By
--- itself it answers `nil` where there is nothing to say.
---@param target Hover.Target
---@param opts Hover.PreviewOpts
---@param on_result fun(content: Hover.Content|nil)
---@param bufnr? integer
---@return Hover.Content|nil
function M.preview(target, opts, on_result, bufnr)
  local requested = opts.requested == true
  local max = opts.max_lines or 20
  local commit = target.commit
    or M.commit_of(commit_ref.parse(target.raw) or { sha = target.raw }, bufnr)

  if not commit.sha:match("^%x+$") or #commit.sha < 7 or #commit.sha > 40 then
    return requested and { lines = { "not a commit id" }, transient = true } or nil
  end

  -- A commit is a commit. A miss is looked up again for somebody who asks.
  local known = M.known(commit)
  if known and (known.status == "local" or not requested) then
    if not requested and silent(commit, known) then
      return nil
    end
    return content_of(commit, known, max)
  end

  if requested and vim.fn.executable("git") ~= 1 then
    return { lines = { "git is not available" }, title = name_of(commit), transient = true }
  end
  if not commit.repo and not commit.root then
    return requested and content_of(commit, { status = "no_repo", at = 0 }, max) or nil
  end

  local over = false
  local stop ---@type fun()|nil

  ---@param record Hover.CommitRecord
  local function finish(record)
    record.at = uv.hrtime()
    if over then
      return
    end
    over = true
    records():put(key_of(commit), record)
    if not requested and silent(commit, record) then
      on_result(nil)
    else
      on_result(content_of(commit, record, max))
    end
  end

  ---@param dir string
  ---@param full string
  local function found(dir, full)
    if over then
      return
    end
    stop = show(dir, full, false, function(res)
      local head, body, stat = (res.ok and res.stdout or ""):match("^(%Z*)%z(%Z*)%z(.*)$")
      if not head then
        return finish({ status = "failed", dir = dir })
      end
      finish({
        status = "local",
        dir = dir,
        full = full,
        head = plain_lines(head),
        body = plain_lines(body),
        stat = plain_lines(stat),
      })
    end).stop
  end

  --- No commit, but git may know the id all the same: the id of a file or a tree.
  ---@param resolved Lib.Git.CommitRefResolved
  ---@param otherwise fun(resolved: Lib.Git.CommitRefResolved)
  local function other_object(resolved, otherwise)
    stop = show(resolved.dir, commit.sha, false, function(res)
      if over then
        return
      elseif not res.ok then
        return otherwise(resolved)
      end
      local body = plain_lines(res.stdout)
      finish({
        status = "local",
        other = true,
        dir = resolved.dir,
        full = commit.sha,
        body = #body > 0 and body or { "(no output)" },
      })
    end).stop
  end

  ---@param resolved Lib.Git.CommitRefResolved
  local function missing(resolved)
    commit_ref.url_async(resolved, {}, function(url)
      if over then
        return
      end
      scan(resolved.dir, function(settings)
        finish({
          status = "missing",
          dir = resolved.dir,
          url = url,
          unsafe = settings and settings.remote and settings.fetch or nil,
          fetch = settings ~= nil and settings.remote and not settings.fetch,
        })
      end)
    end)
  end

  if requested or commit.repo then
    local ref = { sha = commit.sha, repo = commit.repo, to = commit.to }
    commit_ref.resolve_async(ref, { dir = commit.root, cache = false }, function(resolved)
      if over then
        return
      elseif resolved.status == "local" then
        found(resolved.dir, resolved.full)
      elseif resolved.status == "missing" and resolved.dir then
        if requested then
          other_object(resolved, missing)
        else
          missing(resolved)
        end
      else
        finish({ status = resolved.status, dir = resolved.dir })
      end
    end)
  else
    local root = commit.root --[[@as string]]
    stop = batch.check(root, commit.sha, function(status, full)
      if status == "local" and full then
        found(root, full)
      else
        finish({ status = status, dir = root })
      end
    end)
  end

  return {
    lines = { "reading the object…" },
    title = name_of(commit),
    pending = true,
    -- Not a word on screen about something that may turn out to be nothing.
    quiet = not requested,
    cancel = function()
      over = true
      if stop then
        stop()
      end
    end,
  }
end

--- Fetch a missing commit from `origin`. On a key only: this is the one request to the network here.
---
--- A whole id is asked for by itself; a short one cannot be named to a server, so the branches are fetched. No hook,
--- no maintenance run and no submodule comes with it, and only the usual transports.
---@param commit Hover.Commit
---@param on_done fun(ok: boolean, err: string|nil)
---@return nil
function M.fetch(commit, on_done)
  local record = records():get(key_of(commit))
  if not record or record.status ~= "missing" or not record.dir then
    return on_done(false, "nothing to fetch")
  end
  local dir = record.dir
  scan(dir, function(settings)
    if not settings or settings.fetch then
      return on_done(
        false,
        settings and ("the repository sets %s"):format(plain(settings.fetch))
          or "the configuration of the repository could not be read"
      )
    end
    if not settings.remote then
      return on_done(false, ("the repository has no remote %s"):format(REMOTE))
    end
    local args = {
      "-c",
      "core.hooksPath=/dev/null",
      "-c",
      "core.fsmonitor=false",
      "-c",
      "gc.auto=0",
      "-c",
      "maintenance.auto=false",
      "fetch",
      "--no-tags",
      "--no-recurse-submodules",
      "--quiet",
      "--",
      REMOTE,
    }
    if #commit.sha == 40 and commit.sha:match("^%x+$") then
      args[#args + 1] = commit.sha
    end
    run(args, {
      dir = dir,
      timeout_ms = 60000,
      env = {
        GIT_TERMINAL_PROMPT = "0",
        GIT_ALLOW_PROTOCOL = "file:git:http:https:ssh",
        -- ssh asks on the terminal Neovim draws on, otherwise
        SSH_ASKPASS_REQUIRE = "force",
      },
    }, function(res)
      if not res.ok then
        local why = plain_lines(res.stderr or "")
        return on_done(false, res.timed_out and "git fetch timed out" or why[#why])
      end
      commit_ref.clear_cache(dir)
      records():put(key_of(commit), nil)
      on_done(true)
    end)
  end)
end

--- A check for the answer of git: is the reader still where they asked from, and `win`, the window of the hover,
--- still there? A split takes the focus, so an answer that comes after they have gone on opens nothing and says so.
---@param win integer
---@param title string
---@return fun(): boolean
local function still_there(win, title)
  local from, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
  return function()
    if
      api.nvim_win_is_valid(win)
      and api.nvim_get_current_win() == from
      and api.nvim_win_get_buf(from) == buf
    then
      return true
    end
    notify.info(("%s is not opened: you have left the place you asked from"):format(title))
    return false
  end
end

---@param win integer The window of the hover, which is split.
---@param record Hover.CommitRecord
---@param title string
---@param there fun(): boolean
local function open_split(win, record, title, there)
  show(record.dir, record.full, true, function(res)
    if not res.ok then
      notify.warn(("%s: git show failed"):format(title))
      return
    end
    if not there() then
      return
    end
    local buf = api.nvim_create_buf(false, true)
    api.nvim_buf_set_lines(buf, 0, -1, false, plain_lines((res.stdout:gsub("%z", "\n\n"))))
    pcall(
      api.nvim_buf_set_name,
      buf,
      ("hover://commit/%s/%s"):format(vim.fs.basename(record.dir), record.full:sub(1, 8))
    )
    vim.bo[buf].filetype = "git"
    vim.bo[buf].bufhidden = "wipe"
    vim.bo[buf].modifiable = false
    vim.bo[buf].readonly = true
    local split = api.nvim_open_win(buf, true, { split = "below", win = win })
    vim.keymap.set("n", "q", function()
      pcall(api.nvim_win_close, split, true)
    end, { buffer = buf, nowait = true, desc = "close the commit" })
  end)
end

--- Open the whole commit, patch included, in a split of `win`: with gopath.nvim where it is installed (its view knows
--- the way from a line of the diff to the file), else in a buffer of our own. Also of our own where the repository
--- names programs that a plain `git show` would start.
---@param commit Hover.Commit
---@param win integer
---@return boolean opening
function M.open(commit, win)
  local record = M.known(commit)
  if not record or record.status ~= "local" then
    return false
  end
  local title = name_of(commit)
  local ok, view = pcall(require, "gopath.open.commit")
  local there = still_there(win, title)
  scan(record.dir, function(settings)
    if not there() then
      return
    end
    if
      ok
      and settings
      and not settings.view
      and not record.other
      and type(view) == "table"
      and view.open
    then
      api.nvim_set_current_win(win)
      local result = {
        kind = "commit",
        path = title,
        commit = { sha = record.full, dir = record.dir },
      }
      if pcall(view.open, result, "split") then
        return
      end
    end
    open_split(win, record, title, there)
  end)
  return true
end

return M
