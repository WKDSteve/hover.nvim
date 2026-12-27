---@diagnostic disable: need-check-nil
-- TESTS/underscore_path_spec.lua -- an underscore that belongs to a file name (`_helpers.lua`, `__init__.py`) stays
-- part of it; one that is markdown emphasis around a path does not.

local bare = require("hover.bare_path")

describe("bare_path.under_cursor, underscores", function()
  local api = vim.api
  local root, win, prev_buf, prev_isfname, buf

  before_each(function()
    root = vim.fn.tempname()
    vim.fn.mkdir(root .. "/pkg", "p")
    vim.fn.writefile({ "x" }, root .. "/_config.yml")
    vim.fn.writefile({ "x" }, root .. "/pkg/__init__.py")
    vim.fn.writefile({ "x" }, root .. "/notes.txt")
    vim.fn.writefile({ "x" }, root .. "/init__.py")

    win = api.nvim_get_current_win()
    prev_buf = api.nvim_win_get_buf(win)
    prev_isfname = vim.o.isfname
    vim.o.isfname = "@,48-57,/,.,-,_,+,,,#,$,%,~,=,:"
    buf = api.nvim_create_buf(false, true)
    api.nvim_buf_set_name(buf, root .. "/readme.md")
    api.nvim_win_set_buf(win, buf)
  end)

  after_each(function()
    pcall(api.nvim_win_set_buf, win, prev_buf)
    pcall(api.nvim_buf_delete, buf, { force = true })
    vim.o.isfname = prev_isfname
    vim.fn.delete(root, "rf")
  end)

  local function target(line, marker)
    api.nvim_buf_set_lines(buf, 0, -1, false, { line })
    api.nvim_win_set_cursor(win, { 1, line:find(marker, 1, true) - 1 })
    local src = bare.under_cursor(buf, {})
    return src and src.target or nil
  end

  it("finds a file whose name reads like a variable that is set", function()
    vim.env.HOVER_SPEC_VAR = "elsewhere"
    vim.fn.writefile({ "x" }, root .. "/pkg/$HOVER_SPEC_VAR.tsx")
    api.nvim_buf_set_lines(buf, 0, -1, false, { "see pkg/$HOVER_SPEC_VAR.tsx here" })
    api.nvim_win_set_cursor(win, { 1, 6 })

    local src = bare.under_cursor(buf, { missing = false })

    vim.env.HOVER_SPEC_VAR = nil
    assert.equals("pkg/$HOVER_SPEC_VAR.tsx", src and src.target or nil)
  end)

  it("keeps the leading underscore of a file name", function()
    assert.equals("_config.yml", target("see _config.yml here", "_config"))
    assert.equals("pkg/__init__.py", target("see pkg/__init__.py here", "pkg"))
    assert.equals("_config.yml", target('see "_config.yml" here', "_config"))
  end)

  it("does not resolve to another file by dropping them", function()
    assert.is_nil(target("see __init__.py here", "__init"))
  end)

  it("still strips emphasis around a path", function()
    assert.equals("notes.txt", target("see _notes.txt_ here", "_notes"))
    assert.equals("./notes.txt", target("see _./notes.txt and more_", "./notes"))
    assert.equals("notes.txt", target("_see notes.txt_", "notes"))
    assert.equals("_config.yml", target("see __config.yml_ here", "__config"))
  end)
end)
