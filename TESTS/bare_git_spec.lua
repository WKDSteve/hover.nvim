---@diagnostic disable: need-check-nil
-- The test body is the guard; see the note in TESTS/bare_path_spec.lua
-- (`LLS-42`).

-- TESTS/bare_git_spec.lua -- reading a commit id out of a line, by form alone: no process, no repository. What git
-- says about it, and when the trigger asks, is TESTS/git_spec.lua.

local bare_git = require("hover.bare_git")

describe("bare_git.hex_run_at", function()
  ---@param line string
  ---@param col integer
  ---@return string|nil
  local function at(line, col)
    return bare_git.hex_run_at(line, col)
  end

  it("finds a short id in prose", function()
    assert.equals("bba2064", at("fixes bba2064 in the resolver", 8))
  end)

  it("finds a full 40-character id", function()
    local sha = string.rep("a1b2c3d4", 5)
    assert.equals(sha, at("see " .. sha .. " for it", 10))
  end)

  it("is bounded by punctuation, not by whitespace", function()
    assert.equals("deadb33f", at("reverted [deadb33f] yesterday", 12))
    assert.equals("deadb33f", at("fixes: deadb33f", 9))
  end)

  it("declines a run that is too short or too long", function()
    assert.is_nil(at("see abc123 here", 5)) -- 6
    assert.is_nil(at("see " .. string.rep("a1", 21) .. " here", 10)) -- 42
  end)

  it("declines a hex tail inside a longer word", function()
    -- The character on either side decides: `ff00ff` in `color_ff00ff` is
    -- part of an identifier, not an id someone can ask git about.
    assert.is_nil(at("local color_ff00ff = 1", 14))
    assert.is_nil(at("xdeadbeefy", 4))
  end)

  it("declines an all-digit run, which is a number", function()
    -- A line count, a year, a port. Requiring one a-f costs a few real short
    -- ids and saves asking git about every long integer in a log.
    assert.is_nil(at("took 12345678 ms", 7))
  end)

  it("declines a non-hex character", function()
    assert.is_nil(at("not hex: zzzzzzzz here", 12))
  end)

  it("declines an empty or out-of-range position", function()
    assert.is_nil(at("", 0))
    assert.is_nil(at("abc", 99))
  end)
end)

describe("bare_git.ref_at", function()
  local sha = "a1b2c3d4"

  it("reads the same reference asked for or not, with its repository", function()
    for _, force in ipairs({ false, true }) do
      assert.same({ sha = sha }, bare_git.ref_at("in " .. sha .. ".", 5, { force = force }))
      assert.same(
        { sha = sha, repo = "tool.nvim" },
        bare_git.ref_at("in tool.nvim@" .. sha, 5, { force = force })
      )
      assert.same(
        { sha = "1234567", repo = "tool", to = "deadbeef" },
        bare_git.ref_at("tool@1234567..deadbeef", 0, { force = force })
      )
    end
  end)

  it("reads a doubtful one only when asked", function()
    for line, col in pairs({
      ["the deadbeef word"] = 6,
      ["#" .. sha] = 3,
      ["x/" .. sha .. "/y"] = 4,
      [sha .. "..b1b2c3d4"] = 2,
    }) do
      assert.is_nil(bare_git.ref_at(line, col), line)
      assert.is_table(bare_git.ref_at(line, col, { force = true }), line)
    end
  end)

  it("does not take an option or a path for a repository", function()
    for _, line in ipairs({ "--upload-pack@" .. sha, "../x@" .. sha, "..@" .. sha }) do
      for col = 0, #line - 1 do
        local ref = bare_git.ref_at(line, col, { force = true })
        assert.is_nil(ref and ref.repo and ref.repo:find("^[.-]"), line)
      end
    end
  end)
end)
