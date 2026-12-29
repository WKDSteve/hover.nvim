---@module 'hover.mouse_zoom'
---@brief The wheel zooms the picture under the pointer, the held wheel button moves it.
---@description
--- The mouse half of `hover.zoom` and `hover.nav`. It keeps no view of its own:
--- where the hover is stays the level and the centre in `Hover.Open`, which the
--- keys, the crop and the PDF render already read, and every rectangle comes
--- from images.nvim's `images.viewport` (`zoom_at`, `drag`). Without that
--- module there is no mouse zoom at all, and the wheel is left alone.
---
--- **A step costs a process** (~258 ms for a crop, see `hover.zoom`) and a wheel
--- sends ten of them in that time. So an event only moves the view, which is
--- arithmetic, and one view is drawn at a time: whatever the view has become
--- meanwhile is the next one, and the ones in between are never made.

local M = {}

local uv = vim.uv or vim.loop

---@class Hover.MouseZoom.Host What `hover` hands over: the open hover lives there.
---@field open fun(): Hover.Open|nil the hover whose float is on screen
---@field view fun(): string|nil, string|nil, Hover.Open|nil, Hover.Target|nil the file a zoom acts on, as `zoomable` answers
---@field is_page fun(open: Hover.Open, target: Hover.Target): boolean
---@field redraw fun(open: Hover.Open, target: Hover.Target, done: fun(ok: boolean)): integer the generation it runs under
---@field current fun(generation: integer): boolean

---@class Hover.MouseZoom.View
---@field level integer
---@field cx number|nil
---@field cy number|nil

---@class Hover.MouseZoom.Drag
---@field row integer Screen row the drag is measured from.
---@field col integer
---@field rect table The visible rectangle at that moment (`Images.Viewport.Rect`).
---@field box table The cells the picture covered then (`Images.Viewport.Box`).
---@field view Hover.MouseZoom.View What this drag last asked for; another view means something else moved it.

---@class Hover.MouseZoom.State
---@field open Hover.Open
---@field drag Hover.MouseZoom.Drag|nil
---@field shown Hover.MouseZoom.View|nil The last view that is known to have been drawn.
---@field running { since: integer, generation: integer|nil }|nil The view being drawn.
---@field dirty boolean The view has moved since.
---@field queued boolean
---@field px Hover.Preview.Dims|false|nil

---@type Hover.MouseZoom.State|nil
local _state = nil

---@type integer Milliseconds after which a view that never answered no longer holds the next one back.
local GIVE_UP_MS = 10000

---@internal
--- images.nvim's arithmetic, or nil when it cannot do what is needed here.
---@return table|nil viewport
---@return table|nil anchor
local function modules()
  local ok, vp = pcall(require, "images.viewport")
  local ok_anchor, anchor = pcall(require, "images.anchor")
  if not (ok and ok_anchor and type(vp) == "table" and type(anchor) == "table") then
    return nil, nil
  end
  if (tonumber(vp.API) or 0) < 2 or type(vp.ZOOM_STEP) ~= "number" then
    return nil, nil
  end
  for _, name in ipairs({ "rect_for", "zoom_at", "drag", "image_box", "fraction_at" }) do
    if type(vp[name]) ~= "function" then
      return nil, nil
    end
  end
  if type(anchor.content_origin) ~= "function" or type(anchor.inset) ~= "function" then
    return nil, nil
  end
  return vp, anchor
end

--- Whether the installed images.nvim can zoom at a point at all.
---@return boolean
function M.available()
  return modules() ~= nil
end

---@internal
--- The state of the hover on screen; another hover starts afresh.
---@param host Hover.MouseZoom.Host
---@return Hover.MouseZoom.State|nil
local function state_for(host)
  local open = host.open()
  if not open then
    _state = nil
    return nil
  end
  if not _state or _state.open ~= open then
    _state = { open = open, dirty = false, queued = false }
  end
  return _state
end

---@internal
--- The size the view is a part of: the picture's own pixels, or those of the plain page.
---@param st Hover.MouseZoom.State
---@param path string
---@param is_page boolean
---@return Hover.Preview.Dims|nil
local function source_size(st, path, is_page)
  local media = require("hover.preview.media")
  if is_page then
    return media.page_size(path, st.open.page or 1)
  end
  -- Asked once, a refusal included: for a format the header parser does not
  -- know, asking starts a program.
  if st.px == nil then
    st.px = st.open.zoom_px or media.pixel_size(path) or false
  end
  if st.px then
    st.open.zoom_px = st.px
    return st.px
  end
  return nil
