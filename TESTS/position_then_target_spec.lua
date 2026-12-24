---@diagnostic disable: need-check-nil
-- TESTS/position_then_target_spec.lua -- a position hover (no target) on screen, then the cursor reaches a target:
-- `show()` must open the target's hover instead of raising on the position hover's missing target.

local config = require("hover.config")
local registry = require("hover.registry")
local float = require("hover.float")
local hover = require("hover")

describe("hover.show after a position hover", function()
  local root, win, prev_buf, prev_isfname, buf

  before_each(function()
    config.reset()
    registry.reset()
    hover.hide()

    root = vim.fn.tempname()
    vim.fn.mkdir(root, "p")
    vim.fn.writefile({ "alpha" }, root .. "/note.txt")

    win = vim.api.nvim_get_current_win()
    prev_buf = vim.api.nvim_win_get_buf(win)
    prev_isfname = vim.o.isfname
    vim.o.isfname = "@,48-57,/,.,-,_,+,,,#,$,%,~,=,:"

    buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_buf_set_name(buf, root .. "/notes.md")
    vim.api.nvim_win_set_buf(win, buf)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "plain words", "see ./note.txt here" })
    vim.api.nvim_win_set_cursor(win, { 1, 2 })

    config.setup({ auto_hover = { file = true, position = true } })
    registry.register("spec.position", {
      positions = {
        function(_, row)
          if row == 1 then
            return { lines = { "a position answer" } }
          end
        end,
      },
    })
  end)

  after_each(function()
    hover.hide()
    pcall(vim.api.nvim_win_set_buf, win, prev_buf)
    pcall(vim.api.nvim_buf_delete, buf, { force = true })
    vim.o.isfname = prev_isfname
    vim.fn.delete(root, "rf")
    config.reset()
    registry.reset()
  end)

  it("opens the target's hover", function()
    assert.is_true(hover.show({}))
    assert.is_not_nil(float.win())

    vim.api.nvim_win_set_cursor(win, { 2, 6 })
    assert.is_true(hover.show({}))
    local lines = vim.api.nvim_buf_get_lines(float.buf(), 0, -1, false)
    assert.is_true(table.concat(lines, "\n"):find("alpha", 1, true) ~= nil)
  end)
end)
