---@diagnostic disable: need-check-nil
-- The test body is the guard; see the note in TESTS/bare_path_spec.lua
-- (`LLS-42`).

-- TESTS/ocr_spec.lua -- `:Hover ocr` / `gO`: the text of the picture on
-- screen, through images.nvim's OCR.
--
-- images.nvim and tesseract are not needed: the answers that do not reach
-- them are pinned on a real float, and `images` is stood in for where one
-- would be asked.

describe("hover.ocr on a real float", function()
  local config = require("hover.config")
  local keys = require("hover.bindings.keymaps")
  local registry = require("hover.registry")
  local hover = require("hover")
  local root, win, prev_buf, buf, prev_isfname

  before_each(function()
    config.reset()
    registry.reset()
    keys.release()
    root = vim.fn.tempname()
    vim.fn.mkdir(root, "p")
    vim.fn.writefile({ "first line", "second line" }, root .. "/two.txt")
    prev_isfname = vim.o.isfname
    vim.o.isfname = "@,48-57,/,.,-,_,+,,,#,$,%,~,=,:"
    win = vim.api.nvim_get_current_win()
    prev_buf = vim.api.nvim_win_get_buf(win)
    buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_buf_set_name(buf, root .. "/notes.md")
    vim.api.nvim_win_set_buf(win, buf)
  end)

  after_each(function()
    hover.hide()
    keys.release()
    pcall(vim.api.nvim_win_set_buf, win, prev_buf)
    pcall(vim.api.nvim_buf_delete, buf, { force = true })
    vim.o.isfname = prev_isfname
    vim.fn.delete(root, "rf")
    config.reset()
    registry.reset()
  end)

  it("says so when no hover is open", function()
    local ok, message = hover.ocr()
    assert.is_false(ok)
    assert.same("no hover to read", message)
  end)

  it("says so when the hover shows no picture", function()
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "see ./two.txt here" })
    vim.api.nvim_win_set_cursor(win, { 1, 5 })
    assert.is_true(hover.show({ force = true }), "no hover opened")
    local ok, message = hover.ocr()
    assert.is_false(ok)
    assert.same("this hover shows no picture to read", message)
  end)

  it("binds gO while a float is up, and hands it back after", function()
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "see ./two.txt here" })
    vim.api.nvim_win_set_cursor(win, { 1, 5 })
    assert.is_true(hover.show({ force = true }))
    local m = vim.fn.maparg("gO", "n", false, true)
    assert.same("hover: read the text of the picture this hover shows", m.desc)
    hover.hide()
    local after = vim.fn.maparg("gO", "n", false, true)
    assert.are_not.equal("hover: read the text of the picture this hover shows", after.desc)
  end)

  -- Neovim's Markdown, help and man ftplugins set `gO` buffer-locally (the outline), and a buffer-local mapping
  -- beats the global one the hover borrows.
  it(
    "covers a buffer-local gO for the float's lifetime and gives it back, the global one too",
    function()
      local outline = 0
      vim.keymap.set("n", "gO", function()
        outline = outline + 1
      end, { buffer = buf, desc = "outline (buffer-local)" })
      vim.keymap.set("n", "gO", "<Nop>", { desc = "user global gO" })
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "see ./two.txt here" })
      vim.api.nvim_win_set_cursor(win, { 1, 5 })
      assert.is_true(hover.show({ force = true }))

      local m = vim.fn.maparg("gO", "n", false, true)
      assert.same(
        "hover: read the text of the picture this hover shows",
        m.desc,
        "the buffer-local key still wins"
      )
      assert.same(1, m.buffer)
      vim.api.nvim_feedkeys("gO", "x", false)
      assert.same(0, outline, "gO reached the outline instead of the hover")

      hover.hide()
      local after = vim.fn.maparg("gO", "n", false, true)
      assert.same("outline (buffer-local)", after.desc, "the buffer-local gO is back")
      vim.api.nvim_feedkeys("gO", "x", false)
      assert.same(1, outline)
      local global
      for _, g in ipairs(vim.api.nvim_get_keymap("n")) do
        if g.lhs == "gO" then
          global = g
        end
      end
      assert.is_not_nil(global, "the user's global gO is gone")
      assert.same("user global gO", global.desc)
      pcall(vim.keymap.del, "n", "gO")
    end
  )

  it(
    "puts a buffer-local gO back into its own buffer when another one is current at release",
    function()
      vim.keymap.set("n", "gO", "<Nop>", { buffer = buf, desc = "outline (buffer-local)" })
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "see ./two.txt here" })
      vim.api.nvim_win_set_cursor(win, { 1, 5 })
      assert.is_true(hover.show({ force = true }))
      local other = vim.api.nvim_create_buf(true, true)
      vim.api.nvim_win_set_buf(win, other)
      keys.release()
      assert.same(
        {},
        vim.api.nvim_buf_get_keymap(other, "n"),
        "the outline leaked into another buffer"
      )
      local back = vim.api.nvim_buf_get_keymap(buf, "n")
      assert.same(1, #back)
      assert.same("outline (buffer-local)", back[1].desc)
      vim.api.nvim_win_set_buf(win, buf)
      pcall(vim.api.nvim_buf_delete, other, { force = true })
    end
  )

  -- A hover that shows a picture file (here the rendered page of a PDF, made by a stand-in previewer): `hover.ocr`
  -- hands exactly that file to images.nvim. `images` and `images.ocr` are stood in, so no tesseract is needed.
  describe("with a picture on screen", function()
    local saved, seen

    local function open_pdf_hover()
      registry.register("fake-pdf", {
        previews = {
          pdf = function(_, opts)
            return {
              lines = {},
              canvas = {
                cols = math.floor(opts.max_width / 2),
                rows = math.floor(opts.max_lines / 2),
              },
              image_path = root .. "/page.png",
            }
          end,
        },
      })
      vim.fn.writefile({ "%PDF-1.4" }, root .. "/doc.pdf")
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "see ./doc.pdf here" })
      vim.api.nvim_win_set_cursor(win, { 1, 5 })
      assert.is_true(hover.show({ force = true }), "no hover opened")
    end

    before_each(function()
      saved = { images = package.loaded["images"], ocr = package.loaded["images.ocr"] }
      seen = {}
    end)

    after_each(function()
      package.loaded["images"] = saved.images
      package.loaded["images.ocr"] = saved.ocr
    end)

    it("hands the picture file on screen to images.ocr", function()
      package.loaded["images.ocr"] = {
        available = function()
          return true
        end,
      }
      package.loaded["images"] = {
        ocr = function(path)
          seen[#seen + 1] = path
          return true
        end,
      }
      open_pdf_hover()
      local ok, message = hover.ocr()
      assert.is_true(ok, message)
      assert.same({ root .. "/page.png" }, seen)
      assert.same("reading page.png ...", message)
    end)

    it("does not start a read when tesseract is not there", function()
      package.loaded["images.ocr"] = {
        available = function()
          return false
        end,
      }
      package.loaded["images"] = {
        ocr = function(path)
          seen[#seen + 1] = path
          return true
        end,
      }
      open_pdf_hover()
      local ok, message = hover.ocr()
      assert.is_false(ok)
      assert.same("OCR needs images.nvim and tesseract (see :checkhealth images)", message)
      assert.same({}, seen)
    end)
  end)
end)
