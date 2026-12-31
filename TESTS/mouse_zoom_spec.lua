---@diagnostic disable: need-check-nil, duplicate-set-field
-- TESTS/mouse_zoom_spec.lua -- the wheel zooms where it points, the held wheel button moves the view.
--
-- Everything the terminal or a program would do is a stand-in: the crop is a file copy that waits until the test
-- lets it go, the drawing is a list, the pointer is a table. `images.viewport` is one too, so that this runs
-- without images.nvim; one case at the end holds the real module to the same answers where it is installed.
-- What only a terminal can say: that the picture is there, and how the movement feels.

local config = require("hover.config")
local media = require("hover.preview.media")
local keys = require("hover.bindings.keymaps")
local float = require("hover.float")
local registry = require("hover.registry")
local hover = require("hover")
local provider = require("lib.nvim.image_preview")

local WIDTH, HEIGHT = 1200, 800

---@param path string
local function fake_png(path)
  local function be32(n)
    return string.char(0, 0, math.floor(n / 256) % 256, n % 256)
  end
  local f = assert(io.open(path, "wb"))
  f:write("\137PNG\r\n\26\n" .. be32(13) .. "IHDR" .. be32(WIDTH) .. be32(HEIGHT))
  f:write(string.rep("\0", 16))
  f:close()
end

--- The few functions of `images.viewport` this feature calls, without its care for odd input.
---@return table
local function viewport_stand_in()
  local function clamp(px, x, y, w, h)
    return {
      x = math.max(0, math.min(px.width - w, math.floor(x + 0.5))),
      y = math.max(0, math.min(px.height - h, math.floor(y + 0.5))),
      w = w,
      h = h,
    }
  end
  local vp = { API = 2, ZOOM_STEP = 1.5, FLOOR_PX = 32 }
  function vp.rect_for(px, level, cx, cy)
    local w, h = math.floor(px.width / 1.5 ^ level), math.floor(px.height / 1.5 ^ level)
    return clamp(px, math.floor(cx * px.width - w / 2), math.floor(cy * px.height - h / 2), w, h)
  end
  function vp.zoom_at(px, rect, factor, fx, fy)
    local w, h = math.floor(rect.w / factor + 0.5), math.floor(rect.h / factor + 0.5)
    return clamp(px, rect.x + fx * (rect.w - w), rect.y + fy * (rect.h - h), w, h)
  end
  function vp.drag(px, rect, box, dcols, drows)
    return clamp(
      px,
      rect.x - dcols * rect.w / box.cols,
      rect.y - drows * rect.h / box.rows,
      rect.w,
      rect.h
    )
  end
  function vp.image_box(width, height)
    return { cols = width, rows = height, col_off = 0, row_off = 0 }
  end
  function vp.fraction_at(box, row, col)
    local function part(cell, n)
      return math.max(0, math.min(1, (cell - 0.5) / n))
    end
    return part(col, box.cols), part(row, box.rows), true
  end
  return vp
end

