---@diagnostic disable: need-check-nil, duplicate-set-field
-- The test body is the guard; see the note in TESTS/bare_path_spec.lua (`LLS-42`).

-- TESTS/pointer_spec.lua -- the "mouse" trigger without a UI: when the key listener is registered, what reading a
-- position instead of the cursor gives, and which hover the pointer may open or close. The real mouse events, and what
-- the pointer counts as resting on, are the sheet TESTS/sheets/hover-mouse-trigger.sheet.lua.

local bare = require("hover.bare_path")
local config = require("hover.config")
local float = require("hover.float")
local hover = require("hover")
local keys = require("hover.bindings.keymaps")
local registry = require("hover.registry")

describe("hover.pointer: <cfile> at a position", function()
  local prev_isfname, buf, prev_buf

  before_each(function()
    prev_isfname = vim.o.isfname
    prev_buf = vim.api.nvim_get_current_buf()
    buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_set_current_buf(buf)
  end)

  after_each(function()
    vim.o.isfname = prev_isfname
    vim.api.nvim_set_current_buf(prev_buf)
    vim.api.nvim_buf_delete(buf, { force = true })
  end)

  local lines = {
    "see ./a.txt here, ./docs/a.md. and a.md... x.txt.. x.txt:! a. .",
    [[(./paren.txt) [./br.lua] {./c.lua} <./d> "./q" 'r.txt' `s.txt` foo(bar/baz.lua)]],
    "Ärger/über.txt und ./日本語/ファイル.md, é.lua —dash— ./a—b „zitat“",
    [[my\ file.txt and a \ b trail\ \ lead.txt a\ b\ c]],
    "~/notes.md ~user/y $HOME/x.lua ${VAR}/y %D%/e",
    [[C:\Users\x\a.txt d:/x y C: a:b 1:2:3 src\mod\a.lua:12 a.lua:12:7: a.lua:10-20]],
    "https://example.com/a?x=1&y=2#f file:///tmp/a.txt http://h:8080/p?q=1&r=2, ok x:// ftp:\\\\h\\x",
    "git@github.com:a/b.git key=./val.txt 50% / 27% a,b.txt ,, .. ... :: !! what? a? x.txt?",
    "\t./tab.txt\tnext //server/share/x \\\\srv\\sh\\f ../../x ./ path...nvim/init.lua …nvim/init.lua",
  }

  for name, isfname in pairs({
    ["the default"] = false,
    unix = "@,48-57,/,.,-,_,+,,,#,$,%,~,=",
    windows = "@,48-57,/,\\,.,-,_,+,,,#,$,%,{,},[,],:,@-@,!,~,=",
    ["with a space"] = "@,48-57,/,.,-,_,:,32",
    digits = "@,48-57",
  }) do
    it("reads what expand('<cfile>') reads on every character, 'isfname' " .. name, function()
      vim.o.isfname = isfname or vim.o.isfname
      for _, line in ipairs(lines) do
        vim.api.nvim_buf_set_lines(buf, 0, -1, false, { line })
        for _, byte in ipairs(vim.str_utf_pos(line)) do
          vim.api.nvim_win_set_cursor(0, { 1, byte - 1 })
          local ok, want = pcall(vim.fn.expand, "<cfile>")
          local got = bare._cfile_at(line, byte - 1)
          want = ok and want or ""
          -- The one difference, and a wanted one: on Windows Neovim drops the drive letter of `C:\\...` once
          -- the cursor stands behind it, which would name the same path on the current drive.
          if got:find("^%a:\\") and want == got:sub(3) then
            want = got
          end
          assert.are.equal(want, got, ("col %d of %q"):format(byte - 1, line))
        end
      end
    end)
  end
end)

