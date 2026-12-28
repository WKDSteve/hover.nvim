-- TESTS/sheets_2_spec.lua — part 2 of the test sheets (TESTS/sheets/_suite.lua).
-- @cache-inputs TESTS/sheets/ TESTS/__snapshots__/
---@diagnostic disable: undefined-global
-- luacheck: read globals describe it
local this = vim.fs.normalize(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p"))
local root = vim.fs.dirname(vim.fs.dirname(this))
local suite = dofile(root .. "/TESTS/sheets/_suite.lua")

describe("test sheets 2/4", function()
  suite.cases(root, 2, it)
end)
