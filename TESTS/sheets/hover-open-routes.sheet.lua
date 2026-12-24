-- Hand check: where `:Hover open` (and `gf` on the hover) sends what the float shows.
--   * without open.nvim and media.nvim: the system's opener;
--   * with open.nvim: a file to its `default` handler as a path, a link to its own pick as an address;
--   * a video: to media.nvim's player where one is configured, else the way of every file;
--   * no opener at all: the hover says so and stays.
-- The system's opener and the player are recording stand-ins (`fakes`), so nothing of this machine opens; open.nvim and
-- media.nvim are the real ones, open.nvim's `open` recorded on its way through. The routes on Windows and WSL are
-- open_outside_spec.lua. No `feature`: the two plugins are no dependency.
local SETUP = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
dofile(vim.fn.getcwd() .. "/TESTS/sheets/_bindings.lua")
_G.project = function()
  _G.sandbox()
  vim.fn.writefile({ "guide line 01" }, _G.root .. "/guide.txt")
  vim.fn.writefile({ "no real video" }, _G.root .. "/clip.mp4")
  _G.open("notes.md", "see ./guide.txt here", "see https://example.test/page here", "see ./clip.mp4 here")
end
---What the stand-ins were started with, the sandbox as ROOT.
_G.started = function()
  local out = {}
  for _, name in ipairs({ "xdg-open", "mpv" }) do
    for _, call in ipairs(require("testing.fake_programs").read(vim.env.TESTING_FAKES, name)) do
      local args = table.concat(call.argv, " ")
      out[#out + 1] = name .. " " .. args:gsub(vim.pesc(_G.root), "ROOT")
    end
  end
  return out
end]]

local WITH_PLUGINS = [[local h = dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
assert(h.add_deps("open.nvim", "media.nvim"))
require("open").setup({})
_G.asked = {}
local real = require("open").open
require("open").open = function(handler, what)
  _G.asked[#_G.asked + 1] = ("%s %s"):format(tostring(handler), what:gsub(vim.pesc(_G.root), "ROOT"))
  return real(handler, what)
end]]

local steps = {}
local function add(step)
  steps[#steps + 1] = step
end

---Hover the target of a line, open it with `keys`, and compare what was started by now.
local function open(line, keys, started, note)
  add({ keys = line .. "G05l", note = note })
  add({ keys = ":Hover show<CR>" })
  add({ wait = [[_G.float() ~= nil]], timeout = 5000 })
  add({ keys = keys, note = note .. ": open it" })
  add({
    wait = ("#_G.started() == #%s"):format(started),
    timeout = 5000,
    note = note .. ": one program started",
  })
  add({
    expect = ("_G.eq(_G.started(), %s)"):format(started),
    note = note .. ": which one, with what",
  })
  add({ wait = [[_G.float() == nil]], note = "the hover is gone" })
end

-- ---------- neither plugin ----------
add({
  lua = [[for _, dir in ipairs(vim.opt.rtp:get()) do
    if vim.uv.fs_stat(dir .. "/lua/open") or vim.uv.fs_stat(dir .. "/lua/media") then vim.opt.rtp:remove(dir) end
  end]],
  note = "what `requires` looked for off the runtimepath again",
})
add({
  lua = SETUP .. "\n_G.project()",
  note = "hover as the nvim config sets it up, neither open.nvim nor media.nvim",
})
add({ expect = [[not pcall(require, "open") and not pcall(require, "media")]] })
open(1, ":Hover open<CR>", [[{ "xdg-open ROOT/guide.txt" }]], "a file")
open(
  2,
  "gf",
  [[{ "xdg-open ROOT/guide.txt", "xdg-open https://example.test/page" }]],
  "a link, with gf"
)
open(
  3,
  ":Hover open<CR>",
  [[{ "xdg-open ROOT/guide.txt", "xdg-open https://example.test/page", "xdg-open ROOT/clip.mp4" }]],
  "a video"
)

-- ---------- open.nvim and media.nvim ----------
add({ restart = true, note = "a new editor, open.nvim and media.nvim beside hover" })
add({
  lua = SETUP .. "\n" .. WITH_PLUGINS .. [[

  _G.project()
  local before = #_G.started()
  local all = _G.started
  -- only what this editor started
  _G.started = function()
    local out, seen = {}, {}
    for _, line in ipairs(all()) do
      local name = line:match("^%S+")
      seen[name] = (seen[name] or 0) + 1
      if name ~= "xdg-open" or seen[name] > before then out[#out + 1] = line end
    end
    return out
  end]],
})
open(1, ":Hover open<CR>", [[{ "xdg-open ROOT/guide.txt" }]], "a file through open.nvim")
add({
  expect = [[_G.eq(_G.asked, { "default path=ROOT/guide.txt" })]],
  note = "its default handler, as a path",
})
open(
  2,
  "gf",
  [[{ "xdg-open ROOT/guide.txt", "xdg-open https://example.test/page" }]],
  "a link through open.nvim"
)
add({
  expect = [[_G.eq(_G.asked[2], "nil https://example.test/page")]],
  note = "its own pick, as an address",
})
open(
  3,
  ":Hover open<CR>",
  [[{ "xdg-open ROOT/guide.txt", "xdg-open https://example.test/page", "xdg-open ROOT/clip.mp4" }]],
  "a video, no player configured"
)
add({
  expect = [[_G.eq(_G.asked[3], "default path=ROOT/clip.mp4")]],
  note = "goes the way of a file",
})
add({
  lua = [[require("media").setup({ player = "mpv" })]],
  note = "a player configured in media.nvim",
})
open(
  3,
  ":Hover open<CR>",
  [[{ "xdg-open ROOT/guide.txt", "xdg-open https://example.test/page", "xdg-open ROOT/clip.mp4", "mpv ROOT/clip.mp4" }]],
  "a video, a player configured"
)
add({ expect = [[_G.eq(#_G.asked, 3)]], note = "media.nvim played it, open.nvim was not asked" })

-- ---------- no opener ----------
add({
  lua = [[vim.env.PATH = _G.root; require("lib.nvim.cross.executable").clear(); _G.forget(); _G.count = #_G.started()]],
})
add({ keys = "1G05l", note = "a machine without an opener" })
add({ keys = ":Hover show<CR>" })
add({ wait = [[_G.float() ~= nil]] })
add({ keys = ":Hover open<CR>" })
add({ wait = [[_G.noted("xdg-open not found")]], note = "the missing program is named" })
add({ expect = [[_G.float() ~= nil and #_G.started() == _G.count]], note = "and the hover stays" })
add({ expect = [[not _G.noted("no hover to open")]] })
add({ keys = "q" })
add({ wait = [[_G.float() == nil]] })

return {
  id = "hover.open-routes",
  title = "hover.nvim: :Hover open hands a file and a link to open.nvim, a video to media.nvim's player, else to the system",
  engine = "rpc",
  sizes = { { rows = 24, cols = 80 } },
  fakes = { "xdg-open", "mpv" },
  requires = {
    {
      lua = [[vim.fn.has("linux") == 1 and vim.fn.has("wsl") == 0]],
      reason = "the system's opener is xdg-open on Linux only (Windows and WSL: open_outside_spec.lua)",
    },
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("open.nvim", "media.nvim")]],
      reason = "open.nvim or media.nvim is not beside this repository",
    },
  },
  steps = steps,
  manual = {
    "Once with the programs of your machine: a file, a link and a video open where you expect them",
  },
}
