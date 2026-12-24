---@diagnostic disable: need-check-nil
-- TESTS/tasks_spec.lua -- the hover over a task id (`hover.tasks`), with and without tasks.nvim. tasks.nvim is stood
-- in for by a module with the one function that is asked.

local registry = require("hover.registry")
local tasks = require("hover.tasks")

local function write(lines)
  local path = vim.fn.tempname()
  vim.fn.writefile(lines, path)
  return path
end

describe("hover.tasks", function()
  before_each(function()
    registry.reset()
    package.loaded["tasks_nvim.resolve"] = nil
    package.preload["tasks_nvim.resolve"] = nil
  end)

  after_each(function()
    registry.reset()
    package.loaded["tasks_nvim.resolve"] = nil
    package.preload["tasks_nvim.resolve"] = nil
  end)

  local function fake(targets, token)
    package.loaded["tasks_nvim.resolve"] = {
      resolve_at = function()
        return targets, token
      end,
    }
  end

  it("registers nothing without tasks.nvim", function()
    assert.is_false(tasks.setup())
    assert.is_false(registry.has_positions())
  end)

  it("does not load tasks.nvim before the first hover", function()
    local loads = 0
    package.preload["tasks_nvim.resolve"] = function()
      loads = loads + 1
      return {
        resolve_at = function()
          return {}, nil
        end,
      }
    end
    assert.is_true(tasks.setup())
    assert.is_nil(package.loaded["tasks_nvim.resolve"])
    registry.position_at(0, 1, 0)
    assert.are.equal(1, loads)
  end)

  it("leaves the hover after one failed load", function()
    local loads = 0
    package.preload["tasks_nvim.resolve"] = function()
      loads = loads + 1
      error("broken")
    end
    assert.is_true(tasks.setup())
    assert.is_nil(registry.position_at(0, 1, 0))
    assert.is_nil(registry.position_at(0, 1, 0))
    assert.are.equal(1, loads)
    assert.is_false(registry.has_positions())
  end)

  it("shows title, status and path of every target", function()
    local open = write({ "---", "title: A", "status: blocked", "---", "status: not this one" })
    fake({
      { kind = "task", id = "a/b", title = "Open one", path = open, line = 1 },
      {
        kind = "done",
        id = "a/b",
        title = "Old one",
        path = "/x/done.md",
        line = 1,
        date = "2026-01-02",
      },
    }, "a/b")
    assert.is_true(tasks.setup())
    local content = registry.position_at(0, 1, 0)
    assert.are.equal("a/b", content.title)
    assert.are.same(
      { "Open one", "blocked", open, "", "Old one", "done 2026-01-02", "/x/done.md" },
      content.lines
    )
  end)

  it("shows the explanation of a group symbol", function()
    local path = write({ "---", "title: Perf", "---", "", "Why it is slow." })
    fake(
      { { kind = "group", id = "group/perf", title = "Perf", path = path, line = 1 } },
      "[[group/perf]]"
    )
    tasks.setup()
    assert.are.same({ "Perf", path, "Why it is slow." }, registry.position_at(0, 1, 0).lines)
  end)

  it("says nothing where there is no id", function()
    fake({}, nil)
    tasks.setup()
    assert.is_nil(registry.position_at(0, 1, 0))
  end)
end)
