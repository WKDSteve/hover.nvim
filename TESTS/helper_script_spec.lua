---@diagnostic disable: duplicate-set-field
-- TESTS/helper_script_spec.lua -- a helper script is not rewritten by the next start, and the memo of
-- the bare paths does not answer for another filetype or another `paths.scope`.
-- `vim.system` is stubbed: nothing is started.

describe("hover.preview helper scripts", function()
  local real_system, argvs

  before_each(function()
    real_system, argvs = vim.system, {}
    vim.system = function(argv)
      argvs[#argvs + 1] = argv
      return {}
    end
  end)

  after_each(function()
    vim.system = real_system
  end)

  local function script(argv)
    for _, arg in ipairs(argv) do
      if arg:find("%.sh$") then
        return arg
      end
    end
  end

  it("keeps the target of a window that is still to be placed", function()
    local align = require("hover.preview.align_win")
    align._launch("linux", { x = 1111, y = 2, w = 3, h = 4 })
    align._launch("linux", { x = 2222, y = 2, w = 3, h = 4 })
    local first, second = script(argvs[1]), script(argvs[2])
    assert.are_not.equal(first, second)
    assert.is_not_nil(table.concat(vim.fn.readfile(first), "\n"):find("1111", 1, true))
    assert.is_not_nil(table.concat(vim.fn.readfile(second), "\n"):find("2222", 1, true))
  end)
end)

describe("hover.scope memo", function()
  local scope = require("hover.scope")
  local real_decide, asked, buf

  before_each(function()
    real_decide, asked = scope._decide, 0
    scope._decide = function()
      asked = asked + 1
      return true
    end
    buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "./a/b" })
  end)

  after_each(function()
    scope._decide = real_decide
    require("hover.config").setup({})
    vim.api.nvim_buf_delete(buf, { force = true })
  end)

  local function ask()
    scope.allows_path(buf, 1, 0)
  end

  it("asks once for the same position", function()
    ask()
    ask()
    assert.equals(1, asked)
  end)

  it("asks again after the filetype changed", function()
    ask()
    vim.bo[buf].filetype = "lua"
    ask()
    assert.equals(2, asked)
  end)

  it("asks again after `paths.scope` changed", function()
    ask()
    require("hover.config").setup({ paths = { scope = { code = { "string" } } } })
    ask()
    assert.equals(2, asked)
  end)
end)