describe("hover.pointer: the key listener", function()
  local real_on_key, registered, buffers

  before_each(function()
    config.reset()
    registry.reset()
    registered = {}
    real_on_key = vim.on_key
    vim.on_key = function(fn, ns)
      if ns == vim.api.nvim_create_namespace("hover.pointer") then
        registered[#registered + 1] = fn or false
      end
      return real_on_key(fn, ns)
    end
    buffers = { vim.api.nvim_create_buf(true, false), vim.api.nvim_create_buf(true, false) }
  end)

  after_each(function()
    require("hover.bindings.autocmds").detach_all()
    keys.release()
    vim.on_key = real_on_key
    for _, buf in ipairs(buffers) do
      pcall(vim.api.nvim_buf_delete, buf, { force = true })
    end
    config.reset()
    registry.reset()
  end)

  ---@return boolean listening
  local function listening()
    return #registered > 0 and registered[#registered] ~= false
  end

  local function enable(opts)
    opts.persist = false
    hover.enable(opts)
  end

  it("is not registered without the mouse trigger", function()
    enable({ trigger = { "CursorHold", "cursor" } })
    assert.are.same({}, registered)
    hover.setup({ trigger = { "cursor" } })
    assert.are.same({}, registered)
  end)

  it("is one listener for every buffer, and goes with the switch", function()
    enable({ trigger = { "mouse" } })
    assert.is_true(listening())
    assert.are.equal(1, #vim.tbl_filter(function(fn)
      return fn ~= false
    end, registered))
    hover.set_mode("off")
    assert.is_false(listening())
    hover.set_mode("manual")
    assert.is_false(listening())
    hover.set_mode("auto")
    assert.is_true(listening())
  end)

  it("goes when a second setup() or enable() drops the mouse", function()
    enable({ trigger = { "mouse" } })
    hover.setup({ trigger = { "CursorHold" }, persist = false })
    assert.is_false(listening())
    enable({ trigger = { "mouse" } })
    assert.is_true(listening())
    enable({ trigger = { "CursorHold" } })
    assert.is_false(listening())
  end)

  it("starts nothing for a key that is no pointer move, and never raises", function()
    local calls = 0
    local debounce = require("lib.nvim.debounce")
    local real_new = debounce.new
    debounce.new = function()
      return {
        call = function()
          calls = calls + 1
        end,
        cancel = function()
          calls = calls + 100
        end,
      }
    end
    enable({ trigger = { "mouse" } })
    debounce.new = real_new
    local listen = registered[#registered]
    listen("j", "j")
    listen("", "")
    listen(nil, nil)
    assert.are.equal(0, calls)
    local move = vim.keycode("<MouseMove>")
    listen(move, move)
    listen(move, move)
    assert.are.equal(2, calls)
    listen("x", "")
    assert.are.equal(2, calls, "keys a mapping produced leave the wait alone")
    listen("j", "j")
    listen("j", "j")
    assert.are.equal(102, calls, "a typed key ends the wait, once")
  end)
end)

describe("hover.pointer: which hover it may open and close", function()
  local root, win, prev_buf, buf, stats, real_stat

  before_each(function()
    config.reset()
    registry.reset()
    keys.release()
    config.setup({ auto_hover = { file = true }, persist = false })
    root = vim.fn.tempname()
    vim.fn.mkdir(root, "p")
    vim.fn.writefile({ "alpha" }, root .. "/one.txt")
    vim.fn.writefile({ "beta" }, root .. "/two.txt")
    win = vim.api.nvim_get_current_win()
    prev_buf = vim.api.nvim_win_get_buf(win)
    buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_buf_set_name(buf, root .. "/notes.txt")
    vim.api.nvim_win_set_buf(win, buf)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
      "see ./one.txt here",
      "see ./two.txt here",
      "plain words",
      "\\\\server\\share\\x.txt //server/share/y.txt",
      "https://example.invalid/page",
    })
    vim.api.nvim_win_set_cursor(win, { 3, 0 })
    stats = {}
    real_stat = vim.uv.fs_stat
    vim.uv.fs_stat = function(path, ...)
      stats[#stats + 1] = path
      return real_stat(path, ...)
    end
  end)

  after_each(function()
    vim.uv.fs_stat = real_stat
    hover.hide()
    keys.release()
    pcall(vim.api.nvim_win_set_buf, win, prev_buf)
    pcall(vim.api.nvim_buf_delete, buf, { force = true })
    vim.fn.delete(root, "rf")
    config.reset()
    registry.reset()
  end)

  ---@param row integer
  ---@param col integer
  local function point(row, col)
    return hover.show({
      pointer = { win = win, buf = buf, row = row, col = col, screenrow = row, screencol = col + 1 },
    })
  end

  local function shown()
    local w = float.win()
    return w
        and table.concat(
          vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(w), 0, -1, false),
          "\n"
        )
      or ""
  end

  it("reads the position it is given, the cursor stays", function()
    assert.is_true(point(1, 6))
    assert.truthy(shown():find("alpha", 1, true))
    assert.are.same({ 3, 0 }, vim.api.nvim_win_get_cursor(win))
    point(2, 6)
    assert.truthy(shown():find("beta", 1, true))
  end)

  it("closes its own hover on nothing, and no other", function()
    point(1, 6)
    point(3, 2)
    assert.is_nil(float.win())

    vim.api.nvim_win_set_cursor(win, { 2, 6 })
    hover.show({})
    point(3, 2)
    hover.unpoint()
    assert.truthy(shown():find("beta", 1, true))
  end)

  it("is left alone by the trigger while the cursor stands still", function()
    point(1, 6)
    assert.is_false(hover.show({}))
    assert.truthy(shown():find("alpha", 1, true))
  end)

  it("does not replace a hover that was asked for, or a pinned one", function()
    vim.api.nvim_win_set_cursor(win, { 2, 6 })
    hover.show({ force = true })
    assert.is_false(point(1, 6))
    assert.truthy(shown():find("beta", 1, true))
    hover.pin(true)
    hover.unpoint()
    assert.is_false(point(1, 6))
    assert.truthy(shown():find("beta", 1, true))
  end)

  it("keeps a dismissed target away until the pointer has left it", function()
    point(1, 6)
    assert.is_true(hover.dismiss())
    assert.is_false(point(1, 8))
    assert.is_nil(float.win())
    hover.unpoint()
    assert.is_true(point(1, 6))
  end)

  it("asks a position preview about the pointed line", function()
    local asked = {}
    registry.register("spec", {
      positions = {
        function(_, row, col)
          asked[#asked + 1] = { row, col }
          return { lines = { "about line " .. row }, title = "spec" }
        end,
      },
    })
    config.setup({
      auto_hover = { position = true },
      positions = { enabled = true },
      persist = false,
    })
    assert.is_true(point(3, 2))
    assert.are.same({ { 3, 2 } }, asked)
    local first = float.win()
    point(3, 4)
    assert.are.equal(first, float.win(), "the same answer is not opened again")
    assert.truthy(shown():find("about line 3", 1, true))
  end)

  it(
    "does not look at a network path, and fetches and opens nothing the cursor would not",
    function()
      local curl = package.loaded["lib.nvim.net.curl"]
      local fetched = 0
      package.loaded["lib.nvim.net.curl"] = {
        fetch_raw = function()
          fetched = fetched + 1
        end,
      }
      point(4, 4)
      point(4, 30)
      for _, path in ipairs(stats) do
        assert.is_nil(path:find("server", 1, true), "a network path was looked at: " .. path)
      end
      point(5, 10)
      assert.is_nil(float.win(), "links.web is off")
      config.setup({ links = { web = true }, auto_hover = { url = true }, persist = false })
      point(5, 10)
      assert.are.equal(0, fetched, "links.fetch is off")
      package.loaded["lib.nvim.net.curl"] = curl
    end
  )
end)

