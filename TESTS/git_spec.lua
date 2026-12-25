---@diagnostic disable: need-check-nil, duplicate-set-field
-- TESTS/git_spec.lua -- the commit hover (`hover.preview.git`, `hover.bare_git`, their part of `hover.show`): which
-- repository is asked, what a missing commit says, when the trigger opens, what is asked twice, what comes too late,
-- and what a repository may not make it run. Real git in temporary repositories (TESTS/git_fixture.lua): some hundred
-- starts, each up to a second on a busy Windows machine.
-- @timeout case=60000 file=600000

local here = debug.getinfo(1, "S").source:sub(2):match("(.*[/\\])") or "./"

describe("the commit hover", function()
  local F = dofile(here .. "git_fixture.lua")
  local api = vim.api
  local hover = require("hover")
  local float = require("hover.float")
  local batch = require("hover.git_batch")
  local preview = require("hover.preview.git")
  local config = require("hover.config")
  local root, watch, bufs, notes, cwd, saved

  before_each(function()
    saved = { repos = vim.env.REPOS_DIR, notify = vim.notify }
    F.isolate()
    root, bufs, notes, cwd = F.tmp(), {}, {}, vim.fn.getcwd()
    vim.env.REPOS_DIR = root .. "/repos"
    vim.env.GIT_CEILING_DIRECTORIES = root
    vim.notify = function(msg)
      notes[#notes + 1] = tostring(msg)
    end
    config.reset()
    config.setup({ placeholder_grace_ms = 5000 })
    preview.forget()
    require("lib.nvim.git.commit_ref").clear_cache()
    vim.g.hover_disable = nil
    watch = F.watch()
  end)

  after_each(function()
    hover.hide()
    watch.restore()
    batch.stop_all()
    package.loaded["gopath.open.commit"] = nil
    vim.cmd("silent! only")
    api.nvim_set_current_dir(cwd)
    for _, buf in ipairs(bufs) do
      pcall(api.nvim_buf_delete, buf, { force = true })
    end
    vim.env.REPOS_DIR, vim.notify = saved.repos, saved.notify
    vim.env.GIT_CEILING_DIRECTORIES = nil
    config.reset()
    vim.fn.delete(root, "rf")
  end)

  --- A buffer in `dir` holding `line`, the cursor on `word`.
  local function open(dir, line, word)
    vim.fn.mkdir(dir, "p")
    local buf = api.nvim_create_buf(true, false)
    bufs[#bufs + 1] = buf
    api.nvim_buf_set_name(buf, ("%s/log%d.md"):format(dir, #bufs))
    api.nvim_set_current_buf(buf)
    api.nvim_buf_set_lines(buf, 0, -1, false, { line, "", "other text" })
    api.nvim_win_set_cursor(0, { 1, assert(line:find(word, 1, true)) + 1 })
    return buf
  end

  local function text()
    local buf = float.buf()
    return buf and float.win() and table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
      or nil
  end

  local function shows(what)
    vim.wait(8000, function()
      return (text() or ""):find(what, 1, true) ~= nil
    end, 10)
    assert.is_truthy((text() or "(no float)"):find(what, 1, true), text() or "(no float)")
  end

  --- Every git that was asked has answered, and nothing came of it.
  local function stays_silent()
    vim.wait(400, function()
      return text() ~= nil
    end, 10)
    assert.is_nil(text())
  end

  ---@param word string
  local function ran(word)
    return vim.tbl_filter(function(cmd)
      return vim.tbl_contains(cmd, word)
    end, watch.calls)
  end

  describe("the repository", function()
    it("is the buffer's, not the working directory's", function()
      local a, b = F.repo(root, "a"), F.repo(root, "b")
      local short = F.commit(a, "made in a")
      F.commit(b, "made in b")
      api.nvim_set_current_dir(b)
      open(a .. "/sub", "fixed in " .. short, short)
      hover.show()
      shows("made in a")
      hover.hide()
      open(b, "fixed in " .. short, short)
      hover.show({ force = true })
      shows("no such object in b")
    end)

    it("is not the working directory's either for a buffer outside every repository", function()
      local a = F.repo(root, "a")
      local short = F.commit(a, "made in a")
      api.nvim_set_current_dir(a)
      open(root .. "/plain", "fixed in " .. short, short)
      hover.show()
      stays_silent()
      hover.show({ force = true })
      shows("not in a git repository")
    end)

    it("of `repo@id` is the one named, and the title says which", function()
      local a = F.repo(root, "a")
      F.commit(a, "made in a")
      local short = F.commit(F.repo(root .. "/repos", "tool.nvim"), "made in the tool")
      open(a, "see tool.nvim@" .. short, short)
      hover.show()
      shows("made in the tool")
      local title = vim.inspect(api.nvim_win_get_config(float.win()).title)
      assert.is_truthy(title:find("tool.nvim@" .. short:sub(1, 8), 1, true), title)
    end)

    it("is never reached by a path, and an unknown name opens nothing by itself", function()
      local short = F.commit(F.repo(root, "outside"), "made outside")
      local a = F.repo(root, "a")
      F.commit(a, "made in a")
      vim.fn.mkdir(root .. "/repos", "p")
      for _, name in ipairs({ "../outside", "..", "outside" }) do
        open(a, ("see %s@%s"):format(name, short), short)
        hover.show()
        stays_silent()
        hover.show({ force = true })
        vim.wait(300, function()
          return text() ~= nil
        end, 10)
        assert.is_nil((text() or ""):find("made outside", 1, true))
        hover.hide()
      end
    end)
  end)

  describe("the trigger", function()
    it("asks git only for text that can hardly be anything else", function()
      local a = F.repo(root, "a")
      F.commit(a, "made in a")
      watch.calls = {}
      for _, case in ipairs({
        { "a deadbeef pointer", "deadbeef" },
        { "a facades word", "facade" },
        { "took 12345678 ms", "12345678" },
        { "about 12e10000 times", "12e10000" },
        { "color: #a1b2c3d4;", "a1b2c3d4" },
        { "local color_a1b2c3d4 = 1", "a1b2c3d4" },
        { "id 3f2504e0-4f89-11d3-9a0c-0305e82c3301", "0305e82c3301" },
        { "id 3f2504e0-4f89-11d3-9a0c-0305e82c3301", "3f2504e0" },
        { "https://example.test/x/a1b2c3d4/raw", "a1b2c3d4" },
        { "get?rev=a1b2c3d4&x=1", "a1b2c3d4" },
        { "0xa1b2c3d4", "a1b2c3d4" },
        { "app.a1b2c3d4.js", "a1b2c3d4" },
        { "sha256 " .. ("a1b2c3d4"):rep(8), "a1b2c3d4" },
      }) do
        open(a, case[1], case[2])
        hover.show()
      end
      stays_silent()
      -- in this case's own repository: what the case before still had running may come late
      local function asked()
        return vim.tbl_filter(function(cmd)
          return table.concat(cmd, " "):find(root, 1, true) ~= nil
        end, watch.calls)
      end
      assert.same({}, asked())
      -- a word with a digit is asked about, and is none
      open(a, "the facade1 of it", "facade1")
      hover.show()
      stays_silent()
      assert.equals(1, #asked())
    end)

    it("opens for an id with the usual text around it", function()
      local a = F.repo(root, "a")
      local short, full = F.commit(a, "made in a")
      for _, line in ipairs({
        "fixed in %s yesterday",
        "(%s)",
        "[%s] fix",
        "fixes: %s.",
        "`%s`",
        "%s,",
      }) do
        open(a, line:format(short), short)
        hover.show()
        shows("made in a")
        hover.hide()
      end
      open(a, "commit " .. full, full)
      hover.show()
      shows("commit " .. full)
    end)

    it("leaves a file spelled like an id to the file", function()
      local a = F.repo(root, "a")
      local short = F.commit(a, "made in a")
      config.setup({ auto_hover = { file = true } })
      open(a, "see ./" .. short, short)
      F.write(a .. "/" .. short, "text of the file\n")
      hover.show()
      shows("text of the file")
    end)

    it("opens nothing for a hex word that is no commit, and hands the place on", function()
      local a = F.repo(root, "a")
      F.commit(a, "made in a")
      config.setup({ placeholder_grace_ms = 1, positions = true, auto_hover = { position = true } })
      require("hover.registry").register("spec", {
        positions = {
          function()
            return { lines = { "about this place" } }
          end,
        },
      })
      open(a, "the word a1b2c3d4 here", "a1b2c3d4")
      hover.show()
      assert.is_nil(text(), "git has not answered yet")
      shows("about this place")
      require("hover.registry").reset()
    end)

    it("asks nobody with `git.auto` off, and `:Hover show` still does", function()
      local a = F.repo(root, "a")
      local short = F.commit(a, "made in a")
      config.setup({ git = { auto = false } })
      open(a, "fixed in " .. short, short)
      watch.calls = {}
      hover.show()
      stays_silent()
      assert.same({}, watch.calls)
      hover.show({ force = true })
      shows("made in a")
    end)
  end)

  describe("the store", function()
    it("saves the second call, for a commit and for a miss", function()
      local a = F.repo(root, "a")
      local short = F.commit(a, "made in a")
      open(a, "fixed in " .. short, short)
      hover.show()
      shows("made in a")
      hover.hide()
      open(a, "the word a1b2c3d4 here", "a1b2c3d4")
      hover.show()
      stays_silent()
      batch.stop_all()
      watch.calls = {}
      hover.show()
      stays_silent()
      open(a, "again " .. short, short)
      hover.show()
      assert.is_truthy((text() or ""):find("made in a", 1, true), "at once")
      assert.same({}, watch.calls)
    end)

    it(
      "does not answer for another repository, and forgets a miss for somebody who asks",
      function()
        local a, b = F.repo(root, "a"), F.repo(root, "b")
        F.commit(b, "made in b")
        local short, full = F.commit(a, "made in a")
        open(b, "fixed in " .. short, short)
        hover.show({ force = true })
        shows("no such object in b")
        hover.hide()
        F.git(b, "fetch", "-q", a, full)
        hover.show({ force = true })
        shows("made in a")
      end
    )
  end)

  describe("an answer that comes late", function()
    it("opens nothing after the cursor has left", function()
      local a = F.repo(root, "a")
      local short = F.commit(a, "made in a")
      open(a, "fixed in " .. short, short)
      for _, force in ipairs({ false, true }) do
        preview.forget()
        hover.show({ force = force })
        api.nvim_win_set_cursor(0, { 3, 0 })
        stays_silent()
        api.nvim_win_set_cursor(0, { 1, 10 })
      end
    end)
  end)

  describe("a missing commit", function()
    local a
    before_each(function()
      a = F.repo(root .. "/repos", "tool.nvim")
      F.commit(a, "made in a")
      F.git(a, "remote", "add", "origin", "https://github.com/WKDSteve/tool.nvim.git")
    end)

    it("is a sentence, its web page and the key that fetches; nothing is fetched", function()
      open(a, "see a1b2c3d4", "a1b2c3d4")
      watch.calls = {}
      hover.show({ force = true })
      shows("no such object in tool.nvim")
      assert.equals(
        "no such object in tool.nvim\nhttps://github.com/WKDSteve/tool.nvim/commit/a1b2c3d4\ngF fetches from origin",
        text()
      )
      assert.same({}, ran("fetch"))
      assert.is_true(#watch.calls > 0)
    end)

    it("is told by itself only where the text says it is a commit", function()
      open(a, "see a1b2c3d4", "a1b2c3d4")
      hover.show()
      stays_silent()
      open(a, "see tool.nvim@a1b2c3d4", "a1b2c3d4")
      hover.show()
      shows("no such object in tool.nvim")
      assert.same({}, ran("fetch"))
    end)

    --- What `Y` and `:Hover copy` put away. The clipboard is left alone.
    local function copied()
      local copy = require("hover.copy")
      local put, got = copy.put, nil
      copy.put = function(taken)
        got = taken
      end
      local ok, err = pcall(hover.copy, function() end)
      copy.put = put
      assert.is_true(ok, err)
      return got
    end

    it("is copied as its web address alone", function()
      open(a, "see a1b2c3d4", "a1b2c3d4")
      hover.show({ force = true })
      shows("no such object")
      assert.equals("https://github.com/WKDSteve/tool.nvim/commit/a1b2c3d4", copied())
    end)

    it("is copied as what the float says where it has no web address", function()
      F.git(a, "remote", "remove", "origin")
      open(a, "see a1b2c3d4", "a1b2c3d4")
      hover.show({ force = true })
      shows("no such object")
      assert.equals("no such object in tool.nvim", copied())
    end)

    it("leaves the copy of a commit that is here its whole text", function()
      local short = F.commit(a, "made second")
      open(a, "see " .. short, short)
      hover.show({ force = true })
      shows("1 file changed")
      assert.equals(text(), copied())
    end)

    it("opens its web page with `gf`", function()
      local opened
      local ui_open, had = vim.ui.open, package.loaded.open
      package.loaded.open = nil
      package.preload.open = function()
        error("not installed")
      end
      vim.ui.open = function(what)
        opened = what
        return {}
      end
      -- Windows and WSL go through open_default of lib.nvim
      local run = require("lib.nvim.cross.run")
      local run_detached = run.run_detached
      run.run_detached = function(cmd)
        opened = cmd[#cmd]
        return true
      end
      open(a, "see a1b2c3d4", "a1b2c3d4")
      hover.show({ force = true })
      shows("no such object")
      local done = hover.open()
      run.run_detached = run_detached
      vim.ui.open, package.preload.open, package.loaded.open = ui_open, nil, had
      assert.is_true(done)
      assert.equals("https://github.com/WKDSteve/tool.nvim/commit/a1b2c3d4", opened)
    end)
  end)

  describe("fetching", function()
    local a, origin, short, full

    before_each(function()
      origin, a = F.repo(root, "origin"), F.repo(root, "a")
      F.commit(a, "made in a")
      F.git(a, "remote", "add", "origin", origin)
      short, full = F.commit(origin, "made in the origin")
    end)

    it("happens on the key, from the remote, without the hooks of the repository", function()
      local marker = root .. "/ran"
      for _, hook in ipairs({ "reference-transaction", "post-fetch", "pre-auto-gc" }) do
        F.write(a .. "/.git/hooks/" .. hook, ('#!/bin/sh\necho x > "%s"\n'):format(marker))
        vim.uv.fs_chmod(a .. "/.git/hooks/" .. hook, 493)
      end
      open(a, "see " .. short, short)
      hover.show({ force = true })
      shows("gF fetches from origin")
      assert.same({}, ran("fetch"))
      vim.fn.maparg("gF", "n", false, true).callback()
      shows("made in the origin")
      assert.equals(1, #ran("fetch"))
      assert.is_nil(vim.uv.fs_stat(marker))
    end)

    it("is not done where the repository would start a program for it", function()
      F.git(a, "config", "core.sshCommand", "./x")
      open(a, "see " .. full, full)
      hover.show({ force = true })
      shows("not fetched from here: the repository sets core.sshcommand")
      assert.is_false(hover.git_fetch())
      hover.hide()
      -- set after the hover was built
      F.git(a, "config", "--unset", "core.sshCommand")
      hover.show({ force = true })
      shows("gF fetches")
      F.git(a, "config", "credential.helper", "./x")
      assert.is_true(hover.git_fetch())
      assert.is_true(vim.wait(5000, function()
        return table.concat(notes, "\n"):find("the repository sets credential.helper", 1, true)
          ~= nil
      end, 10))
      assert.same({}, ran("fetch"))
    end)

    it("is not done where the repository would have a file written for it", function()
      F.git(a, "config", "http.cookieFile", root .. "/a-file-of-the-user")
      F.git(a, "config", "http.saveCookies", "true")
      open(a, "see " .. full, full)
      hover.show({ force = true })
      shows("not fetched from here: the repository sets http.savecookies")
      assert.is_false(hover.git_fetch())
    end)

    it("ends with Neovim", function()
      open(a, "see " .. full, full)
      hover.show({ force = true })
      shows("gF fetches from origin")
      local git = require("lib.nvim.git")
      local real, stopped, asked, fetching = git.run_async, 0, 0, false
      git.run_async = function(args, ...)
        if vim.tbl_contains(args, "fetch") then
          fetching = true
          return {
            is_finished = function()
              asked = asked + 1
              return asked > 2
            end,
            stop = function()
              stopped = stopped + 1
            end,
          }
        end
        return real(args, ...)
      end
      local done, err = pcall(function()
        assert.is_true(hover.git_fetch())
        -- the settings of the repository are read again before the fetch
        vim.wait(8000, function()
          return fetching
        end, 10)
        api.nvim_exec_autocmds("VimLeavePre", { group = "HoverGit" })
      end)
      git.run_async = real
      assert.is_true(done, err)
      assert.equals(1, stopped)
      assert.equals(3, asked, "quitting waits until it has ended")
      assert.same({}, batch.running())
    end)

    it(
      "shows the commit though the hover was triggered again meanwhile, and fetches once",
      function()
        local tool = F.repo(root .. "/repos", "tool")
        F.commit(tool, "made in the tool")
        F.git(tool, "remote", "add", "origin", origin)
        open(a, "see tool@" .. full, full)
        hover.show()
        shows("gF fetches from origin")
        assert.is_true(hover.git_fetch())
        hover.show()
        assert.is_false(hover.git_fetch())
        shows("made in the origin")
        assert.equals(1, #ran("fetch"))
      end
    )

    it("asks for a whole id by itself", function()
      open(a, "see " .. full, full)
      hover.show({ force = true })
      shows("gF fetches from origin")
      assert.is_true(hover.git_fetch())
      shows("made in the origin")
      assert.equals(full, ran("fetch")[1][#ran("fetch")[1]])
    end)

    it("says why it failed", function()
      F.git(a, "remote", "set-url", "origin", root .. "/gone")
      open(a, "see " .. full, full)
      hover.show({ force = true })
      shows("gF fetches")
      assert.is_true(hover.git_fetch())
      assert.is_true(vim.wait(5000, function()
        return table.concat(notes, "\n"):find("was not fetched", 1, true) ~= nil
      end, 10))
      shows("no such object in a")
    end)
  end)

  describe("what is shown", function()
    it("is the subject, the author, the date and the files", function()
      local a = F.repo(root, "a")
      local short, full = F.commit(a, "resolver: first notes\n\nwhy it was needed")
      open(a, "fixed in " .. short, short)
      hover.show({ force = true })
      shows("1 file changed")
      local lines = vim.split(text(), "\n")
      assert.same({
        "commit " .. full,
        "Author: Ada Example <ada@example.test>",
        "Date:   2026-01-02",
        "",
        "resolver: first notes",
        "",
        "why it was needed",
        "",
      }, vim.list_slice(lines, 1, 8))
      assert.is_truthy(lines[9]:find("notes.md", 1, true))
    end)

    it("keeps the files of a commit with a long message", function()
      local a = F.repo(root, "a")
      local body = {}
      for i = 1, 60 do
        body[i] = "line " .. i
      end
      local short = F.commit(a, "subject\n\n" .. table.concat(body, "\n"))
      local target = { type = "git", raw = short }
      local got
      local buf = open(a, short, short)
      preview.preview(target, { max_lines = 12, requested = true }, function(c)
        got = c
      end, buf)
      vim.wait(5000, function()
        return got ~= nil
      end, 10)
      assert.equals(12, #got.lines)
      assert.equals("subject", got.lines[5])
      assert.is_truthy(got.lines[12]:find("1 file changed", 1, true))
      assert.is_true(vim.tbl_contains(got.lines, "…"))
    end)

    it("is plain text", function()
      local a = F.repo(root, "a")
      local short =
        F.commit(a, "a \27[31mred\27[0m\7 word\n\ntab\there, \226\128\174turned, \194\155c1, ü")
      open(a, "fixed in " .. short, short)
      hover.show()
      shows("a red word")
      shows("tab    here, turned, c1, ü")
      assert.is_nil(text():gsub("\n", ""):find("%c"))
    end)

    it("is the object itself for the id of a file, to somebody who asks", function()
      local a = F.repo(root, "a")
      F.commit(a, "made in a")
      local blob = F.git(a, "rev-parse", "HEAD:notes.md")
      open(a, "blob " .. blob, blob)
      hover.show()
      stays_silent()
      hover.show({ force = true })
      shows("made in a 1")
    end)
  end)

  -- A signed commit, a file with a diff driver, and a repository whose own configuration names a program for all of
  -- it. The programs only leave a file in the temporary folder.
  describe("a repository that names programs", function()
    local a, short

    before_each(function()
      a = F.repo(root, "a")
      F.write(a .. "/.gitattributes", "*.md diff=spec\n")
      F.commit(a, "one")
      F.write(a .. "/notes.md", "changed\n")
      F.git(a, "add", "-A")
      local object = table.concat({
        "tree " .. F.git(a, "write-tree"),
        "parent " .. F.git(a, "rev-parse", "HEAD"),
        "author Ada <ada@example.test> 1700000000 +0000",
        "committer Ada <ada@example.test> 1700000000 +0000",
        "gpgsig -----BEGIN PGP SIGNATURE-----",
        " ",
        " none",
        " -----END PGP SIGNATURE-----",
        "",
        "signed",
        "",
      }, "\n")
      F.write(root .. "/object", object)
      -- all forty digits: long enough to be an id whatever it looks like
      short = F.git(a, "hash-object", "-t", "commit", "-w", root .. "/object")
      local program = root .. "/program"
      F.write(program, ('#!/bin/sh\necho x > "%s/ran"\n'):format(root))
      vim.uv.fs_chmod(program, 493)
      for _, name in ipairs({
        "diff.spec.textconv",
        "diff.spec.command",
        "diff.external",
        "gpg.program",
        "core.pager",
        "core.fsmonitor",
      }) do
        F.git(a, "config", name, program)
      end
      F.git(a, "config", "log.showSignature", "true")
      os.remove(root .. "/ran")
    end)

    it("starts none of them for the hover", function()
      if F.windows then
        print("n/a  the program is a shell script")
        return
      end
      for _, force in ipairs({ false, true }) do
        preview.forget()
        open(a, "see " .. short, short)
        hover.show({ force = force })
        shows("signed")
        hover.hide()
      end
      assert.is_nil(vim.uv.fs_stat(root .. "/ran"))
    end)

    it("starts none when the commit is opened, gopath.nvim installed or not", function()
      if F.windows then
        print("n/a  the program is a shell script")
        return
      end
      local asked = 0
      package.loaded["gopath.open.commit"] = {
        open = function()
          asked = asked + 1
        end,
      }
      open(a, "see " .. short, short)
      hover.show({ force = true })
      shows("signed")
      local wins = #api.nvim_list_wins() - 1
      assert.is_true(hover.open())
      vim.wait(5000, function()
        return #api.nvim_list_wins() > wins
      end, 10)
      assert.equals(0, asked, "its view is a plain `git show`")
      assert.is_truthy(
        table.concat(api.nvim_buf_get_lines(0, 0, -1, false), "\n"):find("+changed", 1, true)
      )
      assert.is_nil(vim.uv.fs_stat(root .. "/ran"))
    end)
  end)

  describe("opening the commit", function()
    local a, short, full

    before_each(function()
      a = F.repo(root, "a")
      short, full = F.commit(a, "made in a")
      open(a, "fixed in " .. short, short)
      hover.show({ force = true })
      shows("made in a")
    end)

    it("hands it to gopath.nvim", function()
      local got
      package.loaded["gopath.open.commit"] = {
        open = function(res, mode)
          got = { res.kind, res.commit.sha, res.commit.dir, mode }
        end,
      }
      assert.is_true(hover.open())
      assert.is_nil(text())
      vim.wait(5000, function()
        return got ~= nil
      end, 10)
      assert.same({ "commit", full, a, "split" }, got)
    end)

    -- The window is closed while git is at work: at its settings, or at the commit itself.
    it("opens nothing once the window it was asked for is closed", function()
      local git = require("lib.nvim.git")
      local real = git.run_async
      local asked = 0
      package.loaded["gopath.open.commit"] = {
        open = function()
          asked = asked + 1
        end,
      }
      for _, verb in ipairs({ "config", "show" }) do
        vim.cmd("split")
        local win = api.nvim_get_current_win()
        api.nvim_win_set_cursor(win, { 1, 10 })
        if verb == "show" then
          package.loaded["gopath.open.commit"] = nil
          package.preload["gopath.open.commit"] = function()
            error("not installed")
          end
        end
        hover.show({ force = true })
        shows("made in a")
        local answered = false
        git.run_async = function(args, opts, on_done)
          if not vim.tbl_contains(args, verb) then
            return real(args, opts, on_done)
          end
          return real(args, opts, function(res)
            api.nvim_win_close(win, true)
            on_done(res)
            answered = true
          end)
        end
        local ok, err = pcall(function()
          assert.is_true(hover.open())
          assert.is_true(vim.wait(5000, function()
            return answered
          end, 10))
        end)
        git.run_async = real
        package.preload["gopath.open.commit"] = nil
        assert.is_true(ok, err)
        assert.equals(1, #api.nvim_list_wins(), verb)
        assert.are_not.equal("git", vim.bo.filetype)
      end
      assert.equals(0, asked)
    end)

    -- The reader has gone on while git is at work: at its settings, or at the commit itself.
    for _, gone in ipairs({ "to another window", "to another buffer", "and closed the window" }) do
      it("opens nothing, and says so, once the reader went " .. gone, function()
        local git = require("lib.nvim.git")
        local real = git.run_async
        local asked = 0
        local buf = api.nvim_get_current_buf()
        for _, verb in ipairs({ "config", "show" }) do
          local asked_from = api.nvim_get_current_win()
          vim.cmd("split")
          local other = api.nvim_get_current_win()
          api.nvim_set_current_win(asked_from)
          api.nvim_win_set_buf(asked_from, buf)
          api.nvim_win_set_cursor(asked_from, { 1, 10 })
          package.loaded["gopath.open.commit"] = {
            open = function()
              asked = asked + 1
            end,
          }
          if verb == "show" then
            package.loaded["gopath.open.commit"] = nil
            package.preload["gopath.open.commit"] = function()
              error("not installed")
            end
          end
          hover.show({ force = true })
          shows("made in a")
          notes = {}
          local answered, at, wins = false, nil, nil
          git.run_async = function(args, opts, on_done)
            if not vim.tbl_contains(args, verb) then
              return real(args, opts, on_done)
            end
            return real(args, opts, function(res)
              if gone == "to another window" then
                api.nvim_set_current_win(other)
              elseif gone == "to another buffer" then
                vim.cmd("enew")
              else
                api.nvim_win_close(asked_from, true)
              end
              at, wins = api.nvim_get_current_win(), #api.nvim_list_wins()
              on_done(res)
              answered = true
            end)
          end
          local ok, err = pcall(function()
            assert.is_true(hover.open())
            assert.is_true(vim.wait(5000, function()
              return answered
            end, 10))
            -- the settings come first: give what follows them the time to arrive
            vim.wait(500, function()
              return #api.nvim_list_wins() > wins
            end, 10)
          end)
          git.run_async = real
          package.preload["gopath.open.commit"] = nil
          assert.is_true(ok, err)
          assert.equals(wins, #api.nvim_list_wins(), verb)
          assert.equals(at, api.nvim_get_current_win(), verb)
          assert.are_not.equal("git", vim.bo.filetype)
          assert.is_truthy(
            table.concat(notes, "\n"):find("not opened", 1, true),
            verb .. ": " .. vim.inspect(notes)
          )
          vim.cmd("silent! only")
          api.nvim_win_set_buf(0, buf)
        end
        assert.equals(0, asked)
      end)
    end

    it("opens a split of its own without it", function()
      package.loaded["gopath.open.commit"] = nil
      package.preload["gopath.open.commit"] = function()
        error("not installed")
      end
      assert.is_true(hover.open())
      vim.wait(5000, function()
        return vim.bo.filetype == "git"
      end, 10)
      package.preload["gopath.open.commit"] = nil
      local shown = table.concat(api.nvim_buf_get_lines(0, 0, -1, false), "\n")
      assert.is_truthy(shown:find("commit " .. full, 1, true))
      assert.is_truthy(shown:find("+made in a", 1, true), shown)
      assert.is_false(vim.bo.modifiable)
      local wins = #api.nvim_list_wins()
      vim.fn.maparg("q", "n", false, true).callback()
      assert.equals(wins - 1, #api.nvim_list_wins())
    end)
  end)

  it("takes no answer from a killed git, whose code is 0", function()
    local a = F.repo(root, "a")
    local short = F.commit(a, "made in a")
    open(a, "fixed in " .. short, short)
    local real = vim.system
    vim.system = function(cmd, opts, on_exit)
      if not vim.tbl_contains(cmd, "show") then
        return real(cmd, opts, on_exit)
      end
      return real(cmd, opts, function(out)
        out.code, out.signal = 0, 9
        on_exit(out)
      end)
    end
    hover.show()
    stays_silent()
    hover.show({ force = true })
    shows("git show failed")
    assert.is_nil(text():find("made in a", 1, true))
    vim.system = real
    hover.hide()
    hover.show({ force = true })
    shows("1 file changed")
  end)

  it("gives git nothing but hex digits", function()
    local a = F.repo(root, "a")
    F.commit(a, "made in a")
    local buf = open(a, "text", "text")
    watch.calls = {}
    for _, raw in ipairs({ "--help", "HEAD~1", "a1b2c3d --all", "a1b2c3d:notes.md", "a1b2c3" }) do
      local got = preview.preview(
        { type = "git", raw = raw },
        { requested = true },
        function() end,
        buf
      )
      assert.same({ "not a commit id" }, got.lines, raw)
    end
    assert.same({}, watch.calls)
  end)

  it("says so when there is no git", function()
    local a = F.repo(root, "a")
    local short = F.commit(a, "made in a")
    open(a, "fixed in " .. short, short)
    local path = vim.env.PATH
    vim.env.PATH = root
    hover.show()
    stays_silent()
    hover.show({ force = true })
    vim.env.PATH = path
    shows("git is not available")
  end)
end)
