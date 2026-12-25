---@diagnostic disable: need-check-nil
-- TESTS/show_key_spec.lua -- `keymaps.show` is bound whenever the hover is switched on, not only if it was on at the
-- first `enable()`.

local config = require("hover.config")
local hover = require("hover")
local keymaps = require("hover.bindings.keymaps")

local DESC = "Hover: show what is under the cursor"

---@param lhs string
---@return string|nil
local function desc(lhs)
  return vim.fn.maparg(lhs, "n", false, true).desc
end

describe("hover.bindings.keymaps show key", function()
  local function reset()
    keymaps.teardown()
    require("hover.bindings.autocmds").detach_all()
    config.reset()
    vim.g.hover_disable = nil
    pcall(vim.keymap.del, "n", "<F5>")
    pcall(vim.keymap.del, "n", "<F6>")
  end

  before_each(reset)
  after_each(reset)

  it("is bound when a hover that started off is switched on", function()
    hover.enable({ mode = "off", keymaps = { show = "<F5>" } })
    assert.is_nil(desc("<F5>"))

    hover.set_mode("auto", { silent = true })

    assert.equals(DESC, desc("<F5>"))
  end)

  it("is bound for manual mode too", function()
    hover.enable({ mode = "off", keymaps = { show = "<F5>" } })
    hover.set_mode("manual", { silent = true })
    assert.equals(DESC, desc("<F5>"))
  end)

  it("follows a second enable() that names a key", function()
    hover.enable()
    assert.is_nil(desc("<F5>"))

    hover.enable({ keymaps = { show = "<F5>" } })
    assert.equals(DESC, desc("<F5>"))

    hover.enable({ keymaps = { show = "<F6>" } })
    assert.equals(DESC, desc("<F6>"))
    assert.is_nil(desc("<F5>"))
  end)

  it("leaves a key somebody else mapped since", function()
    hover.enable({ keymaps = { show = "<F5>" } })
    vim.keymap.set("n", "<F5>", "<Nop>", { desc = "mine" })

    hover.enable()
    assert.equals("mine", desc("<F5>"))
    keymaps.teardown()
    assert.equals("mine", desc("<F5>"))
  end)
end)