describe("hover.pointer: health", function()
  local prev_move, prev_mouse

  before_each(function()
    config.reset()
    prev_move, prev_mouse = vim.o.mousemoveevent, vim.o.mouse
  end)

  after_each(function()
    vim.o.mousemoveevent, vim.o.mouse = prev_move, prev_mouse
    config.reset()
  end)

  ---@return string warnings, with their advice
  local function warnings()
    local found, real = {}, {}
    for _, name in ipairs({ "start", "ok", "warn", "error", "info" }) do
      real[name] = vim.health[name]
      vim.health[name] = function(msg, advice)
        if name == "warn" then
          found[#found + 1] = msg
            .. " "
            .. table.concat(type(advice) == "table" and advice or {}, " ")
        end
      end
    end
    local ok, err = pcall(require("hover.health").check)
    for name, fn in pairs(real) do
      vim.health[name] = fn
    end
    assert.is_true(ok, err)
    return table.concat(found, "\n")
  end

  it("says that the mouse trigger shows nothing while 'mousemoveevent' is off", function()
    config.setup({ trigger = { "mouse" } })
    vim.o.mouse, vim.o.mousemoveevent = "a", false
    assert.truthy(warnings():find("vim.o.mousemoveevent = true", 1, true))
    vim.o.mousemoveevent = true
    assert.is_nil(warnings():find('trigger "mouse"', 1, true))
    config.reset()
    vim.o.mousemoveevent = false
    assert.is_nil(warnings():find('trigger "mouse"', 1, true))
  end)
end)
