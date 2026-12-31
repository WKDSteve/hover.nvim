---@diagnostic disable: need-check-nil, duplicate-set-field
-- TESTS/middle_click_spec.lua -- the middle mouse button while a hover is up: over the float nothing is pasted,
-- beside it the click does what it does without the hover, and the reader's own mapping is back once it closes.
--
-- The pointer is a stand-in (`nvim_input_mouse` does nothing without a UI) and a mapping stands in for the paste; the
-- real clicks and the real paste are the sheet TESTS/sheets/hover-middle-click.sheet.lua.

local config = require("hover.config")
local keys = require("hover.bindings.keymaps")
local float = require("hover.float")
local registry = require("hover.registry")
local hover = require("hover")

local KEYS = { "<MiddleMouse>", "<2-MiddleMouse>", "<3-MiddleMouse>", "<4-MiddleMouse>" }

describe("the middle mouse button while a hover is up", function()
  local root, win, prev_buf, prev_isfname, buf, at, clicks

  before_each(function()
    config.reset()
    registry.reset()
    keys.release()
    vim.g.hover_disable = nil
    root = vim.fn.tempname()
    vim.fn.mkdir(root, "p")
    vim.fn.writefile({ "alpha", "beta", "gamma" }, root .. "/few.txt")
    win = vim.api.nvim_get_current_win()
    prev_buf = vim.api.nvim_win_get_buf(win)
    prev_isfname = vim.o.isfname
    vim.o.isfname = "@,48-57,/,.,-,_,+,,,#,$,%,~,=,:"
    buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_buf_set_name(buf, root .. "/notes.md")
    vim.api.nvim_win_set_buf(win, buf)
    at, clicks = { screenrow = 0, screencol = 0 }, {}
    vim.fn.getmousepos = function()
      return at
    end
  end)

  after_each(function()
    vim.fn.getmousepos = nil
    hover.hide()
    keys.release()
    for _, lhs in ipairs(KEYS) do
      pcall(vim.keymap.del, { "n", "x" }, lhs)
    end
    pcall(vim.api.nvim_win_set_buf, win, prev_buf)
    pcall(vim.api.nvim_buf_delete, buf, { force = true })
    vim.o.isfname = prev_isfname
    vim.fn.delete(root, "rf")
    config.reset()
    registry.reset()
  end)

  local function open_hover()
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "see ./few.txt here" })
    vim.api.nvim_win_set_cursor(win, { 1, 5 })
    assert.is_true(hover.show({ force = true }))
    assert.is_truthy(float.win())
  end

  local function own_mappings(opts)
    for _, lhs in ipairs(KEYS) do
      vim.keymap.set({ "n", "x" }, lhs, function()
        clicks[#clicks + 1] = lhs
      end, vim.tbl_extend("force", { desc = "the reader's own" }, opts or {}))
    end
  end

  local function over_float()
    local pos = vim.api.nvim_win_get_position(float.win())
    at = { screenrow = pos[1] + 2, screencol = pos[2] + 2 }
  end

  local function beside_float()
    at = { screenrow = vim.o.lines, screencol = vim.o.columns }
  end

  local function press(typed)
    vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(typed, true, false, true), "x", false)
  end

  for _, mode in ipairs({ { name = "Normal", before = "" }, { name = "Visual", before = "v" } }) do
    it("ends on the float, quick clicks too, in " .. mode.name .. " mode", function()
      own_mappings()
      open_hover()
      over_float()
      for _, lhs in ipairs(KEYS) do
        press(mode.before .. lhs .. (mode.before ~= "" and "v" or ""))
      end
      assert.same({}, clicks)
      assert.is_true(float.is_open())
    end)

    it(
      "does beside the float what it is mapped to, every time, in " .. mode.name .. " mode",
      function()
        own_mappings()
        open_hover()
        beside_float()
        for i = 1, 2 do
          press(mode.before .. "<MiddleMouse>" .. (mode.before ~= "" and "v" or ""))
          assert.equals(i, #clicks)
          -- the key is taken again on the next turn of the loop
          vim.wait(1000, function()
            return vim.fn.maparg("<MiddleMouse>", "n", false, true).desc ~= "the reader's own"
          end)
        end
        over_float()
        press("<MiddleMouse>")
        assert.equals(2, #clicks, "the float is not guarded any more after a click beside it")
      end
    )
  end

  it("runs a buffer-local mapping beside the float and none on it", function()
    own_mappings({ buffer = buf })
    open_hover()
    over_float()
    press("<MiddleMouse>")
    assert.same({}, clicks)
    beside_float()
    press("<MiddleMouse>")
    assert.same({ "<MiddleMouse>" }, clicks)
  end)

  it("gives the reader's mappings back when the hover closes", function()
    own_mappings()
    own_mappings({ buffer = buf, desc = "the reader's own, here" })
    open_hover()
    assert.are_not.equal(
      "the reader's own, here",
      vim.fn.maparg("<MiddleMouse>", "n", false, true).desc
    )
    hover.hide()
    for _, lhs in ipairs(KEYS) do
      for _, mode in ipairs({ "n", "x" }) do
        assert.equals("the reader's own, here", vim.fn.maparg(lhs, mode, false, true).desc)
        vim.keymap.del(mode, lhs, { buffer = buf })
        assert.equals("the reader's own", vim.fn.maparg(lhs, mode, false, true).desc)
      end
    end
  end)

  it("leaves no mapping behind where there was none", function()
    open_hover()
    hover.hide()
    for _, lhs in ipairs(KEYS) do
      assert.equals("", vim.fn.maparg(lhs, "n"))
      assert.equals("", vim.fn.maparg(lhs, "x"))
    end
  end)

  it("is not taken again when a click beside the float closed it", function()
    own_mappings()
    open_hover()
    beside_float()
    press("<MiddleMouse>")
    hover.hide()
    vim.wait(50)
    assert.equals("the reader's own", vim.fn.maparg("<MiddleMouse>", "n", false, true).desc)
  end)

  it("keeps the meaning a key list of the config gives it", function()
    config.setup({ dismiss_keys = { "<MiddleMouse>" } })
    open_hover()
    over_float()
    press("<MiddleMouse>")
    assert.is_false(float.is_open())
  end)
end)
