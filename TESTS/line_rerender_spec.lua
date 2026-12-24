---@diagnostic disable: need-check-nil
-- TESTS/line_rerender_spec.lua -- a hover opened on `log.txt:50` still shows line 50 after a re-render (resize, zen);
-- once the reader has scrolled, the line no longer pulls the view back.

local config = require("hover.config")
local float = require("hover.float")
local hover = require("hover")

describe("a text hover that names a line, rendered again", function()
  local root, win, prev_buf, prev_isfname, buf

  before_each(function()
    config.reset()
    hover.hide()
    root = vim.fn.tempname()
    vim.fn.mkdir(root, "p")
    local lines = {}
    for i = 1, 200 do
      lines[i] = "line " .. i
    end
    vim.fn.writefile(lines, root .. "/log.txt")

    win = vim.api.nvim_get_current_win()
    prev_buf = vim.api.nvim_win_get_buf(win)
    prev_isfname = vim.o.isfname
    vim.o.isfname = "@,48-57,/,.,-,_,+,,,#,$,%,~,=,:"
    buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_buf_set_name(buf, root .. "/notes.md")
    vim.api.nvim_win_set_buf(win, buf)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "see ./log.txt:50 here" })
    vim.api.nvim_win_set_cursor(win, { 1, 5 })
    config.setup({ max_lines = 8 })
  end)

  after_each(function()
    hover.hide()
    pcall(vim.api.nvim_win_set_buf, win, prev_buf)
    pcall(vim.api.nvim_buf_delete, buf, { force = true })
    vim.o.isfname = prev_isfname
    vim.fn.delete(root, "rf")
    config.reset()
  end)

  local function first_line()
    return vim.api.nvim_buf_get_lines(float.buf(), 0, 1, false)[1]
  end

  it("keeps the line after a resize", function()
    assert.is_true(hover.show({ force = true }))
    assert.equals("line 47", first_line())
    assert.is_true(hover.resize(1))
    assert.equals("line 47", first_line())
    local title = vim.inspect(vim.api.nvim_win_get_config(float.win()).title)
    assert.is_truthy(title:find("log.txt:50", 1, true), title)
  end)

  it("keeps a range a range after a resize", function()
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "see ./log.txt:50-52 here" })
    assert.is_true(hover.show({ force = true }))
    hover.resize(1)
    assert.same(
      { "line 50", "line 51", "line 52" },
      vim.api.nvim_buf_get_lines(float.buf(), 0, -1, false)
    )
  end)

  it("scrolls on from the line, and can reach the top", function()
    assert.is_true(hover.show({ force = true }))
    assert.is_true(hover.scroll(1))
    assert.equals("line 54", first_line())
    for _ = 1, 12 do
      hover.scroll(-1)
    end
    assert.equals("line 1", first_line())
    hover.resize(1)
    assert.equals("line 1", first_line())
  end)
end)
