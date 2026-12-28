-- TESTS/sheets/_suite.lua — the cases of TESTS/sheets_*spec.lua: the live checks of TESTS/sheets/*.sheet.lua
-- (testing.sheet), run by the RPC klicker in a child editor. Each sheet is its own case named `sheet:<id>`, the
-- name `testing sheets report` finds the result by.
--
-- The sheets are divided over several spec files because the time limit is per file: all of them in one file took
-- 70 s on a quiet machine and ran into the 60 s under load.
local M = {}

--- The number of TESTS/sheets*_spec.lua files.
M.PARTS = 4

---Every `parts`-th sheet from `index` on: neighbours in the list, which are often alike, land in different files.
---@param files string[]
---@param index integer  # 1..parts
---@param parts integer
---@return string[]
function M.share(files, index, parts)
  local out = {}
  for i = index, #files, parts do
    out[#out + 1] = files[i]
  end
  return out
end

---The cases of one part, inside the `describe` of its spec file (testing.nvim knows a spec by that call).
---@param root string
---@param index integer
---@param case fun(name: string, fn: function)  # the `it` of that file
function M.cases(root, index, case)
  local sheet = require("testing.sheet")
  for _, path in ipairs(M.share(sheet.files(root .. "/TESTS/sheets"), index, M.PARTS)) do
    local s, err = sheet.load(path)
    case(s and sheet.spec_name(s) or path, function()
      assert(s, err)
      sheet.check(s, { root = root })
    end)
  end
end

return M
