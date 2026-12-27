---@diagnostic disable: duplicate-set-field
-- TESTS/ask_program_spec.lua -- a link in a document that leads to a program: `gf` in the hover asks before the system
-- runs it, and shows the full path. Nothing is started: the openers, the dialog and the program check are replaced.

local config = require("hover.config")
local hover = require("hover")
local registry = require("hover.registry")

describe("hover.open on a file the system would run", function()
  local MODULES =
    { "open", "lib.nvim.fs.open.is_program", "lib.nvim.ui.dialog", "lib.nvim.cross.open_default" }
  local saved, real, dir, buf, asked, opened, uis

  before_each(function()
    registry.reset()
    config.reset()
    config.setup({ auto_hover = true })
    asked, opened, uis, saved = {}, {}, { {} }, {}
    real = { uis = vim.api.nvim_list_uis, ui_open = vim.ui.open, notify = vim.notify }
    for _, name in ipairs(MODULES) do
      saved[name] = package.loaded[name]
    end
    package.loaded["open"] = {
      open = function(_, scope)
        opened[#opened + 1] = scope
        return true
      end,
    }
    package.loaded["lib.nvim.fs.open.is_program"] = {
      link = function() end,
      path = function(path)
        return path:match("%.exe$") ~= nil
      end,
    }
    package.loaded["lib.nvim.ui.dialog"] = {
      yesno = function(question, _, cb, opts)
        asked[#asked + 1] = { question = question, answer = cb, opts = opts }
      end,
    }
    vim.api.nvim_list_uis = function()
      return uis
    end
    vim.notify = function() end

    dir = vim.uv.fs_realpath(vim.fn.tempname():match("^(.*)[/\\]")) .. "/hover_ask_program"
    vim.fn.mkdir(dir, "p")
    vim.fn.writefile({ "x" }, dir .. "/tool.exe")
    vim.fn.writefile({ "x" }, dir .. "/notes.txt")
    buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_buf_set_name(buf, dir .. "/page.md")
    vim.api.nvim_set_current_buf(buf)
  end)

  after_each(function()
    vim.api.nvim_list_uis, vim.ui.open, vim.notify = real.uis, real.ui_open, real.notify
    for _, name in ipairs(MODULES) do
      package.loaded[name] = saved[name]
    end
    hover.hide()
    pcall(vim.api.nvim_buf_delete, buf, { force = true })
    vim.fn.delete(dir, "rf")
    registry.reset()
    config.reset()
  end)

  ---@param link string
  ---@return boolean opened
  local function open_link(link)
    asked, opened = {}, {}
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { link })
    vim.api.nvim_win_set_cursor(0, { 1, 3 })
    assert.is_true(hover.show({ force = true }))
    return hover.open()
  end

  it("asks, and starts nothing without a yes", function()
    assert.is_true(open_link("./tool.exe"))
    assert.equals(1, #asked)
    assert.equals(0, #opened)
    assert.is_truthy(asked[1].question:find("hover_ask_program[/\\]tool%.exe"))
    assert.is_true(asked[1].opts.unprompted)
    asked[1].answer(false)
    assert.equals(0, #opened)
    asked[1].answer(true)
    assert.equals(1, #opened)
  end)

  it("does so without open.nvim", function()
    package.loaded["open"] = false
    local function start(target)
      opened[#opened + 1] = target
      return {}
    end
    vim.ui.open = start
    package.loaded["lib.nvim.cross.open_default"] = start
    assert.is_true(open_link("./tool.exe"))
    assert.equals(1, #asked)
    assert.equals(0, #opened)
    asked[1].answer(true)
    assert.equals(1, #opened)
  end)

  it("names the computers the reader works on: the document's, not the float's", function()
    local module = "lib.nvim.fs.open.ask_program"
    local real_ask, own = package.loaded[module], nil
    package.loaded[module] = function(_, _, _, opts)
      own = opts and opts.own
      return true
    end
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "./notes.txt" })
    vim.api.nvim_win_set_cursor(0, { 1, 3 })
    assert.is_true(hover.show({ force = true }))
    local current = vim.api.nvim_buf_get_name
    -- as from inside the float: the current buffer has no name
    vim.api.nvim_buf_get_name = function(b)
      return b == 0 and "" or current(b)
    end
    local ok, err = pcall(hover.open)
    vim.api.nvim_buf_get_name = current
    package.loaded[module] = real_ask
    assert(ok, err)
    assert.same({ current(buf), vim.fn.getcwd() }, own)
  end)

  -- the question stays up as long as the reader likes, and another hover can be on screen when they say yes
  for _, route in ipairs({ "open.nvim", "the system", "a media player" }) do
    it("closes only the hover it asked about, through " .. route, function()
      local module = "lib.nvim.fs.open.ask_program"
      local kept = {}
      for _, name in ipairs({ module, "media", "media.core.play" }) do
        kept[name] = package.loaded[name]
      end
      local yes
      package.loaded[module] = function(_, open)
        yes = open
      end
      if route ~= "open.nvim" then
        package.loaded["open"] = false
        local function start()
          opened[#opened + 1] = true
          return {}
        end
        vim.ui.open = start
        package.loaded["lib.nvim.cross.open_default"] = start
      end
      package.loaded["media"] = route == "a media player"
          and {
            is_media = function()
              return true
            end,
            play = function()
              opened[#opened + 1] = true
              return true
            end,
          }
        or false
      package.loaded["media.core.play"] = {
        player = function()
          return { "player" }
        end,
      }
      local float = require("hover.float")
      local ok, err = pcall(function()
        open_link("./tool.exe")
        local first = yes
        vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "./notes.txt" })
        vim.api.nvim_win_set_cursor(0, { 1, 3 })
        assert.is_true(hover.show({ force = true }))
        local other = float.win()
        assert.is_not_nil(other)
        first()
        assert.equals(1, #opened)
        assert.equals(other, float.win())

        -- and the hover it did ask about goes
        open_link("./tool.exe")
        yes()
        assert.equals(1, #opened)
        assert.is_nil(float.win())
      end)
      for _, name in ipairs({ module, "media", "media.core.play" }) do
        package.loaded[name] = kept[name]
      end
      assert(ok, err)
    end)
  end

  it("opens an ordinary file at once", function()
    assert.is_true(open_link("./notes.txt"))
    assert.equals(0, #asked)
    assert.equals(1, #opened)
  end)

  it("refuses when nobody can be asked", function()
    uis = {}
    assert.is_false(open_link("./tool.exe"))
    assert.equals(0, #asked + #opened)
  end)
end)
