---@diagnostic disable: duplicate-set-field, need-check-nil
-- TESTS/open_operand_spec.lua -- what the opener of the system gets for the target of a hover: the real name of a file
-- that has a `$NAME` in it, and an address without the value of a variable. `vim.ui.open` is the real one, the start of
-- a program is replaced: nothing is started.

local config = require("hover.config")
local hover = require("hover")
local registry = require("hover.registry")
local uri = require("lib.nvim.uri")

describe("hover.open without open.nvim", function()
  if vim.fn.has("win32") == 1 then
    it("hands the target to vim.ui.open", function()
      print("n/a  Windows opens through lib.nvim, not through vim.ui.open")
    end)
    return
  end

  local MODULES = { "open", "media" }
  local real, saved, buf, dir, argv, mac

  before_each(function()
    registry.reset()
    config.reset()
    config.setup({ auto_hover = true, links = { web = true } })
    saved, argv, mac = {}, nil, false
    for _, name in ipairs(MODULES) do
      saved[name] = package.loaded[name]
      package.loaded[name] = false
    end
    real = { system = vim.system, has = vim.fn.has, executable = vim.fn.executable }
    vim.fn.has = function(feature)
      if feature == "wsl" then
        return 0
      elseif feature == "mac" then
        return mac and 1 or 0
      end
      return real.has(feature)
    end
    dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    dir = vim.fs.normalize(assert(vim.uv.fs_realpath(dir)), { expand_env = false })
    vim.env.HOVER_OPERAND = "value"
    buf = vim.api.nvim_create_buf(true, true)
    vim.api.nvim_set_current_buf(buf)
  end)

  after_each(function()
    vim.system, vim.fn.has, vim.fn.executable = real.system, real.has, real.executable
    for _, name in ipairs(MODULES) do
      package.loaded[name] = saved[name]
    end
    vim.env.HOVER_OPERAND = nil
    hover.hide()
    pcall(vim.api.nvim_buf_delete, buf, { force = true })
    vim.fn.delete(dir, "rf")
    registry.reset()
    config.reset()
  end)

  ---The arguments of the opener for `link`, without the program.
  ---@param link string
  ---@return string[]
  local function arguments(link)
    local function fixed()
      return { lines = { "a preview" } }
    end
    registry.register("fake.nvim", {
      sources = {
        function()
          return link, { kind = "fake", col = 0, col_end = 3 }
        end,
      },
      previews = { url = fixed, markdown = fixed },
    })
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "a link" })
    assert.is_true(hover.show({ force = true }))
    argv = nil
    vim.fn.executable = function(name)
      return name == "xdg-open" and 1 or real.executable(name)
    end
    vim.system = function(cmd)
      argv = cmd
      return {}
    end
    local opened = hover.open()
    vim.system, vim.fn.executable = real.system, real.executable
    assert.is_true(opened, link)
    assert.is_nil(require("hover.float").win(), "the float is closed")
    assert.equals(mac and "open" or "xdg-open", argv[1])
    return vim.list_slice(argv, 2)
  end

  ---@param name string
  ---@return string path
  local function put(name)
    local path = dir .. "/" .. name
    vim.fn.mkdir(vim.fs.dirname(path), "p")
    vim.fn.writefile({ name }, path)
    return path
  end

  it("opens the file whose name has a variable in it, not the one its value names", function()
    put("value.md")
    for _, name in ipairs({
      "$HOVER_OPERAND.md",
      "a b $HOVER_OPERAND.md",
      "ü 100% $HOVER_OPERAND.md",
      "$HOVER_OPERAND/x.md",
    }) do
      local path = put(name)
      for _, on_mac in ipairs({ false, true }) do
        mac = on_mac
        local got = arguments(path)
        assert.equals(1, #got)
        assert.equals("file://", got[1]:sub(1, 7), "an address, which vim.ui.open leaves alone")
        assert.equals(path, uri.to_fname(got[1]))
      end
    end
  end)

  it("hands over any other file by its path", function()
    for _, name in ipairs({ "plain.md", "$HOVER_OPERAND_UNSET.md", "100% a.md", "-R.md" }) do
      local path = put(name)
      assert.same({ path }, arguments(path))
    end
  end)

  it("hands a name with a dash in front over as an absolute path", function()
    local cwd = vim.fn.getcwd()
    put("-R.md")
    vim.api.nvim_set_current_dir(dir)
    local ok, got = pcall(arguments, "-R.md")
    vim.api.nvim_set_current_dir(cwd)
    assert(ok, got)
    assert.same({ dir .. "/-R.md" }, got)
  end)

  it("puts no value into an address", function()
    for _, address in ipairs({
      "https://example.invalid/$HOVER_OPERAND",
      "mailto:a@b.invalid?subject=$HOVER_OPERAND",
    }) do
      assert.same({ address }, arguments(address))
    end
    -- Neovim 0.13 reads this one as a path: the port is none
    local got = arguments("https://example.invalid:port/$HOVER_OPERAND")
    assert.equals(1, #got)
    assert.is_nil(got[1]:find("value", 1, true), got[1])
    assert.is_truthy(got[1]:find("HOVER_OPERAND", 1, true), got[1])
  end)
end)
