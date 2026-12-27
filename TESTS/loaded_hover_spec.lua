-- TESTS/loaded_hover_spec.lua -- `vim.g.loaded_hover` set by the user means no
-- `:Hover` command, while the same variable set by plugin/hover.lua itself must
-- not get in the way of `enable()`.

local plugin_file = vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)))
  .. "/plugin/hover.lua"

--- Forget the command and every flag, as in a session that has not loaded the plugin yet.
local function fresh()
  pcall(vim.api.nvim_del_user_command, "Hover")
  package.loaded["hover.bindings.usrcmds"] = nil
  vim.g.loaded_hover = nil
  vim.g.hover_plugin_loaded = nil
end

local function has_command()
  return vim.fn.exists(":Hover") == 2
end

describe("vim.g.loaded_hover", function()
  before_each(fresh)
  after_each(function()
    require("hover.bindings.autocmds").detach_all()
    fresh()
  end)

  it("set by the user suppresses :Hover from the plugin file and from enable()", function()
    vim.g.loaded_hover = true
    dofile(plugin_file)
    assert.is_false(has_command())
    require("hover").enable()
    assert.is_false(has_command())
  end)

  it("set by the plugin file leaves :Hover there, and enable() can register it again", function()
    dofile(plugin_file)
    assert.is_true(vim.g.loaded_hover)
    assert.is_true(has_command())

    pcall(vim.api.nvim_del_user_command, "Hover")
    package.loaded["hover.bindings.usrcmds"] = nil
    require("hover").enable()
    assert.is_true(has_command())
  end)

  it("leaves enable() without the plugin file as it was", function()
    require("hover").enable()
    assert.is_true(has_command())
  end)
end)
