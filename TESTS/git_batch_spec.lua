---@diagnostic disable: need-check-nil, duplicate-set-field
-- TESTS/git_batch_spec.lua -- `hover.git_batch`: one running git answers "is this a commit", and goes away.

local here = debug.getinfo(1, "S").source:sub(2):match("(.*[/\\])") or "./"

describe("hover.git_batch", function()
  local F = dofile(here .. "git_fixture.lua")
  local batch = require("hover.git_batch")
  local saved = { idle = batch.IDLE_MS, max = batch.MAX }
  local root, watch

  ---@return string|nil status, string|nil full
  local function check(dir, sha)
    local status, full
    batch.check(dir, sha, function(s, f)
      status, full = s, f
    end)
    assert.is_nil(status, "the answer never comes before the call is over")
    vim.wait(5000, function()
      return status ~= nil
    end, 5)
    return status, full
  end

  before_each(function()
    F.isolate()
    root = F.tmp()
    watch = F.watch()
  end)

  after_each(function()
    batch.stop_all()
    batch.IDLE_MS, batch.MAX = saved.idle, saved.max
    watch.restore()
    vim.fn.delete(root, "rf")
  end)

  it("tells a commit from none, with one process for all questions", function()
    local dir = F.repo(root, "one")
    local short, full = F.commit(dir, "first")
    local tree = F.git(dir, "rev-parse", "HEAD^{tree}")
    watch.calls = {}
    local status, id = check(dir, short)
    assert.same({ "local", full }, { status, id })
    assert.equals("missing", (check(dir, "a1b2c3d4")))
    assert.equals("missing", (check(dir, tree)), "a tree is no commit")
    assert.equals(1, #watch.calls)
  end)

  it("sees a commit made after it was started", function()
    local dir = F.repo(root, "one")
    F.commit(dir, "first")
    assert.equals("missing", (check(dir, "a1b2c3d4")))
    local short = F.commit(dir, "second")
    assert.equals("local", (check(dir, short)))
  end)

  it(
    "keeps the answers in order when several are asked at once, a cancelled one among them",
    function()
      local dir = F.repo(root, "one")
      local short = F.commit(dir, "first")
      local got = {}
      batch.check(dir, "a1b2c3d4", function(s)
        got.first = s
      end)
      batch.check(dir, "b1b2c3d4", function(s)
        got.cancelled = s
      end)()
      batch.check(dir, short, function(s)
        got.last = s
      end)
      vim.wait(5000, function()
        return got.last ~= nil
      end, 5)
      assert.same({ first = "missing", last = "local" }, got)
    end
  )

  it("writes nothing but hex digits, and answers for a folder without a repository", function()
    local dir = F.repo(root, "one")
    F.commit(dir, "first")
    watch.calls = {}
    for _, no in ipairs({ "HEAD", "--help", "a1b2c3d4\nHEAD", "a1b2c3d4 x", "" }) do
      assert.equals("failed", (check(dir, no)))
    end
    assert.equals(0, #watch.calls)
    vim.fn.mkdir(root .. "/plain", "p")
    vim.env.GIT_CEILING_DIRECTORIES = root
    assert.equals("failed", (check(root .. "/plain", "a1b2c3d4")))
    vim.env.GIT_CEILING_DIRECTORIES = nil
  end)

  it("asks no remote for a missing object, whatever the repository allows itself", function()
    if F.windows then
      print("n/a  the marker is written by a shell")
      return
    end
    local dir = F.repo(root, "one")
    F.commit(dir, "first")
    local marker = root .. "/ran"
    local env
    local counted = vim.system
    vim.system = function(cmd, opts, ...)
      env = opts and opts.env or env
      return counted(cmd, opts, ...)
    end
    F.git(dir, "config", "core.repositoryFormatVersion", "1")
    F.git(dir, "config", "extensions.partialClone", "origin")
    F.git(dir, "config", "remote.origin.promisor", "true")
    F.git(dir, "config", "remote.origin.url", "ext::touch " .. marker)
    F.git(dir, "config", "protocol.ext.allow", "always")
    env = nil
    assert.equals("missing", (check(dir, ("a1b2c3d4"):rep(5))))
    vim.system = counted
    vim.wait(300)
    -- Two locks, because a git knows the first one only since 2.44: named here, as either is enough for this git.
    assert.equals("1", env.GIT_NO_LAZY_FETCH)
    assert.equals("none", env.GIT_ALLOW_PROTOCOL)
    assert.is_nil(vim.uv.fs_stat(marker))
  end)

  it("ends the process when nobody asks any more, and keeps few of them", function()
    local dirs = {}
    for i = 1, 3 do
      dirs[i] = F.repo(root, "r" .. i)
      F.commit(dirs[i], "first")
    end
    batch.MAX = 2
    for _, dir in ipairs(dirs) do
      check(dir, "a1b2c3d4")
    end
    assert.is_nil(batch.running()[dirs[1]], "the one unused for longest went")
    assert.equals(2, vim.tbl_count(batch.running()))
    batch.IDLE_MS = 20
    local pid = batch.running()[dirs[3]]
    check(dirs[3], "a1b2c3d4")
    assert.is_true(vim.wait(5000, function()
      return batch.running()[dirs[3]] == nil and vim.uv.kill(pid, 0) ~= 0
    end, 10))
  end)

  it("@spawn goes with a Neovim that is killed", function()
    if F.windows then
      print("n/a  KILL is a POSIX signal; the closed pipe is the same there")
      return
    end
    local dir = F.repo(root, "one")
    F.commit(dir, "first")
    local lib = vim.fs.dirname(vim.api.nvim_get_runtime_file("lua/lib/nvim/git/init.lua", false)[1])
    local script = root .. "/child.lua"
    F.write(
      script,
      ([[
      vim.opt.rtp:prepend(%q)
      vim.opt.rtp:prepend(%q)
      local batch = require("hover.git_batch")
      batch.check(%q, "a1b2c3d4", function()
        vim.fn.writefile({ tostring(batch.running()[%q]) }, %q)
      end)
      vim.wait(60000)
    ]]):format(
        vim.fs.normalize(lib .. "/../../../.."),
        vim.fn.getcwd(),
        dir,
        dir,
        root .. "/pid"
      )
    )
    local child = vim.system({ vim.v.progpath, "--clean", "--headless", "-l", script })
    vim.wait(10000, function()
      return (vim.uv.fs_stat(root .. "/pid") or { size = 0 }).size > 1
    end, 20)
    local pid = tonumber(vim.fn.readfile(root .. "/pid")[1])
    assert.equals(0, vim.uv.kill(pid, 0))
    child:kill(9)
    assert.is_true(vim.wait(5000, function()
      return vim.uv.kill(pid, 0) ~= 0
    end, 10))
  end)
end)
