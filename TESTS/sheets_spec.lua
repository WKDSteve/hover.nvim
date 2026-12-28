-- TESTS/sheets_spec.lua — part 1 of the test sheets (TESTS/sheets/_suite.lua).
-- @cache-inputs TESTS/sheets/ TESTS/__snapshots__/
---@diagnostic disable: undefined-global
-- luacheck: read globals describe it
local this = vim.fs.normalize(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p"))
local root = vim.fs.dirname(vim.fs.dirname(this))
local suite = dofile(root .. "/TESTS/sheets/_suite.lua")

describe("test sheets 1/4", function()
  suite.cases(root, 1, it)
end)

describe("test sheets, divided", function()
  it("every sheet is in exactly one spec file, and every part has its file", function()
    local files = require("testing.sheet").files(root .. "/TESTS/sheets")
    local seen, total = {}, 0
    for part = 1, suite.PARTS do
      for _, path in ipairs(suite.share(files, part, suite.PARTS)) do
        assert(not seen[path], "twice: " .. path)
        seen[path], total = true, total + 1
      end
    end
    assert(total == #files, ("%d of %d sheets are run"):format(total, #files))
    local specs = vim.fn.globpath(root .. "/TESTS", "sheets*_spec.lua", false, true)
    assert(#specs == suite.PARTS, ("%d spec files for %d parts"):format(#specs, suite.PARTS))
  end)
end)
