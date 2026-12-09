-- TESTS/doc_neutral_spec.lua -- the help file names no private plugin: wkd renders doc/*.txt publicly,
-- and the private case-folder plugin must not appear there.
--
--   nvim --clean --headless -u NONE -l TESTS/doc_neutral_spec.lua

local this = debug.getinfo(1, "S").source:sub(2)
local root = vim.fn.fnamemodify(this, ":p:h:h")
local bad = {}
for _, file in ipairs(vim.fn.glob(root .. "/doc/*.txt", false, true)) do
  local n = 0
  for line in io.lines(file) do
    n = n + 1
    if line:lower():find("casedesk", 1, true) then
      bad[#bad + 1] = vim.fn.fnamemodify(file, ":t") .. ":" .. n .. ": " .. line
    end
  end
end
if #bad > 0 then
  io.stderr:write("doc names a private plugin:\n" .. table.concat(bad, "\n") .. "\n")
  os.exit(1)
end
print("doc_neutral_spec: ok")
