---@diagnostic disable: duplicate-set-field
-- TESTS/scheme_question_spec.lua -- `gf` on a link like ssh: or vscode:. The system starts whatever it has for the
-- scheme, so one question comes first, whoever puts it: open.nvim, or lib.nvim where open.nvim does not. A lib.nvim that
-- does not ask (no `is_program.asks_schemes`) opens nothing. Nothing is started: openers and dialog are stand-ins.

local config = require("hover.config")
local hover = require("hover")
local registry = require("hover.registry")

describe("hover.open on an address of another scheme", function()
  local ASK, DIALOG = "lib.nvim.fs.open.ask_program", "lib.nvim.ui.dialog"
  local MODULES = { "open", "open.util", "open.registry", "media", "media.core.play", ASK, DIALOG }
  local FOREIGN = { "ssh://far/x", "vscode://file/x", "ms-settings:display", "magnet:?xt=x" }
  local is_program = require("lib.nvim.fs.open.is_program")
  local saved, real, mark, buf, notes, windows
  local questions, answer, by_system, by_open

  before_each(function()
    registry.reset()
    config.reset()
    config.setup({ auto_hover = true, links = { web = true } })
    saved, notes, windows = {}, {}, false
    for _, name in ipairs(MODULES) do
      saved[name] = package.loaded[name]
    end
    mark = is_program.asks_schemes
    real = {
      has = vim.fn.has,
      uis = vim.api.nvim_list_uis,
      ui_open = vim.ui.open,
      notify = vim.notify,
      preload = package.preload["open"],
    }
    package.loaded["open"], package.loaded["open.util"] = nil, nil
    package.loaded["media"] = false
    package.preload["open"] = function()
      error("module 'open' not found")
    end
    package.loaded[DIALOG] = {
      yesno = function(_, _, cb)
        questions = questions + 1
        cb(answer)
      end,
    }
    vim.fn.has = function(feature)
      if feature == "win32" or feature == "wsl" then
        return feature == "win32" and windows and 1 or 0
      end
      return real.has(feature)
    end
    vim.api.nvim_list_uis = function()
      return { {} }
    end
    vim.ui.open = function(target)
      by_system[#by_system + 1] = target
      return {}
    end
    vim.notify = function(message)
      notes[#notes + 1] = message
    end
    buf = vim.api.nvim_create_buf(true, true)
    vim.api.nvim_set_current_buf(buf)
  end)

  after_each(function()
    vim.fn.has, vim.api.nvim_list_uis = real.has, real.uis
    vim.ui.open, vim.notify = real.ui_open, real.notify
    package.preload["open"] = real.preload
    for _, name in ipairs(MODULES) do
      package.loaded[name] = saved[name]
    end
    is_program.asks_schemes = mark
    hover.hide()
    pcall(vim.api.nvim_buf_delete, buf, { force = true })
    registry.reset()
    config.reset()
  end)

  ---@param asks boolean  whether this lib.nvim asks about schemes
  local function lib(asks)
    is_program.asks_schemes = asks or nil
    package.loaded[ASK] = function(_, open)
      if not asks then
        return open()
      end
      require(DIALOG).yesno("", "", function(yes)
        if yes then
          open()
        end
      end)
    end
  end

  ---@param util table|nil  open.nvim's `open.util`; nil: not even that
  local function open_nvim(util)
    package.loaded["open"] = {
      open = function(_, what)
        by_open[#by_open + 1] = what
        return true
      end,
    }
    package.loaded["open.util"] = util or {}
  end

  ---@param target string
  ---@param yes boolean
  ---@return boolean opened
  local function open_target(target, yes)
    questions, answer, by_system, by_open = 0, yes, {}, {}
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
    return hover.open()
  end

  it("asks once without open.nvim, and opens it on yes only", function()
    lib(true)
    for _, target in ipairs(FOREIGN) do
      open_target(target, false)
      assert.equals(1, questions, target)
      assert.same({}, by_system, target)
      open_target(target, true)
      assert.equals(1, questions, target)
      assert.same({ target }, by_system)
    end
  end)

  it("refuses it with a lib.nvim that does not ask", function()
    lib(false)
    for _, target in ipairs(FOREIGN) do
      notes = {}
      assert.is_false(open_target(target, true), target)
      assert.equals(0, questions, target)
      assert.same({}, by_system, target)
      assert.is_truthy(table.concat(notes, "\n"):find("too old to ask", 1, true), target)
    end
  end)

  it("opens a web or mail address without a question, whatever lib.nvim is there", function()
    for _, asks in ipairs({ true, false }) do
      lib(asks)
      for _, target in ipairs({
        "https://example.com/x",
        "HTTP://example.com",
        "mailto:a@b.example",
      }) do
        assert.is_true(open_target(target, false), target)
        assert.equals(0, questions, target)
        assert.same({ target }, by_system)
      end
    end
  end)

  it("leaves the question to an open.nvim that puts it", function()
    open_nvim({ ask = function() end, is_link = function() end })
    for _, asks in ipairs({ true, false }) do
      lib(asks)
      assert.is_true(open_target("ssh://far/x", false))
      assert.equals(0, questions)
      assert.same({ "ssh://far/x" }, by_open)
    end
  end)

  it("asks before an open.nvim that does not", function()
    for _, util in ipairs({ {}, { ask = function() end } }) do
      for _, on_windows in ipairs({ false, true }) do
        windows = on_windows
        open_nvim(util)
        lib(true)
        open_target("ssh://far/x", false)
        assert.equals(1, questions)
        assert.same({}, by_open)
        open_target("ssh://far/x", true)
        assert.same({ "ssh://far/x" }, by_open)
        lib(false)
        assert.is_false(open_target("ssh://far/x", true))
        assert.same({}, by_open)
      end
    end
  end)

  it("asks nothing on Windows without open.nvim, where the scheme is refused", function()
    windows = true
    lib(true)
    assert.is_false(open_target("ssh://far/x", true))
    assert.equals(0, questions)
    assert.same({}, by_system)
    assert.is_truthy(table.concat(notes, "\n"):find("not allowed", 1, true))
  end)
end)
