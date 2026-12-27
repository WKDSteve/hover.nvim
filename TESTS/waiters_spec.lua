-- TESTS/waiters_spec.lua -- everybody who waits for one conversion is answered, also when answering one of them fails.

local waiters = require("hover.waiters")

describe("hover.waiters.serve", function()
  local warned, saved_warn

  before_each(function()
    local notify = require("hover.notify")
    saved_warn = notify.warn
    warned = {}
    notify.warn = function(message)
      warned[#warned + 1] = message
    end
  end)

  after_each(function()
    require("hover.notify").warn = saved_warn
  end)

  local function waiter(raw, on_result)
    return { target = { type = "url", raw = raw }, opts = {}, on_result = on_result }
  end

  it("asks once for those who asked the same and answers each", function()
    local asked, got = 0, {}
    waiters.serve({
      waiter("a", function(c)
        got[#got + 1] = c
      end),
      waiter("a", function(c)
        got[#got + 1] = c
      end),
    }, function(_, _, done)
      asked = asked + 1
      done("page")
    end)
    assert.equals(1, asked)
    assert.same({ "page", "page" }, got)
  end)

  it("answers the others when one of the answers raises", function()
    local got = {}
    waiters.serve({
      waiter("a", function()
        error("the window is gone")
      end),
      waiter("a", function(c)
        got[#got + 1] = c
      end),
      waiter("b", function(c)
        got[#got + 1] = c
      end),
    }, function(_, _, done)
      done("page")
    end)
    assert.same({ "page", "page" }, got)
    assert.equals(1, #warned)
  end)

  it("says so to those whose content could not be made, and goes on", function()
    local first, second
    waiters.serve({
      waiter("a", function(c)
        first = c
      end),
      waiter("b", function(c)
        second = c
      end),
    }, function(target, _, done)
      if target.raw == "a" then
        error("no page")
      end
      done("page")
    end)
    assert.same({ "(the preview failed)" }, first.lines)
    assert.equals("page", second)
    assert.equals(1, #warned)
  end)
end)
