---@diagnostic disable: duplicate-set-field, need-check-nil
-- TESTS/open_outside_spec.lua -- on Windows and WSL what the float shows
-- goes to a program as one argument, never through one that reads it as command text (cmd.exe, wslview). Nothing is
-- started: the platform, `vim.system` and `jobstart` are replaced.

local URL = "https://example.com/ü?a=1&b=%20c#d"

---Run `fn` as on `os_name` ("windows"|"wsl"|"linux") and return the argv of what it started.
---@param os_name string
---@param fn fun()
---@return string[][]
local function started(os_name, fn)
  local seen = {}
  local real = {
    has = vim.fn.has,
    executable = vim.fn.executable,
    jobstart = vim.fn.jobstart,
    system = vim.system,
  }
  local names, saved = { "is_windows", "is_wsl", "is_macos" }, {}
  for _, name in ipairs(names) do
    saved[name] = package.loaded["lib.nvim.cross.platform." .. name]
    package.loaded["lib.nvim.cross.platform." .. name] = function()
      return name == "is_" .. os_name
    end
  end
  local flags =
    { win32 = os_name == "windows", wsl = os_name == "wsl", mac = false, macunix = false }
  vim.fn.has = function(feature)
    if flags[feature] ~= nil then
      return flags[feature] and 1 or 0
    end
    return real.has(feature)
  end
  vim.fn.executable = function()
    return 1
  end
  vim.fn.jobstart = function(argv)
    -- the program without its folder
    seen[#seen + 1] = vim.list_extend({ argv[1]:match("[^/\\]*$") }, argv, 2)
    return 1
  end
  vim.system = function(argv)
    seen[#seen + 1] = argv
    return { pid = 1 }
  end
  local ok, err = pcall(fn)
  vim.fn.has, vim.fn.executable, vim.fn.jobstart, vim.system =
    real.has, real.executable, real.jobstart, real.system
  for _, name in ipairs(names) do
    package.loaded["lib.nvim.cross.platform." .. name] = saved[name]
  end
  if not ok then
    error(err, 0)
  end
  return seen
end

local config = require("hover.config")
local hover = require("hover")
local registry = require("hover.registry")

describe("hover.open without open.nvim", function()
  local real_open, preload = package.loaded["open"], package.preload["open"]
  local buf, real_notify, notes

  before_each(function()
    registry.reset()
    config.reset()
    config.setup({ auto_hover = true, links = { web = true } })
    package.loaded["open"] = nil
    package.preload["open"] = function()
      error("module 'open' not found")
    end
    notes = {}
    real_notify = vim.notify
    vim.notify = function(msg)
      notes[#notes + 1] = msg
    end
    buf = vim.api.nvim_create_buf(true, true)
    vim.api.nvim_set_current_buf(buf)
  end)

  after_each(function()
    vim.notify = real_notify
    package.loaded["open"], package.preload["open"] = real_open, preload
    hover.hide()
    pcall(vim.api.nvim_buf_delete, buf, { force = true })
    registry.reset()
    config.reset()
  end)

  ---Show `target` (the preview is a fixed line, nothing is fetched) and open it.
  ---@param os_name string
  ---@param target string
  ---@return boolean opened
  ---@return string[][] seen
  local function open_target(os_name, target)
    registry.register("fake.nvim", {
      sources = {
        function()
          return target, { kind = "fake", col = 0, col_end = 3 }
        end,
      },
      previews = {
        url = function()
          return { lines = { "a page" } }
        end,
      },
    })
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "a link" })
    assert.is_true(hover.show({ force = true }))
    local opened
    local seen = started(os_name, function()
      opened = hover.open()
    end)
    return opened, seen
  end

  ---Nobody can be asked here: no screen. An older lib.nvim does not ask about an address at all.
  ---@return integer|nil
  local function refused()
    local said = table.concat(notes, "\n")
    return said:find("nobody can be asked", 1, true) or said:find("too old to ask", 1, true)
  end

  it("hands an address over unchanged", function()
    for _, os_name in ipairs({ "windows", "wsl" }) do
      local opened, seen = open_target(os_name, URL)
      assert.is_true(opened)
      assert.same({ { "rundll32.exe", "url.dll,FileProtocolHandler", URL } }, seen, os_name)
    end
  end)

  it("hands the web page of a commit that is missing here over the same way", function()
    local page = "https://github.com/WKDSteve/tool.nvim/commit/a1b2c3d4"
    local git = require("hover.preview.git")
    local known, preview = git.known, git.preview
    git.known = function()
      return { status = "missing", dir = "/repos/tool.nvim", url = page, at = 0 }
    end
    git.preview = function()
      return { lines = { "no such object in tool.nvim", page }, transient = true }
    end
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "see a1b2c3d4" })
    vim.api.nvim_win_set_cursor(0, { 1, 6 })
    local done, err = pcall(function()
      for _, os_name in ipairs({ "windows", "wsl" }) do
        assert.is_true(hover.show({ force = true }))
        local opened
        local seen = started(os_name, function()
          opened = hover.open()
        end)
        assert.is_true(opened)
        assert.same({ { "rundll32.exe", "url.dll,FileProtocolHandler", page } }, seen, os_name)
      end
      -- open.nvim gets it as an address, not as a path
      local asked = {}
      package.loaded["open.registry"] = {
        list_keys = function()
          return { "default" }
        end,
      }
      package.loaded["open"] = {
        open = function(handler, what)
          asked[#asked + 1] = { handler = handler, what = what }
        end,
      }
      assert.is_true(hover.show({ force = true }))
      assert.is_true(hover.open())
      assert.same({ { what = page } }, asked)
    end)
    package.loaded["open.registry"] = nil
    git.known, git.preview = known, preview
    if not done then
      error(err, 0)
    end
  end)

  it("does not open the handler of another scheme", function()
    local opened, seen = open_target("windows", "foo-bar:x")
    assert.is_false(opened)
    assert.same({}, seen)
    assert.is_truthy(table.concat(notes, "\n"):find("not allowed", 1, true))
  end)

  it("does not give open.nvim a file: link to a program either", function()
    local given = {}
    package.loaded["open"] = {
      open = function(_, what)
        given[#given + 1] = what
      end,
    }
    assert.is_false((open_target("windows", "file:///C:/dir/a.exe")))
    assert.same({}, given)
    assert.is_truthy(refused(), table.concat(notes, "\n"))
    assert.is_true((open_target("windows", URL)))
    assert.same({ URL }, given)
  end)

  it("keeps the float when open.nvim opened nothing, and says nothing beside it", function()
    local answer = false
    package.loaded["open"] = {
      open = function()
        return answer, "xdg-open not found"
      end,
    }
    require("hover.bindings.usrcmds").setup()
    assert.is_false((open_target("linux", URL)))
    assert.is_not_nil(require("hover.float").win())
    notes = {}
    local seen = started("linux", function()
      vim.cmd("Hover open")
    end)
    assert.same({}, seen)
    assert.same({}, notes)
    -- nil: its picker is on screen
    answer = nil
    assert.is_true(hover.open())
    assert.is_nil(require("hover.float").win())
    vim.cmd("Hover open")
    assert.is_truthy(table.concat(notes, "\n"):find("no hover to open", 1, true))
  end)

  it("reports a file: link to a program or another computer", function()
    local real_ui_open = vim.ui.open
    local shown = {}
    vim.ui.open = function(target)
      shown[#shown + 1] = target
      return {}
    end
    local done, err = pcall(function()
      for _, os_name in ipairs({ "windows", "wsl", "linux" }) do
        for _, link in ipairs({ "file:///C:/dir/a.exe", "file://server/share/a.txt" }) do
          notes = {}
          local opened, seen = open_target(os_name, link)
          assert.is_false(opened, os_name .. ": " .. link)
          assert.same({}, seen)
          assert.same({}, shown)
          assert.is_truthy(refused(), table.concat(notes, "\n"))
        end
      end
      local opened, seen = open_target("windows", "file:///C:/dir/a.html")
      assert.is_true(opened, "a document is opened")
      assert.equals(1, #seen)
    end)
    vim.ui.open = real_ui_open
    if not done then
      error(err, 0)
    end
  end)
end)
