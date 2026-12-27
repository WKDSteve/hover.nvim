---@diagnostic disable: need-check-nil
-- TESTS/shot_cancel_spec.lua -- one browser at a time: the exit of a killed render must not clear the record of the
-- render that replaced it. No browser runs; `vim.system` is a stand-in that keeps the exit callbacks.

local shot = require("hover.preview.shot")

describe("hover.preview.shot, a render replacing another", function()
  local saved_system, saved_provider, runs

  before_each(function()
    saved_system = vim.system
    saved_provider = package.loaded["lib.nvim.image_preview"]
    package.loaded["lib.nvim.image_preview"] = {
      detect = function()
        return "images.nvim"
      end,
    }
    runs = {}
    vim.system = function(argv, _, on_exit)
      local run = { url = argv[#argv], exit = on_exit, killed = false }
      runs[#runs + 1] = run
      return {
        kill = function()
          run.killed = true
        end,
      }
    end
    shot.reset()
  end)

  after_each(function()
    shot.reset()
    vim.system = saved_system
    package.loaded["lib.nvim.image_preview"] = saved_provider
  end)

  local function ask(url)
    shot.preview({ type = "url", raw = url, url = url }, {
      requested = true,
      shot_command = "no-such-browser",
      shot_cache_days = 0,
    }, function() end)
  end

  local function settle(run)
    run.exit({ code = 1 })
    local done = false
    vim.schedule(function()
      done = true
    end)
    vim.wait(1000, function()
      return done
    end)
  end

  local stamp = tostring(vim.uv.hrtime())
  local a = "https://a.example/" .. stamp
  local b = "https://b.example/" .. stamp
  local c = "https://c.example/" .. stamp

  it("still knows the running render after the killed one reports back", function()
    ask(a)
    ask(b)
    assert.is_true(runs[1].killed)

    settle(runs[1])
    ask(b)
    assert.equals(2, #runs, "a second browser was started for the page already rendering")

    ask(c)
    assert.is_true(runs[2].killed, "the render in flight could no longer be stopped")
  end)

  it("answers everyone who asked for the page while it rendered", function()
    for _, requested in ipairs({ true, false }) do
      shot.reset()
      runs = {}
      local url = ("https://d.example/%s-%s"):format(stamp, tostring(requested))
      local answers = {}
      for n = 1, 2 do
        shot.preview({ type = "url", raw = url, url = url }, {
          requested = requested,
          shot_delay_ms = 20,
          shot_command = "no-such-browser",
          shot_cache_days = 0,
        }, function(content)
          answers[n] = content.lines[1]
        end)
      end
      vim.wait(1000, function()
        return runs[1] ~= nil
      end)

      assert.equals(1, #runs)
      settle(runs[1])

      assert.is_truthy(
        (answers[2] or ""):find("did not render", 1, true),
        "the second caller was never answered"
      )
      assert.is_truthy(
        (answers[1] or ""):find("did not render", 1, true),
        "the first caller lost its answer"
      )
    end
  end)
end)