end

---@internal
--- The level `steps` away, or the last one on the way there that exists.
---@param px Hover.Preview.Dims
---@param is_page boolean
---@param level integer
---@param steps integer
---@return integer
local function reachable(px, is_page, level, steps)
  if steps < 0 then
    return math.max(0, level + steps)
  end
  local media = require("hover.preview.media")
  for _ = 1, steps do
    local possible
    if is_page then
      possible = media.pdf_zoom_possible(level + 1)
    else
      possible = media.zoom_possible(px, level + 1)
    end
    if not possible then
      break
    end
    level = level + 1
  end
  return level
end

---@internal
--- The centre of `rect`, as the fractions `Hover.Open` keeps.
---@param px Hover.Preview.Dims
---@param rect table
---@return number cx
---@return number cy
local function centre(px, rect)
  return (rect.x + rect.w / 2) / px.width, (rect.y + rect.h / 2) / px.height
end

---@internal
--- The cells the picture showing `rect` covers, inside the float.
---@param vp table
---@param anchor table
---@param win integer
---@param rect table
---@return table box
local function picture_box(vp, anchor, win, rect)
  return vp.image_box(
    vim.api.nvim_win_get_width(win),
    vim.api.nvim_win_get_height(win),
    anchor.inset(),
    rect
  )
end

---@internal
---@param open Hover.Open
---@return Hover.MouseZoom.View
local function view_of(open)
  return { level = open.zoom or 0, cx = open.zoom_cx, cy = open.zoom_cy }
end

---@internal
---@param a Hover.MouseZoom.View
---@param b Hover.MouseZoom.View
---@return boolean
local function same(a, b)
  return a.level == b.level and a.cx == b.cx and a.cy == b.cy
end

---@internal
---@param open Hover.Open
---@param view Hover.MouseZoom.View
local function put(open, view)
  open.zoom, open.zoom_cx, open.zoom_cy = view.level, view.cx, view.cy
end

---@internal
---@param host Hover.MouseZoom.Host
---@param st Hover.MouseZoom.State
---@return boolean
local function drawing(host, st)
  local run = st.running
  return run ~= nil
    and (run.generation == nil or host.current(run.generation))
    and uv.now() - run.since < GIVE_UP_MS
end

---@type fun(host: Hover.MouseZoom.Host, st: Hover.MouseZoom.State)
local queue

---@internal
--- Draw the view as it is now, unless one is being drawn: its end comes back here.
---@param host Hover.MouseZoom.Host
---@param st Hover.MouseZoom.State
---@return nil
local function flush(host, st)
  -- The hover this was meant for may be gone, or another one in its place.
  if not st.dirty or st ~= _state or host.open() ~= st.open or drawing(host, st) then
    return
  end
  st.dirty = false
  local _, _, open, target = host.view()
  if not (open and target) then
    return
  end

  local view = view_of(open)
  ---@type { since: integer, generation: integer|nil }
  local this = { since = uv.now() }
  st.running = this
  this.generation = host.redraw(open, target, function(ok)
    if st.running == this then
      st.running = nil
    end
    if ok then
      st.shown = view
    elseif st.shown and same(view_of(open), view) then
      -- Nothing new came on screen, so the view is still the one before.
      put(open, st.shown)
    end
    queue(host, st)
  end)
end

queue = function(host, st)
  if st.queued or not st.dirty then
    return
  end
  st.queued = true
  -- On the next turn of the loop: Neovim takes the keys already typed first, so a burst arrives here as one.
  vim.schedule(function()
    st.queued = false
    flush(host, st)
  end)
end

---@class Hover.MouseZoom.Scene What an event is worked out against.
---@field st Hover.MouseZoom.State
---@field vp table
---@field anchor table
---@field win integer
---@field px Hover.Preview.Dims
---@field is_page boolean
---@field view Hover.MouseZoom.View
---@field rect table

