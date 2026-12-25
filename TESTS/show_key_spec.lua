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

  it("gives the key back when vim.keymap.set wraps the function", function()
    local set = vim.keymap.set
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.keymap.set = function(mode, lhs, rhs, opts)
      return set(mode, lhs, type(rhs) == "function" and function()
        return rhs()
      end or rhs, opts)
    end
    local ok, err = pcall(function()
      hover.enable({ keymaps = { show = "<F5>" } })
      hover.enable({ keymaps = { show = "<F6>" } })
    end)
    vim.keymap.set = set
    assert.is_true(ok, err)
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

  it("gives back the mapping the key had", function()
    vim.keymap.set("n", "<F5>", "<Nop>", { desc = "mine" })
    hover.enable({ keymaps = { show = "<F5>" } })
    assert.equals(DESC, desc("<F5>"))

    hover.enable({ keymaps = { show = "<F6>" } })
    assert.equals("mine", desc("<F5>"))

    hover.enable({ keymaps = { show = "<F5>" } })
    assert.equals(DESC, desc("<F5>"))
    keymaps.teardown()
    assert.equals("mine", desc("<F5>"))
  end)

  it("still gives it back after the hover went off and on", function()
    vim.keymap.set("n", "<F5>", "<Nop>", { desc = "mine" })
    hover.enable({ keymaps = { show = "<F5>" } })
    for _ = 1, 3 do
      hover.set_mode("off", { silent = true })
      hover.set_mode("manual", { silent = true })
      hover.set_mode("auto", { silent = true })
      hover.enable()
    end
    assert.equals(DESC, desc("<F5>"))

    hover.enable({ keymaps = { show = false } })
    assert.equals("mine", desc("<F5>"))
  end)

  it("takes its own key back in a buffer that has a mapping of the same key", function()
    hover.enable({ keymaps = { show = "<F5>" } })
    vim.keymap.set("n", "<F5>", "<Nop>", { buffer = 0, desc = "local" })

    hover.enable({ keymaps = { show = false } })
    local still = desc("<F5>")
    vim.keymap.del("n", "<F5>", { buffer = 0 })

    assert.equals("local", still)
    assert.is_nil(desc("<F5>"))
  end)

  it("does not take a key a float has borrowed for the mapping to restore", function()
    keymaps.borrow({}, {})
    assert.is_true(keymaps.is_borrowing())
    hover.enable({ keymaps = { show = "gf" } })
    assert.equals(DESC, desc("gf"))

    hover.enable({ keymaps = { show = false } })
    assert.is_nil(desc("gf"))
  end)

  it("gives a <leader> key back after the leader has changed", function()
    local leader = vim.g.mapleader
    vim.g.mapleader = ","
    hover.enable({ keymaps = { show = "<leader>k" } })
    assert.equals(DESC, desc(",k"))

    vim.g.mapleader = ";"
    hover.enable({ keymaps = { show = false } })
    vim.g.mapleader = leader
    assert.is_nil(desc(",k"))
  end)
end)