describe("the mouse on a zoomable hover", function()
  local root, win, buf, prev_buf, prev, saved_modules, real_can_zoom, real_detect
  ---@type { path: string, spec: string, finish: fun(ok: boolean) }[]
  local crops
  ---@type string[] every picture drawn into a float
  local drawn
  local at
  ---@type string|nil a mapping run, set by the mappings the tests make
  local ran

  local MODULES = { "images.viewport", "images.anchor", "images.convert", "images.terminal" }

  before_each(function()
    config.reset()
    registry.reset()
    vim.g.hover_disable = nil
    crops, drawn, ran = {}, {}, nil
    at = { screenrow = 1, screencol = 1 }

    root = vim.fs.normalize(vim.fn.tempname())
    vim.fn.mkdir(root, "p")
    fake_png(root .. "/pic.png")
    fake_png(root .. "/other.png")
    vim.fn.writefile(vim.fn["repeat"]({ "line" }, 200), root .. "/long.txt")

    saved_modules = {}
    for _, name in ipairs(MODULES) do
      saved_modules[name] = package.loaded[name] or false
    end
    package.loaded["images.viewport"] = viewport_stand_in()
    package.loaded["images.anchor"] = {
      draw = function(_, _, path)
        drawn[#drawn + 1] = vim.fs.basename(path)
      end,
      inset = function()
        return 0
      end,
      content_origin = function(w)
        local pos = vim.api.nvim_win_get_position(w)
        return pos[1] + 2, pos[2] + 2
      end,
    }
    package.loaded["images.terminal"] = { clear = function() end }
    package.loaded["images.convert"] = {
      crop = function(path, spec, out, _, on_done)
        local id = #crops + 1
        crops[id] = {
          path = path,
          spec = spec,
          finish = function(ok)
            if ok then
              fake_png(out)
            end
            on_done(ok and out or nil)
          end,
        }
      end,
    }
    real_can_zoom, media.can_zoom = media.can_zoom, function()
      return true
    end
    real_detect, provider.detect = provider.detect, function()
      return "images.nvim"
    end
    vim.fn.getmousepos = function()
      return at
    end

    prev =
      { columns = vim.o.columns, lines = vim.o.lines, isfname = vim.o.isfname, mouse = vim.o.mouse }
    vim.o.columns, vim.o.lines, vim.o.mouse = 210, 55, "a"
    vim.o.isfname = "@,48-57,/,.,-,_,+,,,#,$,%,~,=,:"
    win = vim.api.nvim_get_current_win()
    prev_buf = vim.api.nvim_win_get_buf(win)
    buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_buf_set_name(buf, root .. "/notes.md")
    vim.api.nvim_win_set_buf(win, buf)
  end)

  after_each(function()
    hover.hide()
    for _, lhs in ipairs({
      "<ScrollWheelUp>",
      "<ScrollWheelDown>",
      "<MiddleMouse>",
      "<2-MiddleMouse>",
    }) do
      pcall(vim.keymap.del, "n", lhs)
    end
    media.can_zoom, provider.detect = real_can_zoom, real_detect
    -- Removed, not restored: a real key would shadow the metatable of `vim.fn`.
    vim.fn.getmousepos = nil
    for name, module in pairs(saved_modules) do
      package.loaded[name] = module or nil
    end
    vim.cmd("stopinsert")
    pcall(vim.api.nvim_win_set_buf, win, prev_buf)
    pcall(vim.api.nvim_buf_delete, buf, { force = true })
    for name, value in pairs(prev) do
      vim.o[name] = value
    end
    vim.fn.delete(root, "rf")
    config.reset()
    registry.reset()
  end)

  ---@param name string
  local function show(name)
    local lines = { "see ./" .. name .. " here" }
    for i = 2, 300 do
      lines[i] = "line " .. i
    end
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.api.nvim_win_set_cursor(win, { 1, 6 })
    assert.is_true(hover.show({ force = true }))
    assert.is_truthy(float.win(), "no hover to test with")
  end

  --- Put the pointer on a content cell of the float, 1-based.
  local function point(row, col)
    local pos = vim.api.nvim_win_get_position(assert(float.win()))
    at = { screenrow = pos[1] + 1 + row, screencol = pos[2] + 1 + col }
  end
  local function point_away()
    at = { screenrow = 50, screencol = 200 }
    assert.is_false(float.contains(at.screenrow, at.screencol))
  end

  ---@param lhs string
  local function press(lhs)
    vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(lhs, true, false, true), "x", false)
  end
  --- Let what was scheduled run.
  local function settle()
    vim.wait(20, function()
      return false
    end, 5)
  end
  local function wheel(lhs, times)
    for _ = 1, times or 1 do
      press(lhs)
    end
    settle()
  end
  ---@param n integer
  local function finish(n, ok)
    crops[n].finish(ok ~= false)
    settle()
  end
  ---@param spec string
  local function rect_of(spec)
    local w, h, x, y = spec:match("^(%d+)x(%d+)%+(%d+)%+(%d+)$")
    return { w = tonumber(w), h = tonumber(h), x = tonumber(x), y = tonumber(y) }
  end
  local function desc(lhs)
    return vim.fn.maparg(lhs, "n", false, true).desc
  end
  local function last_drawn()
    return drawn[#drawn]
  end

  local IN, OUT, MIDDLE = "<ScrollWheelUp>", "<ScrollWheelDown>", "<MiddleMouse>"

  it("zooms in around the point under the pointer", function()
    show("pic.png")
    local cols, rows = float.size()
    point(3, 5)
    wheel(IN)
    assert.equals(1, #crops, "a turn of the wheel cut nothing")
    local rect = rect_of(crops[1].spec)
    assert.same({ 800, 533 }, { rect.w, rect.h })
    -- The picture point that was under the cell is still under it, within a pixel of rounding.
    local fx, fy = (5 - 0.5) / cols, (3 - 0.5) / rows
    assert.is_true(
      math.abs(rect.x + fx * rect.w - fx * WIDTH) <= 2,
      "moved sideways: " .. crops[1].spec
    )
    assert.is_true(
      math.abs(rect.y + fy * rect.h - fy * HEIGHT) <= 2,
      "moved up or down: " .. crops[1].spec
    )
  end)

  it("draws one view at a time, and only the last of a fast turn", function()
    show("pic.png")
    point(5, 20)
    wheel(IN)
    assert.equals(1, #crops)
    wheel(IN, 4)
    assert.equals(1, #crops, "a second crop was started beside the first")
    finish(1)
    assert.equals(2, #crops, "what was turned meanwhile was lost")
    assert.equals(math.floor(WIDTH / 1.5 ^ 5), rect_of(crops[2].spec).w)
    finish(2)
    assert.equals(2, #crops)
  end)

  it("takes keys typed in one go as one step", function()
    show("pic.png")
    point(5, 20)
    press(IN .. IN .. IN)
    settle()
    assert.equals(1, #crops)
    assert.equals(math.floor(WIDTH / 1.5 ^ 3), rect_of(crops[1].spec).w)
  end)

  it("keeps the view on screen while the next is made", function()
    config.setup({ placeholder_grace_ms = 1 })
    show("pic.png")
    point(5, 20)
    wheel(IN)
    finish(1)
    local before = #drawn
    assert.are_not.equal("pic.png", last_drawn())
    wheel(IN)
    vim.wait(60, function()
      return #drawn > before
    end, 5)
    assert.equals(before, #drawn, "the whole picture flashed between two steps")
    finish(2)
    assert.equals(before + 1, #drawn)
  end)

  it("ends at the whole picture on the way out, and stays there", function()
    show("pic.png")
    point(5, 20)
    wheel(OUT)
    assert.equals(1, #drawn, "zoomed out of the whole picture")
    wheel(IN, 2)
    finish(1)
    if crops[2] then
      finish(2)
    end
    wheel(OUT, 9)
    assert.equals("pic.png", last_drawn())
    assert.is_false(hover.nav(1, 0), "still counted as zoomed")
    assert.equals("", vim.fn.maparg("h", "n"), "the pan keys are still taken")
  end)

  it("stops where the picture has no more detail", function()
    show("pic.png")
    point(5, 20)
    press(IN:rep(40))
    settle()
    local rect = rect_of(crops[1].spec)
    assert.is_true(rect.h >= 32 and rect.h < 48, "ended at " .. crops[1].spec)
    finish(1)
    wheel(IN)
    assert.equals(1, #crops)
  end)

  it("goes back to the view on screen when a crop fails", function()
    show("pic.png")
    point(5, 20)
    wheel(IN)
    finish(1, false)
    assert.is_false(hover.nav(1, 0), "counts as zoomed, with the whole picture on screen")
    wheel(IN)
    assert.equals(2, #crops, "a failure ended the zoom for good")
    assert.equals(crops[1].spec, crops[2].spec)
  end)

  it("moves the view with the held button, cell for cell", function()
    show("pic.png")
    local cols, rows = float.size()
    point(8, 30)
    press(IN .. IN .. IN)
    settle()
    finish(1)
    local before = rect_of(crops[1].spec)

    press(MIDDLE)
    point(6, 20)
    press("<MiddleDrag>")
    settle()
    assert.equals(2, #crops, "the drag moved nothing")
    -- The pointer goes on while that one is made; letting go still gets the last place.
    point(5, 18)
    press("<MiddleDrag>")
    point(4, 15)
    press("<MiddleRelease>")
    settle()
    assert.equals(2, #crops, "the drag queued up crops")
    finish(2)
    assert.equals(3, #crops, "the last place was not drawn")
    local after = rect_of(crops[3].spec)
    assert.same({ before.w, before.h }, { after.w, after.h })
    assert.is_true(math.abs(after.x - before.x - 15 * before.w / cols) <= 2, crops[3].spec)
    assert.is_true(math.abs(after.y - before.y - 4 * before.h / rows) <= 2, crops[3].spec)

    -- Let go is let go.
    finish(3)
    point(9, 40)
    press("<MiddleDrag>")
    settle()
    assert.equals(3, #crops)
  end)

  it("goes on dragging outside the float, once it was taken inside", function()
    show("pic.png")
    point(8, 30)
    press(IN .. IN .. IN)
    settle()
    finish(1)
    press(MIDDLE)
    point_away()
    press("<MiddleDrag>")
    settle()
    assert.equals(2, #crops)
    assert.same({ 0, 0 }, { rect_of(crops[2].spec).x, rect_of(crops[2].spec).y })
  end)

  it("goes on from the new view when the wheel turns during a drag", function()
    show("pic.png")
    point(8, 30)
    press(IN .. IN .. IN)
    settle()
    finish(1)
    press(MIDDLE)
    press(IN)
    settle()
    finish(2)
    local zoomed = rect_of(crops[2].spec)
    press("<MiddleDrag>")
    settle()
    assert.equals(2, #crops, "the drag took the wheel's step back")
    point(8, 31)
    press("<MiddleDrag>")
    settle()
    assert.equals(zoomed.w, rect_of(crops[3].spec).w)
  end)

  it("pastes nothing inside the float, however often it is clicked", function()
    show("pic.png")
    vim.fn.setreg('"', "PASTED")
    pcall(vim.fn.setreg, "*", "PASTED")
    local before = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    point(3, 5)
    for _, count in ipairs({ "", "2-", "3-", "4-" }) do
      for _, key in ipairs({ "Mouse", "Drag", "Release" }) do
        press("<" .. count .. "Middle" .. key .. ">")
      end
    end
    settle()
    assert.same(before, vim.api.nvim_buf_get_lines(buf, 0, -1, false))
    assert.is_truthy(float.win())
    assert.equals(0, #crops, "moved a picture that is whole on screen")
  end)

  it("scrolls the window as before when the pointer is beside the float", function()
    show("pic.png")
    point_away()
    press(OUT)
    settle()
    assert.is_true(vim.fn.line("w0", win) > 1, "the wheel was swallowed")
    assert.equals(0, #crops)
  end)

  it("hands a key aimed elsewhere to the reader's own mapping, and takes it again", function()
    vim.keymap.set("n", OUT, function()
      ran = "global"
      return ""
    end, { expr = true, desc = "own wheel" })
    vim.keymap.set("n", MIDDLE, function()
      ran = "buffer"
    end, { buffer = buf, desc = "own button" })
    show("pic.png")
    point_away()
    press(OUT)
    assert.equals("global", ran)
    settle()
    assert.equals("hover: zoom out where the pointer is", desc(OUT))
    press(MIDDLE)
    assert.equals("buffer", ran)
    settle()
    assert.equals("hover: take hold of the picture", desc(MIDDLE))

    ran = nil
    point(3, 5)
    press(OUT .. MIDDLE)
    settle()
    assert.is_nil(ran, "a key aimed at the float reached the mapping below")

    hover.hide()
    assert.equals("own wheel", desc(OUT))
    assert.equals("own button", desc(MIDDLE))
    pcall(vim.keymap.del, "n", MIDDLE, { buffer = buf })
    assert.equals("", vim.fn.maparg(MIDDLE, "n"), "a global mapping was left behind")
  end)

  it("does not take a key again when the hover closed meanwhile", function()
    vim.keymap.set("n", OUT, function()
      hover.hide()
    end, { desc = "own wheel" })
    show("pic.png")
    point_away()
    press(OUT)
    settle()
    assert.equals("own wheel", desc(OUT))
    assert.is_false(keys.is_borrowing())
  end)

  describe("gives every key back when the hover goes", function()
    local LHS = {
      IN,
      OUT,
      MIDDLE,
      "<MiddleDrag>",
      "<MiddleRelease>",
      "<2-MiddleMouse>",
      "<4-MiddleRelease>",
    }
    local WAYS = {
      hide = function()
        hover.hide()
      end,
      ["a dismiss key"] = function()
        press("q")
      end,
      ["a cursor move"] = function()
        vim.api.nvim_win_set_cursor(win, { 3, 0 })
        vim.api.nvim_exec_autocmds("CursorMoved", {})
      end,
      ["insert mode"] = function()
        vim.api.nvim_exec_autocmds("InsertEnter", {})
      end,
      ["leaving the buffer"] = function()
        vim.cmd("noautocmd new")
        vim.cmd("wincmd p")
        vim.cmd("wincmd p")
        vim.cmd("close!")
      end,
      ["a text hover in its place"] = function()
        show("long.txt")
      end,
      ["the global switch"] = function()
        hover.set_mode("off", { silent = true })
      end,
      ["a wheel during a crop, then hide"] = function()
        point(3, 5)
        wheel(IN, 3)
        hover.hide()
        finish(1)
      end,
    }
    for name, close in pairs(WAYS) do
      it("by " .. name, function()
        vim.keymap.set("n", IN, "<C-y>", { desc = "own in", silent = true })
        vim.keymap.set("n", MIDDLE, "<Nop>", { buffer = buf, desc = "own button" })
        vim.keymap.set("n", "<2-MiddleMouse>", "<Nop>", { desc = "own double" })
        local before = {}
        for _, lhs in ipairs(LHS) do
          before[lhs] = vim.fn.maparg(lhs, "n", false, true)
        end
        show("pic.png")
        for _, lhs in ipairs(LHS) do
          assert.is_truthy((desc(lhs) or ""):find("^hover: "), lhs .. " was not taken")
        end
        close()
        settle()
        -- a hover that took its place holds the middle button for itself
        hover.hide()
        vim.api.nvim_set_current_win(win)
        for _, lhs in ipairs(LHS) do
          assert.same(before[lhs], vim.fn.maparg(lhs, "n", false, true), lhs)
        end
      end)
    end
  end)

  it("gives the key back when it was named in two spellings", function()
    vim.keymap.set("n", IN, "<C-y>", { desc = "own in" })
    config.setup({ zoom_keys = { wheel_into = { IN, "<scrollwheelup>" } } })
    show("pic.png")
    hover.hide()
    assert.equals("own in", desc(IN))
  end)

  it("lets a hover that went during a crop stay gone, and the next one alone", function()
    show("pic.png")
    point(3, 5)
    wheel(IN)
    press(IN)
    hover.hide()
    show("other.png")
    local before = #drawn
    finish(1)
    assert.is_truthy(float.win())
    assert.equals("other.png", last_drawn())
    assert.equals(before, #drawn, "the old hover's step drew the new one again")
    assert.equals(1, #crops, "the old hover's step was taken in the new one")
    hover.hide()
    settle()
    assert.is_nil(float.win())
  end)

  describe("leaves the mouse alone", function()
    -- not the press of the middle button: every hover holds it, so that it pastes nothing (middle_click_spec.lua)
    local function untouched()
      for _, lhs in ipairs({ IN, OUT, "<MiddleDrag>" }) do
        assert.equals("", vim.fn.maparg(lhs, "n"), lhs .. " was taken")
      end
    end

    it("over a text hover", function()
      show("long.txt")
      untouched()
    end)

    it("when the keys are false", function()
      config.setup({ zoom_keys = { wheel_into = false, wheel_out = false, drag = false } })
      show("pic.png")
      untouched()
      assert.are_not.equal("", vim.fn.maparg(">", "n"), "the zoom keys went with them")
    end)

    it("without images.viewport, or with an older one", function()
      package.loaded["images.viewport"].API = 1
      show("pic.png")
      untouched()
      hover.hide()
      package.loaded["images.viewport"] = { API = 2, ZOOM_STEP = 1.5, rect_for = function() end }
      show("pic.png")
      untouched()
    end)

    it("where the picture cannot be cut", function()
      media.can_zoom = function()
        return false
      end
      show("pic.png")
      untouched()
    end)
  end)

  it("raises nothing with an empty 'mouse'", function()
    vim.o.mouse = ""
    show("pic.png")
    at = { screenrow = 0, screencol = 0 }
    press(IN .. MIDDLE)
    settle()
    assert.equals(0, #crops)
  end)

  it("leaves a wheel that resizes to resizing", function()
    config.setup({ resize_keys = { wheel_larger = { IN } } })
    show("pic.png")
    assert.equals("hover: bigger, where the pointer is", desc(IN))
  end)

  it("drags with another button, and ignores a key that is none", function()
    config.setup({ zoom_keys = { drag = { "<M-LeftMouse>", "x" } } })
    show("pic.png")
    assert.equals("hover: move the picture", desc("<M-LeftDrag>"))
    assert.equals("", vim.fn.maparg("x", "n"))
    assert.equals("", vim.fn.maparg("<MiddleDrag>", "n"))
  end)

  it("zooms a PDF page by rendering the part again", function()
    vim.fn.writefile({ "%PDF-1.4" }, root .. "/doc.pdf")
    local asked = {}
    local real = package.loaded["pdfport"]
    package.loaded["pdfport"] = {
      can_render_page_crop = function()
        return true
      end,
      render_page = function(_, page, opts, on_done)
        asked[#asked + 1] = opts
        local out = ("%s/page-%d-%d.png"):format(root, page, #asked)
        fake_png(out)
        on_done(out)
      end,
    }
    local ok, err = pcall(function()
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "see ./doc.pdf here" })
      vim.api.nvim_win_set_cursor(win, { 1, 6 })
      assert.is_true(hover.show({ force = true }))
      assert.is_true(vim.wait(2000, function()
        return float.win() ~= nil and #drawn > 0
      end, 5))
      point(1, 1)
      wheel(IN)
      assert.equals(2, #asked, "the page was not rendered again")
      assert.is_true(asked[2].dpi > asked[1].dpi)
      -- Beside the corner that was pointed at, not around the middle.
      assert.is_true(asked[2].crop.x < 20 and asked[2].crop.y < 20, vim.inspect(asked[2].crop))
    end)
    package.loaded["pdfport"] = real
    assert.is_true(ok, tostring(err))
  end)

  it("gets the same answers from the real images.viewport", function()
    package.loaded["images.viewport"] = nil
    local ok, vp = pcall(require, "images.viewport")
    if not ok or (tonumber(vp.API) or 0) < 2 then
      print("n/a  images.nvim with images.viewport is not installed")
      return
    end
    local real_box = vp.image_box
    -- The box needs the live display settings of images.nvim; the arithmetic is what is compared.
    vp.image_box = viewport_stand_in().image_box
    local pass, err = pcall(function()
      show("pic.png")
      local cols, rows = float.size()
      point(3, 5)
      wheel(IN)
      local rect = rect_of(crops[1].spec)
      local fx, fy = (5 - 0.5) / cols, (3 - 0.5) / rows
      assert.same({ 800, 533 }, { rect.w, rect.h })
      assert.is_true(math.abs(rect.x + fx * rect.w - fx * WIDTH) <= 2)
      assert.is_true(math.abs(rect.y + fy * rect.h - fy * HEIGHT) <= 2)
    end)
    vp.image_box = real_box
    assert.is_true(pass, tostring(err))
  end)
end)
