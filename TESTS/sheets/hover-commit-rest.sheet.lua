-- Feature hover.commit-rest (TESTS/sheets/features.lua).
-- Resting on a commit id, with real keys and the real trigger: the float opens for a commit, stays away for a hex word
-- that is none, says that a commit is missing where the text names the repository, fetches it on `gF` -- from a remote
-- that is a folder of the sandbox, so nothing leaves the machine -- and opens it with `gf`. git runs for real against
-- sandbox repositories without any configuration of the machine; fixed dates, so the ids are the same on every run.
return {
  id = "hover.commit-rest",
  feature = "hover.commit-rest",
  title = "hover.nvim: resting on a commit id shows the commit, gF fetches a missing one, gf opens it",
  engine = "rpc",
  sizes = { { rows = 24, cols = 80 } },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
      vim.o.laststatus = 0; vim.o.ruler = false; vim.o.updatetime = 50
      vim.cmd("filetype on") -- hover attaches its CursorHold to a buffer on FileType
      -- its own split, whether gopath.nvim is installed here or not
      package.preload["gopath.open.commit"] = function() error("not installed") end
      require("hover").enable({ delay_ms = 20 })]],
      note = "hover with its defaults, a short pause",
    },
    {
      lua = [[_G.sandbox()
      vim.env.GIT_CONFIG_GLOBAL = vim.fn.has("win32") == 1 and "NUL" or "/dev/null"
      vim.env.GIT_CONFIG_NOSYSTEM = "1"
      vim.env.REPOS_DIR = _G.root .. "/repos"
      local env = { GIT_AUTHOR_NAME = "sheet", GIT_AUTHOR_EMAIL = "sheet@example.test",
        GIT_COMMITTER_NAME = "sheet", GIT_COMMITTER_EMAIL = "sheet@example.test",
        GIT_AUTHOR_DATE = "2026-01-02T03:04:05Z", GIT_COMMITTER_DATE = "2026-01-02T03:04:05Z" }
      local function git(dir, ...)
        local res = vim.system({ "git", ... }, { cwd = dir, env = env, text = true }):wait()
        assert(res.code == 0, table.concat({ "git", ... }, " ") .. ": " .. (res.stderr or ""))
        return vim.trim(res.stdout or "")
      end
      -- a usable id has a digit and a letter; the dates are fixed, so this always ends at the same commit
      local function commit(dir, message)
        vim.fn.mkdir(dir, "p")
        git(dir, "init", "-q", "-b", "main")
        for i = 1, 50 do
          vim.fn.writefile({ message, tostring(i) }, dir .. "/notes.md")
          git(dir, "add", "-A")
          git(dir, "commit", "-q", "-m", message)
          local sha = git(dir, "rev-parse", "HEAD"):sub(1, 9)
          if sha:find("%d") and sha:find("%a") and not sha:match("^%d+[eE]%d+$") then return sha end
        end
      end
      local here = commit(_G.root, "resolver: first notes")
      commit(_G.root .. "/repos/tool", "tool: start")
      local there = commit(_G.root .. "/origin", "tool: made elsewhere")
      git(_G.root .. "/repos/tool", "remote", "add", "origin", _G.root .. "/origin")
      _G.open("log.md", "log", "fixed in " .. here .. " yesterday", "the word a1b2c3d4 is none",
        "and tool@" .. there .. " too", "end")
      vim.api.nvim_win_set_cursor(0, { 1, 0 })]],
      note = "a log that names a commit of its repository, a hex word, and a commit another one does not have yet",
    },
    { keys = "j2w", note = "down to the line, onto the id" },
    {
      wait = [[_G.float() ~= nil and _G.float_text():find("resolver: first notes", 1, true) ~= nil]],
      timeout = 8000,
      note = "the pause alone shows the commit",
    },
    { expect = [[_G.has(_G.float_text(), "1 file changed")]], note = "with its files" },
    { keys = "j", note = "on, to the hex word that is no commit" },
    { wait = [[_G.float() == nil]], note = "the float goes" },
    {
      -- not `settle`: the git that answers this question stays, by design
      wait = [[require("hover.preview.git").known({ root = _G.root, sha = "a1b2c3d4" }) ~= nil]],
      timeout = 8000,
      note = "git was asked about the word and knows no such commit",
    },
    { expect = [[_G.float() == nil]], note = "and none comes" },
    { keys = "j", note = "on, to the commit of the other repository" },
    {
      wait = [[_G.float() ~= nil and _G.float_text():find("no such object in tool", 1, true) ~= nil]],
      timeout = 8000,
      note = "it is not there, and the float says so",
    },
    {
      expect = [[_G.has(_G.float_text(), "gF fetches from origin")]],
      note = "and which key fetches it",
    },
    { keys = "gF", note = "fetch it" },
    {
      wait = [[_G.float() ~= nil and _G.float_text():find("tool: made elsewhere", 1, true) ~= nil]],
      timeout = 15000,
      note = "the same float shows the commit",
    },
    { keys = "gf", note = "open it" },
    {
      wait = [[vim.bo.filetype == "git" and _G.float() == nil]],
      timeout = 8000,
      note = "in a split",
    },
    {
      expect = [[_G.has(table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n"), "+tool: made elsewhere")]],
      note = "with the patch",
    },
    { keys = "q", note = "close it" },
    {
      wait = [[vim.api.nvim_buf_get_name(0):find("log.md", 1, true) ~= nil]],
      note = "back in the log",
    },
  },
  judge = {
    "Resting on the id opens the commit without a flash of a placeholder, and the hex word opens nothing",
  },
}
