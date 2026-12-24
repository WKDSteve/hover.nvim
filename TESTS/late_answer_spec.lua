---@diagnostic disable: duplicate-set-field, need-check-nil
-- TESTS/late_answer_spec.lua -- a preview that is ready after the reader has gone. Whatever makes it (curl, git, a
-- renderer, a converter), its answer opens no float again that was closed, and does not replace the one of another
-- target. Every previewer is a stand-in that answers when the case says so; nothing is started.

local config = require("hover.config")
local float = require("hover.float")
local hover = require("hover")
local keys = require("hover.bindings.keymaps")
local registry = require("hover.registry")
local api = vim.api

describe("an answer that comes late", function()
  local dir, buf, saved, answers, killed

  ---What a slow previewer returns: a placeholder now, the answer when `answers[n]` is called.
  ---@param on_result fun(content: Hover.Content|nil)
  ---@return Hover.Content
  local function slow(_, _, on_result)
    answers[#answers + 1] = function()
      on_result({ lines = { "the late answer" } })
    end
    return { lines = { "working…" }, pending = true }
  end

  -- target type -> the text under the cursor, and the module and function that make its preview
  local KINDS = {
    { "git", "0123456789abcdef0123456789abcdef01234567", "hover.preview.git", "preview" },
    { "pdf", "./a.pdf", "hover.preview.media", "pdf" },
    { "office", "./a.docx", "hover.preview.office", "preview" },
    { "video", "./a.mp4", "hover.preview.video", "preview" },
  }

  local function shown()
    local b = float.buf()
    return float.win() and table.concat(api.nvim_buf_get_lines(b, 0, -1, false), "\n") or nil
  end

  ---The reader moves, and Neovim reports it.
  local function move(row, col)
    api.nvim_win_set_cursor(0, { row, col })
    api.nvim_exec_autocmds("CursorMoved", {})
  end

  ---Let what was deferred run: the grace period, `vim.schedule`.
  local function settle()
    vim.wait(30)
  end

  before_each(function()
    config.reset()
    registry.reset()
    keys.release()
    vim.g.hover_disable = nil
    answers, killed = {}, 0
    dir = vim.fs.normalize(vim.fn.tempname())
    vim.fn.mkdir(dir .. "/folder", "p")
    for _, name in ipairs({ "a.pdf", "a.docx", "a.mp4", "folder/inside.txt" }) do
      vim.fn.writefile({ "x" }, dir .. "/" .. name)
    end
    buf = api.nvim_create_buf(true, false)
    api.nvim_buf_set_name(buf, dir .. "/note.txt")
    api.nvim_set_current_buf(buf)
    saved = { isfname = vim.o.isfname, curl = package.loaded["lib.nvim.net.curl"], mods = {} }
    vim.o.isfname = "@,48-57,/,\\,.,-,_,+,,,#,$,%,~,=,:"
    for _, kind in ipairs(KINDS) do
      local mod = require(kind[3])
      saved.mods[#saved.mods + 1] = { mod, kind[4], mod[kind[4]] }
      mod[kind[4]] = slow
    end
    package.loaded["lib.nvim.net.curl"] = {
      fetch_raw = function(_, _, cb)
        answers[#answers + 1] = function()
          cb(true, { status = 200, status_text = "OK", headers = {}, body = "" })
        end
        return {
          kill = function()
            killed = killed + 1
            cb(false, { status = 0, status_text = "", headers = {}, body = "", error = "killed" })
          end,
        }
      end,
    }
    require("hover.preview.url").reset()
    require("hover.cache").reset()
    config.setup({
      placeholder_grace_ms = 1,
      links = { web = true, fetch = true },
    })
  end)

  after_each(function()
    hover.hide()
    for _, m in ipairs(saved.mods) do
      m[1][m[2]] = m[3]
    end
    package.loaded["lib.nvim.net.curl"] = saved.curl
    require("hover.preview.url").reset()
    require("hover.cache").reset()
    vim.o.isfname = saved.isfname
    config.reset()
    api.nvim_buf_delete(buf, { force = true })
    vim.fn.delete(dir, "rf")
  end)

  ---@param text string
  local function ask(text)
    api.nvim_buf_set_lines(
      buf,
      0,
      -1,
      false,
      { "see " .. text .. " here", "", "see ./folder here" }
    )
    api.nvim_win_set_cursor(0, { 1, 6 })
    assert.is_true(hover.show({ force = true }))
    assert.equals(1, #answers, "the previewer was asked")
  end

  local cases = vim.list_extend({ { "url", "https://example.test/page" } }, KINDS)
  for _, kind in ipairs(cases) do
    describe(kind[1], function()
      it("takes the place of the placeholder while the reader waits", function()
        ask(kind[2])
        settle()
        assert.is_not_nil(shown())
        local before = shown()
        answers[1]()
        settle()
        assert.are_not.equal(before, shown())
      end)

      it("does not open a float that a cursor move closed", function()
        ask(kind[2])
        settle()
        assert.is_not_nil(shown())
        move(2, 0)
        assert.is_nil(shown())
        answers[1]()
        settle()
        assert.is_nil(shown())
      end)

      it("does not open a float that was closed by its key", function()
        ask(kind[2])
        settle()
        assert.is_true(hover.dismiss())
        answers[1]()
        settle()
        assert.is_nil(shown())
      end)

      it("does not open one for a reader who left before there was any", function()
        ask(kind[2])
        move(2, 0)
        settle()
        assert.is_nil(shown(), "the placeholder")
        answers[1]()
        settle()
        assert.is_nil(shown(), "the answer")
      end)

      it("does not replace the float of another target", function()
        ask(kind[2])
        settle()
        move(3, 6)
        assert.is_true(hover.show({ force = true }))
        settle()
        assert.is_truthy(shown():find("inside.txt", 1, true))
        answers[1]()
        settle()
        assert.is_truthy(shown():find("inside.txt", 1, true))
      end)
    end)
  end

  it("still arrives when the reader comes back to the target while it is being made", function()
    -- Previewers do not start the same work twice: the answer of the first call is the only one there will be.
    ask("./a.docx")
    settle()
    move(1, 7)
    assert.is_nil(shown())
    config.setup({ placeholder_grace_ms = 1, auto_hover = { office = true } })
    assert.is_true(hover.show({}))
    settle()
    answers[1]()
    settle()
    assert.equals("the late answer", vim.trim(shown() or ""))
  end)

  it("a request nobody waits for is ended, and its end is no answer", function()
    for _, leave in ipairs({
      function()
        move(2, 0)
      end,
      hover.hide,
    }) do
      answers, killed = {}, 0
      ask("https://example.test/page")
      settle()
      leave()
      settle()
      assert.equals(1, killed)
      assert.is_nil(shown())
      -- asked again, the link is fetched again: "killed" was not kept as what the host said
      answers = {}
      ask("https://example.test/page")
      hover.hide()
    end
  end)
end)
