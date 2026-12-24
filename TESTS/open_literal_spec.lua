---@diagnostic disable: undefined-global, undefined-field, duplicate-set-field
-- TESTS/open_literal_spec.lua -- a file picked in the listing of a folder is opened by its real name.

local windows = vim.fn.has("win32") == 1
---@type string[]
local names = {
  "plain.md",
  "with space.md",
  "ümläut.md",
  "$LITERAL_NAME.md",
  "`mkdir marker`.md",
  "+x.md",
  "50%.md",
  "#1.md",
  "[1].md",
}
if not windows then
  table.insert(names, "line\nbreak.md") -- no file can have this name on Windows
end

local work, cwd, tab, before

---@param rel string
---@return string
local function put(rel)
  local path = work .. "/" .. rel
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  local f = assert(io.open(path, "wb"))
  f:write("one\ntwo\nthree\n")
  f:close()
  return path
end

---The name of the buffer in the current window.
---@return string
local function shown()
  return vim.fs.normalize(vim.api.nvim_buf_get_name(0), { expand_env = false })
end

---Whether a name was read as syntax: that makes this folder.
---@return boolean
local function marked()
  return vim.uv.fs_stat(work .. "/marker") ~= nil
end

---An empty buffer of its own in the current window: `:edit` reuses it, never the one the editor started with.
local function blank()
  vim.api.nvim_win_set_buf(0, vim.api.nvim_create_buf(true, false))
end

local function begin()
  cwd = vim.fn.getcwd()
  work = vim.fn.tempname()
  vim.fn.mkdir(work, "p")
  work = vim.fs.normalize(assert(vim.uv.fs_realpath(work)), { expand_env = false })
  vim.api.nvim_set_current_dir(work)
  vim.env.LITERAL_NAME = "expanded"
  tab, before = vim.api.nvim_get_current_tabpage(), {}
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    before[buf] = true
  end
  vim.cmd("tab split")
  blank()
end

local function finish()
  if vim.api.nvim_tabpage_is_valid(tab) then
    vim.api.nvim_set_current_tabpage(tab)
  end
  vim.cmd("silent! tabonly!")
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if not before[buf] then
      pcall(vim.api.nvim_buf_delete, buf, { force = true })
    end
  end
  vim.env.LITERAL_NAME = nil
  vim.api.nvim_set_current_dir(cwd)
  vim.fn.delete(work, "rf")
end

describe("a file of a directory hover", function()
  before_each(begin)
  after_each(finish)

  local hover = require("hover")

  ---Show the hover on a folder that holds nothing but `path`.
  ---@param path string
  local function show(path)
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { "see " .. vim.fs.dirname(path) .. " here" })
    vim.api.nvim_win_set_cursor(0, { 1, 6 })
    assert.is_true(hover.show({ force = true }))
    assert.is_true(vim.wait(5000, function()
      return require("hover.float").win() ~= nil
    end, 10))
  end

  it("opens in the window the hover came from", function()
    for i, name in ipairs(names) do
      local path = put("list/" .. i .. "/" .. name)
      blank()
      show(path)
      assert.is_true(hover.dir_nav(1, 0))
      assert.equals(path, shown())
      assert.is_false(marked(), name)
    end
  end)

  it("opens in the current window when that one is gone", function()
    for i, name in ipairs(names) do
      local path = put("list/" .. i .. "/" .. name)
      blank()
      vim.cmd("split")
      blank()
      show(path)
      vim.cmd("noautocmd close")
      assert.is_true(hover.dir_nav(1, 0))
      assert.equals(path, shown())
      assert.is_false(marked(), name)
    end
  end)
end)
