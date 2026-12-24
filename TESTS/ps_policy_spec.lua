---@diagnostic disable: duplicate-set-field
-- TESTS/ps_policy_spec.lua -- the Windows helper scripts run under the
-- machine's execution policy (no policy switch), and a refusal is said.
-- `vim.system` is stubbed: nothing is started.

local IS_WINDOWS = "lib.nvim.cross.platform.is_windows"

-- What Windows PowerShell 5.1 writes on a German machine: the text is
-- translated, the category and the error id are not.
local REFUSED_DE = table.concat({
  "Die Datei x.ps1 kann nicht geladen werden, da die Ausfuehrung von Skripts auf diesem System",
  "deaktiviert ist.",
  "    + CategoryInfo          : Sicherheitsfehler: (:) [], PSSecurityException",
  "    + FullyQualifiedErrorId : UnauthorizedAccess",
}, "\r\n")

describe("hover.preview helper scripts and the execution policy", function()
  local real_system, saved, argvs, warnings, stderr

  before_each(function()
    real_system = vim.system
    argvs, warnings, stderr = {}, {}, ""
    saved = {
      [IS_WINDOWS] = package.loaded[IS_WINDOWS],
      ["hover.notify"] = package.loaded["hover.notify"],
    }
    package.loaded[IS_WINDOWS] = function()
      return true
    end
    package.loaded["hover.notify"] = {
      warn = function(message)
        warnings[#warnings + 1] = message
      end,
    }
    require("hover.preview.ps_refusal").reset()
    vim.system = function(argv, _, on_exit)
      argvs[#argvs + 1] = argv
      local result = { code = 1, signal = 0, stdout = "", stderr = stderr }
      if on_exit then
        on_exit(result)
      end
      return {
        wait = function()
          return result
        end,
      }
    end
  end)

  after_each(function()
    vim.system = real_system
    package.loaded[IS_WINDOWS] = saved[IS_WINDOWS]
    package.loaded["hover.notify"] = saved["hover.notify"]
  end)

  local function settle()
    vim.wait(50, function()
      return false
    end, 5)
  end

  local function run_all()
    local monitor = require("hover.preview.monitor")
    monitor.detect()
    monitor.detect_async(function() end)
    require("hover.preview.align_win")._launch("windows", { x = 1, y = 2, w = 3, h = 4 })
    settle()
  end

  it("passes no policy switch", function()
    run_all()
    assert.equals(3, #argvs)
    for _, argv in ipairs(argvs) do
      local line = table.concat(argv, " "):lower()
      assert.is_nil(line:find("bypass", 1, true), line)
      assert.is_nil(line:find("executionpolicy", 1, true), line)
      assert.is_not_nil(line:find("-file ", 1, true), line)
    end
  end)

  it("says once that the script was refused, whatever the language", function()
    stderr = REFUSED_DE
    run_all()
    assert.equals(1, #warnings)
    assert.is_not_nil(warnings[1]:find("execution policy", 1, true))
  end)

  it("stays quiet on any other failure of a script", function()
    stderr = "    + FullyQualifiedErrorId : UnauthorizedAccessException,GetMonitorCommand"
    run_all()
    assert.equals(0, #warnings)
  end)
end)
