---@module 'hover.literal'
--- `vim.fs.normalize` for the name of something that is there: a `$NAME` in it is part of the name, and the variable
--- of that name is none of its business. A folder can be called `$id`.
---
--- This is `lib.nvim.fs.literal.normalize`; the rest is for a lib.nvim from before that module.

---@param name string
---@return string
return function(name)
  local ok, literal = pcall(require, "lib.nvim.fs.literal")
  if ok and type(literal) == "table" and type(literal.normalize) == "function" then
    return literal.normalize(name)
  end
  -- `vim.fs.normalize` reads any leading "~" as the home folder; a "./" goes away again
  if name:sub(1, 1) == "~" then
    name = "./" .. name
  end
  return (vim.fs.normalize(name, { expand_env = false }))
end