---@internal
---@param host Hover.MouseZoom.Host
---@return Hover.MouseZoom.Scene|nil
local function scene_for(host)
  local st = state_for(host)
  local vp, anchor = modules()
  local win = require("hover.float").win()
  if not (st and vp and anchor and win) then
    return nil
  end
  local path, _, open, target = host.view()
  if not (path and open and target) then
    return nil
  end
  local is_page = host.is_page(open, target)
  local px = source_size(st, path, is_page)
  if not px then
    return nil
  end
  local view = view_of(open)
  if not st.dirty and not drawing(host, st) then
    st.shown = view
  end
  return {
    st = st,
    vp = vp,
    anchor = anchor,
    win = win,
    px = px,
    is_page = is_page,
    view = view,
    rect = vp.rect_for(px, view.level, view.cx or 0.5, view.cy or 0.5),
  }
end

---@internal
---@param host Hover.MouseZoom.Host
---@param scene Hover.MouseZoom.Scene
---@param view Hover.MouseZoom.View
local function move_to(host, scene, view)
  put(scene.st.open, view)
  scene.st.dirty = true
  queue(host, scene.st)
end

---@internal
--- Measure the drag from the view as it is, at a screen cell.
---@param scene Hover.MouseZoom.Scene
---@param row integer
---@param col integer
local function take_hold(scene, row, col)
  scene.st.drag = {
    row = row,
    col = col,
    rect = scene.rect,
    box = picture_box(scene.vp, scene.anchor, scene.win, scene.rect),
    view = scene.view,
  }
end

--- Zoom `steps` in (negative: out) around the picture point under a screen cell.
---@param host Hover.MouseZoom.Host
---@param steps integer
---@param row integer 1-based screen row, as `getmousepos()` reports it
---@param col integer
---@return boolean moved false at either end, and where the picture's size is not known
function M.wheel(host, steps, row, col)
  local scene = scene_for(host)
  if not scene then
    return false
  end
  local vp, px, was = scene.vp, scene.px, scene.view.level
  local level = reachable(px, scene.is_page, was, steps)
  if level == was then
    return false
  end
  ---@type Hover.MouseZoom.View
  local view = { level = level }
  -- At level 0 there is no centre: the whole picture is on screen (`hover.zoom`).
  if level > 0 then
    local row0, col0 = scene.anchor.content_origin(scene.win)
    local box = picture_box(vp, scene.anchor, scene.win, scene.rect)
    local fx, fy = vp.fraction_at(box, row - row0 + 1, col - col0 + 1)
    view.cx, view.cy = centre(px, vp.zoom_at(px, scene.rect, vp.ZOOM_STEP ^ (level - was), fx, fy))
  end
  move_to(host, scene, view)
  return true
end

--- Take hold of the picture at a screen cell.
---@param host Hover.MouseZoom.Host
---@param row integer
---@param col integer
---@return nil
function M.grab(host, row, col)
  M.let_go()
  local scene = scene_for(host)
  if scene then
    take_hold(scene, row, col)
  end
end

--- The pointer moved while the button is held: the picture follows it, cell for cell, measured from where it was
--- taken so that no rounding adds up.
---@param host Hover.MouseZoom.Host
---@param row integer
---@param col integer
---@return boolean held false when nothing is held
function M.drag(host, row, col)
  if not M.holding(host) then
    return false
  end
  local scene = scene_for(host)
  local drag = scene and scene.st.drag
  if not (scene and drag) then
    return true
  end
  if not same(drag.view, scene.view) then
    -- The wheel or a key moved the view since: go on from there.
    take_hold(scene, row, col)
    return true
  end
  local to = scene.vp.drag(scene.px, drag.rect, drag.box, col - drag.col, row - drag.row)
  if to.x ~= scene.rect.x or to.y ~= scene.rect.y then
    local cx, cy = centre(scene.px, to)
    drag.view = { level = scene.view.level, cx = cx, cy = cy }
    move_to(host, scene, drag.view)
  end
  return true
end

--- Whether the picture on screen is held.
---@param host Hover.MouseZoom.Host
---@return boolean
function M.holding(host)
  return _state ~= nil and _state.drag ~= nil and _state.open == host.open()
end

--- The button was let go. What the last move asked for is still drawn.
---@return nil
function M.let_go()
  if _state then
    _state.drag = nil
  end
end

return M
