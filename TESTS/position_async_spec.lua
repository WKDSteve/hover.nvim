---@diagnostic disable: duplicate-set-field, need-check-nil
-- TESTS/position_async_spec.lua -- a position preview that answers later: `on_result`, pending, cancel. Every
-- contribution is a stand-in that answers when the case says so; nothing is started, no network, no clipboard.

local config = require("hover.config")
local float = require("hover.float")
local hover = require("hover")
local keys = require("hover.bindings.keymaps")
local pointer = require("hover.pointer")
local registry = require("hover.registry")
local api = vim.api

---What `under()` of the pointer says while a case runs.
---@type { at: table|nil, mouse: table }
local mouse = { at = nil, mouse = { screenrow = 0, screencol = 0 } }

---A contribution that answers when told to.
---@param opts? { lines?: string[]|false, quiet?: boolean }
---@return function fn
---@return { calls: integer, cancelled: integer, sinks: function[], sink: function|nil } seen
local function slow(opts)
  opts = opts or {}
  local seen = { calls = 0, cancelled = 0, sinks = {} }
  local function fn(_, _, _, on_result)
    seen.calls = seen.calls + 1
    seen.sink = on_result
    if not on_result then
      return { lines = { "the answer at once" } }
    end
    seen.sinks[#seen.sinks + 1] = on_result
    local lines
    if opts.lines ~= false then
      lines = opts.lines or { "working…" }
    end
    return {
      pending = true,
      lines = lines,
      quiet = opts.quiet,
      cancel = function()
        seen.cancelled = seen.cancelled + 1
      end,
    }
  end
  return fn, seen
end

---@param name string
---@param fn function
local function register(name, fn)
  registry.register(name, { positions = { fn } })
end

---Let what was deferred run: the grace period, `vim.schedule`.
local function settle()
  vim.wait(30)
end

---@return string|nil
local function shown()
  local w = float.win()
  return w and table.concat(api.nvim_buf_get_lines(float.buf(), 0, -1, false), "\n") or nil
end

describe("registry.position_at with an answer that comes later", function()
  before_each(function()
    registry.reset()
  end)

  after_each(function()
    registry.reset()
  end)

  it("says that it can", function()
    assert.is_true(registry.async_positions)
  end)

  it("passes no on_result to a contribution when the caller cannot wait", function()
    local fn, seen = slow()
    register("a", fn)
    local content = registry.position_at(0, 1, 0)
    assert.same({ "the answer at once" }, content.lines)
    assert.is_nil(seen.sink)
  end)

  it("reads a pending answer to a caller that cannot wait as a decline, and ends it", function()
    local cancelled = 0
    register("stubborn", function()
      return {
        pending = true,
        lines = { "never" },
        cancel = function()
          cancelled = cancelled + 1
        end,
      }
    end)
    register("b", function()
      return { lines = { "B" } }
    end)
    local content, name = registry.position_at(0, 1, 0)
    assert.same({ "B" }, content.lines)
    assert.equals("b", name)
    assert.equals(1, cancelled)
  end)

  it("hands the answer over once, on the main loop", function()
    local fn, seen = slow()
    register("a", fn)
    local got = {}
    local content, name, entry = registry.position_at(0, 1, 0, {
      on_result = function(result)
        got[#got + 1] = result or "declined"
      end,
    })
    assert.is_true(content.pending)
    assert.equals("a", name)
    assert.is_not_nil(entry)
    seen.sink({ lines = { "late" } })
    assert.same({}, got, "not called from inside the contributor's call")
    seen.sink({ lines = { "a second time" } })
    settle()
    assert.same({ { lines = { "late" } } }, got)
  end)

  it("calls nobody after cancel, and cancels once", function()
    local fn, seen = slow()
    register("a", fn)
    local got = 0
    local content = registry.position_at(0, 1, 0, {
      on_result = function()
        got = got + 1
      end,
    })
    content.cancel()
    content.cancel()
    seen.sink({ lines = { "late" } })
    settle()
    assert.equals(0, got)
    assert.equals(1, seen.cancelled)
  end)

  it("calls nobody when cancel comes after the answer, before it is delivered", function()
    local fn, seen = slow()
    register("a", fn)
    local got = 0
    local content = registry.position_at(0, 1, 0, {
      on_result = function()
        got = got + 1
      end,
    })
    seen.sink({ lines = { "late" } })
    content.cancel()
    settle()
    assert.equals(0, got)
    -- the contributor answered: there is nothing left of it to end
    assert.equals(0, seen.cancelled)
  end)

  it("takes an answer given before the function returned", function()
    register("cached", function(_, _, _, on_result)
      on_result({ lines = { "from the cache" } })
      return { pending = true, lines = { "working…" } }
    end)
    local content = registry.position_at(0, 1, 0, { on_result = function() end })
    assert.is_nil(content.pending)
    assert.same({ "from the cache" }, content.lines)
  end)

  it("walks the others only, starting behind an entry", function()
    local asked = {}
    for _, name in ipairs({ "a", "b", "c" }) do
      register(name, function()
        asked[#asked + 1] = name
        return { lines = { name } }
      end)
    end
    local _, _, second = registry.position_at(0, 1, 0, { nth = 2 })
    asked = {}
    local _, name, third = registry.position_at(0, 1, 0, { ring = second })
    assert.equals("c", name)
    assert.same({ "c" }, asked)
    local _, after = registry.position_at(0, 1, 0, { ring = second, after = third })
    assert.equals("a", after)
  end)
end)

describe("a position hover that is answered later", function()
  local buf, win, prev_buf, real_under

  before_each(function()
    config.reset()
    registry.reset()
    keys.release()
    hover.hide()
    vim.g.hover_disable = nil
    win = api.nvim_get_current_win()
    prev_buf = api.nvim_win_get_buf(win)
    buf = api.nvim_create_buf(true, false)
    api.nvim_win_set_buf(win, buf)
    api.nvim_buf_set_lines(buf, 0, -1, false, { "plain words here", "more words" })
    api.nvim_win_set_cursor(win, { 1, 1 })
    config.setup({
      placeholder_grace_ms = 1,
      paths = { enabled = false },
      git = { auto = false },
      auto_hover = { position = true },
      persist = false,
    })
    real_under = pointer.under
    pointer.under = function()
      return mouse.at, mouse.mouse
    end
    mouse.at, mouse.mouse = nil, { screenrow = 0, screencol = 0 }
  end)

  after_each(function()
    hover.hide()
    keys.release()
    pointer.under = real_under
    pcall(api.nvim_win_set_buf, win, prev_buf)
    pcall(api.nvim_buf_delete, buf, { force = true })
    config.reset()
    registry.reset()
  end)

  ---The reader moves, and Neovim reports it.
  local function move(row, col)
    api.nvim_win_set_cursor(win, { row, col })
    api.nvim_exec_autocmds("CursorMoved", {})
  end

  ---@param row integer
  ---@param col integer
  ---@return table
  local function at(row, col)
    return { win = win, buf = buf, row = row, col = col, screenrow = row, screencol = col + 1 }
  end

  ---Rest the pointer on a cell, as `hover.pointer` does.
  local function point(row, col)
    mouse.at = at(row, col)
    mouse.mouse = { screenrow = 40, screencol = col + 1 }
    return hover.show({ pointer = mouse.at })
  end

  local function answer(seen, n, content)
    seen.sinks[n](content)
    settle()
  end

  it("shows the placeholder after the grace period, then the answer", function()
    local fn, seen = slow()
    register("a", fn)
    assert.is_true(hover.show({ force = true }))
    assert.is_nil(shown(), "nothing before the grace period")
    settle()
    assert.equals("working…", shown())
    answer(seen, 1, { lines = { "the late answer" } })
    assert.equals("the late answer", shown())
    assert.equals(0, seen.cancelled)
  end)

  it("opens nothing before the answer where it asks for quiet", function()
    local fn, seen = slow({ quiet = true })
    register("a", fn)
    hover.show({ force = true })
    settle()
    assert.is_nil(shown())
    answer(seen, 1, { lines = { "the late answer" } })
    assert.equals("the late answer", shown())
  end)

  it("opens nothing once the cursor is elsewhere", function()
    local fn, seen = slow({ lines = false })
    register("a", fn)
    hover.show({ force = true })
    api.nvim_win_set_cursor(win, { 2, 0 })
    answer(seen, 1, { lines = { "too late" } })
    assert.is_nil(shown())
  end)

  it("opens nothing once the window shows another buffer", function()
    local fn, seen = slow({ lines = false })
    register("a", fn)
    hover.show({ force = true })
    api.nvim_win_set_buf(win, prev_buf)
    answer(seen, 1, { lines = { "too late" } })
    assert.is_nil(shown())
  end)

  it("opens nothing once the buffer is gone", function()
    local fn, seen = slow({ lines = false })
    register("a", fn)
    hover.show({ force = true })
    api.nvim_win_set_buf(win, prev_buf)
    api.nvim_buf_delete(buf, { force = true })
    answer(seen, 1, { lines = { "too late" } })
    assert.is_nil(shown())
  end)

  it("does not open a placeholder that a cursor move closed", function()
    local fn, seen = slow()
    register("a", fn)
    hover.show({ force = true })
    settle()
    move(2, 0)
    assert.is_nil(shown())
    assert.equals(1, seen.cancelled)
    api.nvim_win_set_cursor(win, { 1, 1 })
    answer(seen, 1, { lines = { "too late" } })
    assert.is_nil(shown())
  end)

  it("does not open a float that hide() closed, and ends the request", function()
    local fn, seen = slow()
    register("a", fn)
    hover.show({ force = true })
    hover.hide()
    assert.equals(1, seen.cancelled)
    answer(seen, 1, { lines = { "too late" } })
    assert.is_nil(shown())
  end)

  it("can be waved away before anything is on screen", function()
    local fn, seen = slow({ lines = false })
    register("a", fn)
    hover.show({ force = true })
    assert.is_true(hover.dismiss())
    assert.equals(1, seen.cancelled)
    answer(seen, 1, { lines = { "too late" } })
    assert.is_nil(shown())
  end)

  it("ends the older request when a newer one is made", function()
    local fn, seen = slow({ lines = false })
    register("a", fn)
    hover.show({ force = true })
    api.nvim_win_set_cursor(win, { 2, 1 })
    hover.show({ force = true })
    assert.equals(2, seen.calls)
    assert.equals(1, seen.cancelled)
    answer(seen, 1, { lines = { "the old one" } })
    assert.is_nil(shown())
    answer(seen, 2, { lines = { "the new one" } })
    assert.equals("the new one", shown())
  end)

  it("is left alone by its own trigger, while pending and once answered", function()
    local fn, seen = slow({ lines = false })
    register("a", fn)
    assert.is_true(hover.show({}))
    assert.is_true(hover.show({}))
    assert.equals(1, seen.calls)
    answer(seen, 1, { lines = { "answered" } })
    local first = float.win()
    assert.is_true(hover.show({}))
    assert.equals(1, seen.calls)
    assert.equals(0, seen.cancelled)
    assert.equals(first, float.win())
  end)

  it("keeps a requested question a trigger would not ask", function()
    local fn, seen = slow({ lines = false })
    registry.register("a", { positions = { { fn = fn, on_request = true } } })
    hover.show({ force = true })
    assert.is_true(hover.show({}))
    assert.equals(0, seen.cancelled)
    answer(seen, 1, { lines = { "answered" } })
    assert.equals("answered", shown())
  end)

  it("asks the next one when it declines after all", function()
    local fn, seen = slow()
    local calls = 0
    register("a", fn)
    register("b", function()
      calls = calls + 1
      return { lines = { "B" } }
    end)
    hover.show({ force = true })
    assert.equals(0, calls)
    answer(seen, 1, nil)
    assert.equals("B", shown())
    assert.equals(1, calls)
  end)

  it("closes the placeholder when nobody answers after all", function()
    local fn, seen = slow()
    register("a", fn)
    hover.show({ force = true })
    settle()
    assert.is_not_nil(shown())
    answer(seen, 1, nil)
    assert.is_nil(shown())
  end)

  it("is not held up by a contribution that raises", function()
    local sink
    register("raises", function(_, _, _, on_result)
      sink = on_result
      error("boom")
    end)
    register("b", function()
      return { lines = { "B" } }
    end)
    assert.is_true(hover.show({ force = true }))
    assert.equals("B", shown())
    sink({ lines = { "from the broken one" } })
    settle()
    assert.equals("B", shown())
  end)

  it("takes an answer from a fast event context", function()
    local sink
    register("timer", function(_, _, _, on_result)
      sink = on_result
      return { pending = true }
    end)
    hover.show({ force = true })
    local fired = false
    local timer = vim.uv.new_timer()
    timer:start(1, 0, function()
      sink({ lines = { "from a callback" } })
      fired = true
      timer:close()
    end)
    vim.wait(200, function()
      return fired and float.win() ~= nil
    end)
    assert.equals("from a callback", shown())
  end)

  it("steps on to a slow answer, the one on screen staying until then", function()
    local first = 0
    register("a", function()
      first = first + 1
      return { lines = { "A" } }
    end)
    local fn, seen = slow({ lines = false })
    register("b", fn)
    hover.show({ force = true })
    assert.is_true(hover.next_position())
    assert.equals("A", shown())
    answer(seen, 1, { lines = { "B" } })
    assert.equals("B", shown())
    assert.equals(1, first, "the earlier one is not asked again to count it")
    assert.is_true(hover.next_position())
    assert.equals("A", shown(), "it wraps")
  end)

  it("keeps the answer on screen when the next one declines after all", function()
    register("a", function()
      return { lines = { "A" } }
    end)
    local fn, seen = slow()
    register("b", fn)
    hover.show({ force = true })
    hover.next_position()
    settle()
    assert.equals("working…", shown())
    answer(seen, 1, nil)
    assert.equals("A", shown())
  end)

  it(
    "goes back to the answer, not to a placeholder, when a step on a step finds nothing",
    function()
      local asked = 0
      register("a", function()
        asked = asked + 1
        return asked == 1 and { lines = { "A" } } or nil
      end)
      local first, first_seen = slow({ lines = { "b is working" } })
      register("b", first)
      local second, second_seen = slow({ lines = { "c is working" } })
      register("c", second)
      hover.show({ force = true })
      hover.next_position()
      settle()
      assert.equals("b is working", shown())
      assert.is_true(hover.next_position())
      assert.equals("c is working", shown())
      assert.equals(1, first_seen.cancelled)
      answer(second_seen, 1, nil)
      assert.equals("A", shown())
    end
  )

  it("holds a step to the word the pointer has moved on to under the same answer", function()
    register("a", function()
      return { lines = { "A" } }
    end)
    local fn, seen = slow({ lines = false })
    register("b", fn)
    point(1, 1)
    point(1, 7)
    hover.next_position()
    -- A hand that trembles within the word: the cell changes, the word does not.
    mouse.mouse = { screenrow = 40, screencol = 9 }
    answer(seen, 1, { lines = { "B" } })
    assert.equals("B", shown())
  end)

  it("keeps a step for a pointer that has not stirred, though no character is under it", function()
    register("a", function()
      return { lines = { "A" } }
    end)
    local fn, seen = slow({ lines = false })
    register("b", fn)
    point(1, 7)
    hover.next_position()
    -- As where the pointer rested on the float before, and the next one is smaller.
    mouse.at = nil
    answer(seen, 1, { lines = { "B" } })
    assert.equals("B", shown())
  end)

  it("counts the pointer's place, not the cursor's", function()
    local fn, seen = slow({ lines = false })
    register("a", fn)
    assert.is_true(point(1, 7))
    api.nvim_win_set_cursor(win, { 2, 0 })
    answer(seen, 1, { lines = { "about the pointed word" } })
    assert.equals("about the pointed word", shown())
  end)

  it("opens nothing once the pointer is on another word", function()
    local fn, seen = slow({ lines = false })
    register("a", fn)
    point(1, 1)
    mouse.at = at(1, 7)
    answer(seen, 1, { lines = { "too late" } })
    assert.is_nil(shown())
  end)

  it("opens nothing once the pointer is on no character", function()
    local fn, seen = slow({ lines = false })
    register("a", fn)
    point(1, 1)
    mouse.at = nil
    answer(seen, 1, { lines = { "too late" } })
    assert.is_nil(shown())
  end)

  it("keeps the question while the pointer stays within the word", function()
    local fn, seen = slow({ lines = false })
    register("a", fn)
    point(1, 6)
    point(1, 9)
    assert.equals(1, seen.calls)
    assert.equals(0, seen.cancelled)
    point(1, 1)
    assert.equals(2, seen.calls)
    assert.equals(1, seen.cancelled)
  end)

  it("ends the pointer's question when the pointer is on nothing", function()
    local fn, seen = slow({ lines = false })
    register("a", fn)
    point(1, 1)
    hover.unpoint()
    assert.equals(1, seen.cancelled)
    answer(seen, 1, { lines = { "too late" } })
    assert.is_nil(shown())
  end)

  it("keeps asking for a pinned placeholder when the pointer is on nothing", function()
    local fn, seen = slow()
    register("a", fn)
    point(1, 1)
    settle()
    assert.is_true(hover.pin(true))
    mouse.at = nil
    hover.unpoint()
    assert.equals(0, seen.cancelled)
    answer(seen, 1, { lines = { "for the pinned one" } })
    assert.equals("for the pinned one", shown())
    assert.is_true(hover.pinned())
  end)

  it("closes a pinned placeholder and says so once when nobody answers", function()
    local fn, seen = slow()
    register("a", fn)
    point(1, 1)
    settle()
    hover.pin(true)
    mouse.at = nil
    hover.unpoint()
    local notify = require("hover.notify")
    local real_info, said = notify.info, {}
    notify.info = function(message)
      said[#said + 1] = message
    end
    local ok, err = pcall(answer, seen, 1, nil)
    notify.info = real_info
    assert.is_true(ok, tostring(err))
    assert.is_nil(shown())
    assert.same({ "no answer here" }, said)
  end)

  it("leaves no pinned placeholder behind for an answer that is dropped", function()
    local fn, seen = slow()
    register("a", fn)
    hover.show({ force = true })
    settle()
    hover.pin(true)
    api.nvim_win_set_buf(win, prev_buf)
    api.nvim_buf_delete(buf, { force = true })
    answer(seen, 1, { lines = { "nowhere to go" } })
    assert.is_nil(shown())
  end)

  it("replaces a placeholder the reader is inside of, and keeps them inside", function()
    local fn, seen = slow()
    register("a", fn)
    hover.show({ force = true })
    settle()
    assert.is_true(hover.focus())
    answer(seen, 1, { lines = { "the late answer" } })
    assert.equals("the late answer", shown())
    assert.is_true(float.is_focused())
    -- the pin of the visit goes with it
    assert.is_true(float.unfocus())
    assert.is_false(hover.pinned())
  end)

  it("goes back inside the float to the answer a step came from", function()
    register("a", function()
      return { lines = { "A" } }
    end)
    local fn, seen = slow()
    register("b", fn)
    hover.show({ force = true })
    hover.next_position()
    settle()
    assert.is_true(hover.focus())
    answer(seen, 1, nil)
    assert.equals("A", shown())
    assert.is_true(float.is_focused())
    float.unfocus()
    assert.is_false(hover.pinned())
  end)

  it("keeps the reader inside the float across a step answered at once", function()
    register("a", function()
      return { lines = { "A" } }
    end)
    register("b", function()
      return { lines = { "B" } }
    end)
    hover.show({ force = true })
    assert.is_true(hover.focus())
    assert.is_true(hover.next_position())
    assert.equals("B", shown())
    assert.is_true(float.is_focused())
    -- the pin of the visit goes with it
    assert.is_true(float.unfocus())
    assert.is_false(hover.pinned())
  end)

  it("keeps the reader's own pin across a step answered at once", function()
    register("a", function()
      return { lines = { "A" } }
    end)
    register("b", function()
      return { lines = { "B" } }
    end)
    hover.show({ force = true })
    assert.is_true(hover.pin(true))
    assert.is_true(hover.next_position())
    assert.equals("B", shown())
    assert.is_true(hover.pinned())
  end)

  it("keeps a waved away position hover away for every round of the trigger", function()
    register("a", function()
      return { lines = { "A" } }
    end)
    hover.show({})
    assert.is_true(hover.dismiss())
    assert.is_false(hover.show({}))
    assert.is_false(hover.show({}))
    assert.is_nil(shown())
  end)

  it("keeps a waved away question away for every round of the trigger", function()
    local fn = slow()
    register("a", fn)
    hover.show({})
    settle()
    assert.is_true(hover.dismiss())
    assert.is_false(hover.show({}))
    assert.is_false(hover.show({}))
    settle()
    assert.is_nil(shown())
  end)

  it("keeps a waved away position hover away from a pointer that stays there", function()
    register("a", function()
      return { lines = { "A" } }
    end)
    point(1, 1)
    assert.is_true(hover.dismiss())
    assert.is_false(point(1, 1))
    assert.is_false(point(1, 2))
    assert.is_nil(shown())
  end)

  it("drops what was not asked for once the mode is manual", function()
    local fn, seen = slow({ lines = false })
    register("a", fn)
    point(1, 1)
    config.set_runtime({ "mode" }, "manual")
    answer(seen, 1, { lines = { "too late" } })
    assert.is_nil(shown())
  end)

  ---A contribution whose first question waits with a placeholder and whose second as `later` says.
  ---@param later? { lines?: string[]|false, quiet?: boolean }
  ---@return { cancelled: integer, sinks: function[] } first_seen
  ---@return { cancelled: integer, sinks: function[] } second_seen
  local function then_waits(later)
    local first, first_seen = slow()
    local second, second_seen = slow(later)
    local calls = 0
    register("a", function(...)
      calls = calls + 1
      local fn = calls == 1 and first or second
      return fn(...)
    end)
    return first_seen, second_seen
  end

  it("takes a pinned placeholder away when a question elsewhere waits quietly", function()
    local first_seen, second_seen = then_waits({ quiet = true })
    hover.show({ force = true })
    settle()
    assert.is_true(hover.pin(true))
    api.nvim_win_set_cursor(win, { 2, 1 })
    assert.is_true(hover.show({ force = true }))
    assert.equals(1, first_seen.cancelled)
    settle()
    assert.is_nil(shown())
    answer(second_seen, 1, { lines = { "from elsewhere" } })
    assert.equals("from elsewhere", shown())
    assert.is_false(hover.pinned())
  end)

  it("takes a placeholder away when the same place is asked anew and waits quietly", function()
    then_waits({ quiet = true })
    hover.show({ force = true })
    settle()
    assert.equals("working…", shown())
    hover.show({ force = true })
    settle()
    assert.is_nil(shown())
  end)

  it("leaves no pinned placeholder when the reader moves on before the next one", function()
    then_waits()
    hover.show({ force = true })
    settle()
    assert.is_true(hover.pin(true))
    api.nvim_win_set_cursor(win, { 2, 1 })
    hover.show({ force = true })
    -- Gone before the grace period: the new placeholder is never shown.
    api.nvim_win_set_cursor(win, { 1, 1 })
    settle()
    assert.is_nil(shown())
  end)

  it("takes away the placeholder of one that declined when the next one waits quietly", function()
    local first, first_seen = slow()
    register("a", first)
    local second, second_seen = slow({ quiet = true })
    register("b", second)
    hover.show({ force = true })
    settle()
    assert.equals("working…", shown())
    answer(first_seen, 1, nil)
    assert.is_nil(shown())
    answer(second_seen, 1, { lines = { "from b" } })
    assert.equals("from b", shown())
  end)

  it("goes back to the answer when a step's placeholder gives way to a quiet one", function()
    register("a", function()
      return { lines = { "A" } }
    end)
    local first, first_seen = slow()
    register("b", first)
    local second = slow({ lines = false })
    register("c", second)
    hover.show({ force = true })
    hover.next_position()
    settle()
    assert.equals("working…", shown())
    answer(first_seen, 1, nil)
    assert.equals("A", shown())
  end)

  it("does the same for a step taken on the placeholder of a step", function()
    register("a", function()
      return { lines = { "A" } }
    end)
    local first = slow()
    register("b", first)
    local second = slow({ quiet = true })
    register("c", second)
    hover.show({ force = true })
    hover.next_position()
    settle()
    assert.equals("working…", shown())
    assert.is_true(hover.next_position())
    assert.equals("A", shown())
  end)
end)
