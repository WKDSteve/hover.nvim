---@diagnostic disable: need-check-nil, duplicate-set-field
-- TESTS/late_answer_spec.lua -- what is acted on late: a listing whose entry has gone, and the answer of git for a
-- place the mouse pointer has left.

local config = require("hover.config")
local hover = require("hover")
local registry = require("hover.registry")

describe("hover, what comes late", function()
  local restore

  ---@param owner table
  ---@param name string
  ---@param value any
  local function stand_in(owner, name, value)
    local real = owner[name]
    restore[#restore + 1] = function()
      owner[name] = real
    end
    owner[name] = value
  end

  before_each(function()
    config.reset()
    registry.reset()
    restore = {}
  end)

  after_each(function()
    hover.hide()
    for i = #restore, 1, -1 do
      restore[i]()
    end
    config.reset()
  end)

  it("does not open an empty file for an entry that was deleted", function()
    local root = vim.fn.tempname()
    vim.fn.mkdir(root .. "/sub", "p")
    vim.fn.writefile({ "x" }, root .. "/sub/gone.txt")
    local buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_buf_set_name(buf, root .. "/reader.md")
    vim.api.nvim_set_current_buf(buf)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "see ./sub/ here" })
    vim.api.nvim_win_set_cursor(0, { 1, 6 })
    local warned = {}
    stand_in(require("hover.notify"), "warn", function(message)
      warned[#warned + 1] = message
    end)

    assert.is_true(hover.show({ force = true }))
    assert.is_true(vim.wait(2000, function()
      return require("hover.float").win() ~= nil
    end))
    os.remove(root .. "/sub/gone.txt")

    assert.is_false(hover.dir_nav(1, 0))
    assert.equals(0, vim.fn.bufexists(root .. "/sub/gone.txt"))
    assert.equals(buf, vim.api.nvim_get_current_buf())
    assert.equals(1, #warned)
    vim.api.nvim_buf_delete(buf, { force = true })
  end)

  for name, moved in pairs({ ["has not left"] = false, ["has left"] = true }) do
    it("looks at the place again only while the pointer " .. name, function()
      local buf = vim.api.nvim_create_buf(true, false)
      vim.api.nvim_set_current_buf(buf)
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "abc1234 and another" })
      local win = vim.api.nvim_get_current_win()
      local at = { win = win, buf = buf, row = 1, col = 2 }

      local answer
      stand_in(require("hover.preview.git"), "preview", function(_, _, on_result)
        answer = on_result
        return { lines = { "asking git" }, pending = true }
      end)
      stand_in(require("hover.preview.git"), "nothing_to_say", function()
        return true
      end)
      stand_in(require("hover.pointer"), "under", function()
        local now = vim.tbl_extend("force", at, { col = moved and 14 or 4 })
        return now, { screenrow = 1, screencol = 1 }
      end)
      stand_in(hover, "target_under_cursor", function()
        return { kind = "git", target = "abc1234", commit = { hash = "abc1234" } }
      end)
      local show, asked = hover.show, 0
      stand_in(hover, "show", function(opts)
        asked = asked + 1
        if asked > 1 then
          return false
        end
        return show(opts)
      end)

      hover.show({ pointer = at })
      assert.is_true(vim.wait(2000, function()
        return answer ~= nil
      end))
      answer(nil)

      assert.equals(moved and 1 or 2, asked)
      vim.api.nvim_buf_delete(buf, { force = true })
    end)
  end
end)
