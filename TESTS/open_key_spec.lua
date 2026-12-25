---@diagnostic disable: need-check-nil
-- TESTS/open_key_spec.lua -- the borrowed `gf` on a hover with nothing to open says so, and is handed back with the
-- float.

local config = require("hover.config")
local keys = require("hover.bindings.keymaps")
local notify = require("hover.notify")
local hover = require("hover")

describe("hover: the borrowed open key", function()
  local root, win, prev_buf, buf, info, said

  before_each(function()
    config.reset()
    keys.release()
    vim.g.hover_disable = nil
    root = vim.fn.tempname()
    vim.fn.mkdir(root, "p")
    win = vim.api.nvim_get_current_win()
    prev_buf = vim.api.nvim_win_get_buf(win)
    buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_buf_set_name(buf, root .. "/notes.md")
    vim.api.nvim_win_set_buf(win, buf)
    said, info = {}, notify.info
    notify.info = function(message)
      said[#said + 1] = message
    end
  end)

  after_each(function()
    notify.info = info
    hover.hide()
    keys.release()
    pcall(vim.api.nvim_win_set_buf, win, prev_buf)
    pcall(vim.api.nvim_buf_delete, buf, { force = true })
    vim.fn.delete(root, "rf")
    config.reset()
  end)

  it("says that there is nothing to open, and gives the key back with the float", function()
    config.setup({ paths = { missing = true } })
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "see ./nothing-here.txt now" })
    vim.api.nvim_win_set_cursor(win, { 1, 6 })
    assert.is_true(hover.show({ force = true }))

    vim.fn.maparg("gf", "n", false, true).callback()

    assert.same({ "this hover shows nothing that opens" }, said)
    hover.hide()
    assert.same("", vim.fn.maparg("gf", "n"))
  end)

  it("gives the key back when the float was closed behind the hover's back", function()
    config.setup({ paths = { missing = true } })
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "see ./nothing-here.txt now" })
    vim.api.nvim_win_set_cursor(win, { 1, 6 })
    assert.is_true(hover.show({ force = true }))
    vim.api.nvim_win_close(require("hover.float").win(), true)

    vim.fn.maparg("gf", "n", false, true).callback()

    assert.same({ "no hover to open" }, said)
    assert.same("", vim.fn.maparg("gf", "n"))
  end)
end)
