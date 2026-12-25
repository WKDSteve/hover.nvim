---@diagnostic disable: duplicate-set-field, need-check-nil
-- TESTS/file_link_spec.lua -- a `file:` link in a document that leads to another computer or to a program: `gf` in the
-- hover asks first, also before a player gets it. Nothing is started: the openers, the player and the dialog are
-- replaced, and no address is looked up.

local config = require("hover.config")
local hover = require("hover")
local registry = require("hover.registry")
local uri = require("lib.nvim.uri")

describe("hover.open on a file: link", function()
  if type(uri.as_file) ~= "function" then
    it("needs a lib.nvim that asks about an address", function()
      print("n/a  this lib.nvim does not ask about a file: address")
    end)
    return
  end

  local MODULES = {
    "open",
    "open.util",
    "media",
    "media.core.play",
    "lib.nvim.ui.dialog",
    "lib.nvim.cross.open_default",
    "lib.nvim.cross.platform.is_wsl",
    "lib.nvim.cross.platform.is_windows",
    "lib.nvim.fs.open.ask_program",
  }
  local saved, real, buf, system, asked, opened, played, notes, answers, uis

  before_each(function()
    registry.reset()
    config.reset()
    config.setup({ auto_hover = true, links = { web = true } })
    asked, opened, played, notes, answers, uis, saved = {}, {}, {}, {}, {}, { {} }, {}
    for _, name in ipairs(MODULES) do
      saved[name] = package.loaded[name]
    end
    real = {
      uis = vim.api.nvim_list_uis,
      ui_open = vim.ui.open,
      notify = vim.notify,
      has = vim.fn.has,
      as_file = uri.as_file,
    }
    local function start(target)
      opened[#opened + 1] = target
      return {}
    end
    package.loaded["open"] = false
    package.loaded["media"] = false
    package.loaded["lib.nvim.cross.open_default"] = start
    package.loaded["lib.nvim.cross.platform.is_wsl"] = function()
      return system == "wsl"
    end
    package.loaded["lib.nvim.cross.platform.is_windows"] = function()
      return system == "windows"
    end
    package.loaded["lib.nvim.ui.dialog"] = {
      yesno = function(question, _, cb, opts)
        assert.is_true(opts.unprompted)
        asked[#asked + 1] = question:find("another computer", 1, true) and "computer" or "program"
        cb(table.remove(answers, 1) ~= false)
      end,
    }
    vim.ui.open = start
    vim.api.nvim_list_uis = function()
      return uis
    end
    vim.notify = function(message)
      notes[#notes + 1] = message
    end
    vim.fn.has = function(feature)
      if feature == "win32" or feature == "wsl" then
        return system == (feature == "wsl" and "wsl" or "windows") and 1 or 0
      end
      return real.has(feature)
    end
    buf = vim.api.nvim_create_buf(true, true)
    vim.api.nvim_set_current_buf(buf)
  end)

  after_each(function()
    vim.api.nvim_list_uis, vim.ui.open, vim.notify = real.uis, real.ui_open, real.notify
    vim.fn.has, uri.as_file = real.has, real.as_file
    for _, name in ipairs(MODULES) do
      package.loaded[name] = saved[name]
    end
    hover.hide()
    pcall(vim.api.nvim_buf_delete, buf, { force = true })
    registry.reset()
    config.reset()
  end)

  ---Show `link` (the preview is a fixed line) and open it.
  ---@param on string
  ---@param link string
  ---@param replies? boolean[]  yes where there is none
  ---@param kind? "text"  a file of that type at the path `link`, instead of an address
  ---@return string questions
  local function open_link(on, link, replies, kind)
    registry.register("fake.nvim", {
      sources = {
        function()
          return link, { kind = "fake", col = 0, col_end = 3 }
        end,
      },
      previews = {
        url = function()
          return { lines = { "a page" } }
        end,
        text = function()
          return { lines = { "a file" } }
        end,
      },
    })
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "a link" })
    system = nil
    local classify = require("hover.classify")
    local real_classify = classify.classify
    if kind then
      classify.classify = function()
        return { type = kind, raw = link, path = link }
      end
    end
    local shown, err = pcall(hover.show, { force = true })
    classify.classify = real_classify
    assert(shown, err)
    assert.is_not_nil(require("hover.float").win(), link)
    system, asked, opened, played, notes, answers = on, {}, {}, {}, {}, replies or {}
    hover.open()
    return table.concat(asked, " ")
  end

  local function float()
    return require("hover.float").win()
  end

  it("asks about the computer, then about a program", function()
    for _, on in ipairs({ "windows", "wsl", "linux" }) do
      for link, want in pairs({
        ["file://far/s/a.html"] = "computer",
        ["file://far/s/a.exe"] = "computer program",
        ["file:///none/a.exe"] = "program",
        ["file:///none/a.html"] = "",
      }) do
        local what = on .. ": " .. link
        assert.equals(want, open_link(on, link), what)
        assert.same({ link }, opened, what)
        assert.is_nil(float(), what)
        if want ~= "" then
          assert.equals(want:match("^%S+"), open_link(on, link, { false }), what)
          assert.same({}, opened, what)
          assert.is_not_nil(float(), what)
        end
      end
    end
  end)

  it("knows the other spellings of another computer", function()
    for _, on in ipairs({ "windows", "wsl" }) do
      for _, link in ipairs({
        "file:////far/s/a.html",
        "file:///%2F%2Ffar/s/a.html",
        "file:///%2Ffar/s/a.html",
      }) do
        assert.equals("computer", open_link(on, link, { false }), on .. ": " .. link)
        assert.same({}, opened)
      end
    end
  end)

  it("asks before a player gets it, and not about a video of this computer", function()
    local function play(what)
      played[#played + 1] = what
      return true
    end
    package.loaded["media"] = {
      is_media = function(what)
        return what:match("%.mp4$") ~= nil
      end,
      play = play,
    }
    package.loaded["media.core.play"] = {
      player = function()
        return { "player-stand-in" }
      end,
    }
    for _, on in ipairs({ "windows", "wsl", "linux" }) do
      local far = "file://far/s/a.mp4"
      assert.equals("computer", open_link(on, far, { false }))
      assert.same({}, played, on)
      assert.equals("computer", open_link(on, far))
      assert.same({ far }, played, on)
      assert.equals("", open_link(on, "file:///none/a.mp4"))
      assert.equals(1, #played, on)
    end
    assert.equals("computer", open_link("windows", "//far/s/a.mp4", { false }, "text"))
    assert.same({}, played, "a path")

    -- the player fails: the system gets it, and the computer is not asked about twice
    package.loaded["media"].play = function()
      return false
    end
    assert.equals("computer", open_link("windows", "file://far/s/a.mp4"))
    assert.equals(1, #opened)
  end)

  it("leaves the question about a program to open.nvim, and only that", function()
    local given = {}
    package.loaded["open"] = {
      open = function(_, what, opts)
        given[#given + 1] = { what, opts and opts.host_asked }
        return true
      end,
    }
    package.loaded["open.util"] = { ask = function() end }
    local ask_program = require("lib.nvim.fs.open.ask_program")
    local seen
    package.loaded["lib.nvim.fs.open.ask_program"] = function(what, start, warn, opts)
      seen = opts
      return ask_program(what, start, warn, opts)
    end
    assert.equals("computer", open_link("linux", "file://far/s/a.html"))
    assert.same({ { "file://far/s/a.html", true } }, given)
    assert.is_true(seen.computer_only)
    assert.same({ "", vim.fn.getcwd() }, seen.own)

    -- one that does not ask gets it after both
    package.loaded["open.util"] = {}
    assert.equals("computer program", open_link("linux", "file://far/s/a.exe"))
    assert.is_falsy(seen.computer_only)

    -- one that raises: the system gets it, so a program is asked about
    package.loaded["open.util"] = { ask = function() end }
    package.loaded["open"].open = function()
      error("stand-in")
    end
    assert.equals("computer program", open_link("linux", "file://far/s/a.exe"))
    assert.equals("computer program", open_link("linux", "file://far/s/a.exe", { true, false }))
    assert.same({}, opened)
  end)

  it("refuses a control character", function()
    assert.equals("", open_link("linux", "file:///none/a%0A.html"))
    assert.same({}, opened)
    assert.is_truthy(table.concat(notes, "\n"):find("control character", 1, true))
  end)

  it("opens nothing where nobody can be asked", function()
    uis = {}
    assert.equals("", open_link("linux", "file://far/s/a.html"))
    assert.same({}, opened)
    assert.is_truthy(table.concat(notes, "\n"):find("nobody can be asked", 1, true))
  end)

  it("refuses with a lib.nvim that cannot ask, and says so", function()
    uri.as_file = nil
    package.loaded["lib.nvim.fs.open.ask_program"] = function(_, start)
      return start()
    end
    local is_program = require("lib.nvim.fs.open.is_program")
    local link = is_program.link
    is_program.link = function(what)
      return what:find("^file://far") and "names another computer" or nil
    end
    local done, err = pcall(function()
      open_link("linux", "file://far/s/a.html")
      assert.same({}, opened)
      assert.is_truthy(table.concat(notes, "\n"):find("too old", 1, true))
      open_link("linux", "file:///none/a.html")
      assert.equals(1, #opened)
      local warned, warn = {}, vim.health.warn
      vim.health.warn = function(message)
        warned[#warned + 1] = message
      end
      pcall(require("hover.health").check)
      vim.health.warn = warn
      assert.is_truthy(table.concat(warned, "\n"):find("too old to ask", 1, true))
    end)
    is_program.link = link
    assert(done, err)
  end)
end)
