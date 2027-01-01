-- A click beside the directory hover (`dir_keys.click`): it is Neovim's ordinary click, once.
-- The click through a real UI is in TESTS/sheets/hover-directory-expand.sheet.lua; a headless Neovim takes no mouse.
describe("a click beside the directory hover", function()
  local keymaps = require("hover.bindings.keymaps")
  local original = { getmousepos = vim.fn.getmousepos, feedkeys = vim.api.nvim_feedkeys }
  local original_input = vim.api.nvim_input_mouse
  local fed, pressed, opened

  before_each(function()
    fed, pressed, opened = {}, 0, 0
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.fn.getmousepos = function()
      return { screenrow = 20, screencol = 60 }
    end
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.api.nvim_feedkeys = function(keys, mode)
      fed[#fed + 1] = { vim.fn.keytrans(keys), mode }
    end
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.api.nvim_input_mouse = function()
      pressed = pressed + 1
    end
    keymaps.borrow({ lines = { "x" } }, {
      dir_browse = true,
      dir_click = function()
        opened = opened + 1
      end,
    })
  end)

  after_each(function()
    keymaps.release()
    vim.fn.getmousepos = original.getmousepos
    vim.api.nvim_feedkeys = original.feedkeys
    vim.api.nvim_input_mouse = original_input
  end)

  it("is fed on without mappings, not pressed a second time", function()
    local map = vim.fn.maparg("<LeftMouse>", "n", false, true)
    assert.is_function(map.callback)
    map.callback()
    -- "n": no mapping sees it, so it cannot come back to this one.
    assert.same({ { "<LeftMouse>", "n" } }, fed)
    -- A second press in the same place would be `<2-LeftMouse>`, which a config may have mapped.
    assert.equals(0, pressed)
    assert.equals(0, opened)
  end)
end)
