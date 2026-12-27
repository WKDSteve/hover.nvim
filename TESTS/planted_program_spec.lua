-- TESTS/planted_program_spec.lua -- a program this plugin starts is never a file of the current folder: every argv
-- goes through `hover.start_argv`, which hands it to `lib.nvim.cross.executable.argv` where lib.nvim has that.
-- Nothing is started: `vim.system`, `jobstart` and `uv.spawn` are stand-ins.
---@diagnostic disable: duplicate-set-field

local LIB = "lib.nvim.cross.executable"
local PREFIX = "X:/of-path/"

---Starts that need no lookup: programs of Unix only, a path that is absolute already, or the text of a message.
local EXEMPT = {}

---A lib.nvim whose `argv` puts a folder in front, which shows that a start went through it; with `argv = false` one
---from before `argv`.
---@param real table
---@param has_argv boolean
---@return table
local function lib_with(real, has_argv)
  return setmetatable({}, {
    __index = function(_, key)
      if key ~= "argv" then
        return real[key]
      end
      if has_argv then
        return function(argv)
          return vim.list_extend({ PREFIX .. argv[1] }, argv, 2)
        end
      end
    end,
  })
end

---The program each of `starts` hands to the system, by its name.
---@param starts table<string, fun()>
---@return table<string, string>
local function programs(starts)
  local real = { system = vim.system, jobstart = rawget(vim.fn, "jobstart"), spawn = vim.uv.spawn }
  local seen
  local function note(program)
    seen = seen or program
  end
  vim.system = function(argv)
    note(argv[1])
    return {
      pid = 1,
      write = function() end,
      kill = function() end,
      wait = function()
        return { code = 1, signal = 0, stdout = "", stderr = "" }
      end,
    }
  end
  vim.fn.jobstart = function(argv)
    note(argv[1])
    return 0
  end
  vim.uv.spawn = function(program)
    note(program)
    return nil, "ENOENT: stand-in"
  end
  local out = {}
  local ok, err = pcall(function()
    for name, start in pairs(starts) do
      seen = nil
      start()
      out[name] = seen
    end
  end)
  vim.system, vim.fn.jobstart, vim.uv.spawn = real.system, real.jobstart, real.spawn
  if not ok then
    error(err, 0)
  end
  return out
end

---@type table<string, { program: string, start: fun() }>
local STARTS = {
  ["align_win"] = {
    program = "powershell.exe",
    start = function()
      require("hover.preview.align_win")._launch("windows", nil)
    end,
  },
  ["external"] = {
    program = "vlc",
    start = function()
      local executable = vim.fn.executable
      vim.fn.executable = function(name)
        return name == "vlc" and 1 or 0
      end
      local external = require("hover.preview.external")
      external.reset()
      pcall(external.open, "/tmp/clip.mp4", { align = true })
      external.reset()
      vim.fn.executable = executable
    end,
  },
}

---@param has_argv boolean
---@return table<string, string> got
---@return table<string, string> want
local function run(has_argv)
  local real = require(LIB)
  local starts, want = {}, {}
  for name, case in pairs(STARTS) do
    starts[name] = case.start
    want[name] = (has_argv and PREFIX or "") .. case.program
  end
  package.loaded[LIB] = lib_with(real, has_argv)
  local ok, got = pcall(programs, starts)
  package.loaded[LIB] = real
  if not ok then
    error(got, 0)
  end
  return got, want
end

---The argv for a name that only the current folder has.
---@return string[]
local function planted()
  local dir, cwd = vim.fn.tempname(), vim.fn.getcwd()
  vim.fn.mkdir(dir, "p")
  assert(io.open(dir .. "/planted-tool.exe", "w")):close()
  vim.api.nvim_set_current_dir(dir)
  local ok, argv = pcall(require("hover.start_argv"), { "planted-tool", "x" })
  vim.api.nvim_set_current_dir(cwd)
  vim.fn.delete(dir, "rf")
  assert(ok, argv)
  assert(
    not argv[1]:find(vim.fs.basename(dir), 1, true),
    "the file of the current folder: " .. argv[1]
  )
  return argv
end

---Lines that start a program without the helper near them.
---@return string[]
local function past_the_helper()
  local helper = debug.getinfo(require("hover.start_argv"), "S").source:sub(2)
  local root = vim.fs.normalize(helper):match("^(.*/lua/hover)/")
  local out, starts = {}, 0
  for name, kind in vim.fs.dir(root, { depth = 10 }) do
    if kind == "file" and name:find("%.lua$") then
      local lines = vim.fn.readfile(root .. "/" .. name)
      for i, line in ipairs(lines) do
        local code = line:gsub("%-%-.*$", "")
        local start = code:find("vim%.system[(,]")
          or code:find("fn%.jobstart[(,]")
          or code:find("%f[%w]l?uv%.spawn%(")
        if start then
          starts = starts + 1
          local near = table.concat(lines, "\n", math.max(1, i - 3), math.min(#lines, i + 2))
          local exempt = vim.iter(EXEMPT):any(function(text)
            return near:find(text, 1, true) ~= nil
          end)
          if not near:find("start_argv", 1, true) and not exempt then
            out[#out + 1] = name .. ":" .. i
          end
        end
      end
    end
  end
  assert(starts > 0, "the search finds starts at all")
  return out
end

describe("hover.start_argv", function()
  it("has its answer at every start", function()
    local got, want = run(true)
    assert.same(want, got)
  end)

  it("leaves the argv as it is with an older lib.nvim", function()
    local got, want = run(false)
    assert.same(want, got)
  end)

  it("never names a program of the current folder", function()
    local argv = planted()
    assert.equals("x", argv[2])
    if vim.fn.has("win32") == 1 and require(LIB).argv then
      assert.is_true(argv[1] ~= "planted-tool", "the bare name is not handed on")
    else
      assert.equals("planted-tool", argv[1])
    end
  end)

  it("is asked by every start of the plugin", function()
    assert.same({}, past_the_helper())
  end)
end)
