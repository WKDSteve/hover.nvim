---@module 'hover.bindings.keymaps'
---@brief The keys a hover borrows while it is on screen, and the one it may own.
---@description
--- Two unrelated jobs that both happen to be keymaps.
---
--- **Borrowed keys** (`borrow`/`release`) exist only for as long as one
--- float is up. They are global rather than buffer-local because the float
--- is `focusable = false`: it never receives a keystroke and can never hold
--- a mapping of its own, and a buffer-local mapping on the *document* would
--- leak into buffers with no hover open.
---
--- Restoring rather than deleting is not a nicety. `<C-Up>` and `q` are keys
--- a user may well have mapped, and a hover that takes one for a single
--- float has to give it back -- so what was there is captured with
--- `maparg(..., true)` before the mapping is set, and put back with
--- `mapset` after.
---
--- **Owned keys** (`setup`) are the user's own configuration, bound once and
--- kept. There is exactly one, `keymaps.show`, and it is `false` by default:
--- a plugin that other plugins depend on has no business claiming a key on
--- their behalf.
---
---@see hover.config

local M = {}

---@internal
--- Deferred back-reference. `hover` requires this module, so requiring it
--- back at file scope is a load-time cycle -- resolvable only by taking the
--- reference inside a function body, where the parent module is already in
--- `package.loaded`.
---@return table
local function hover()
  -- Bound first: `require` returns the module *and* the loader value, and
  -- returning the call directly would declare a one-value function that
  -- yields two (`ERR-64`).
  local mod = require("hover")
  return mod
end

---@type Hover.BoundKey[] Keys currently held for the float on screen.
local _held = {}

--- Normalize one configured key list. A bare string is a single key; `false`,
--- `nil` and the empty list are all "no key at all", which is how a user
--- turns one direction -- or the whole binding -- off.
---@param v string|string[]|false|nil
---@return string[]
function M.keylist(v)
  if type(v) == "string" then
    return { v }
  elseif type(v) == "table" then
    return v
  end
  return {}
end

---@internal
--- Hand one key back, with the mapping it displaced.
---@param k Hover.BoundKey
---@return nil
local function give_back(k)
  pcall(vim.keymap.del, "n", k.lhs)
  if k.saved then
    pcall(vim.fn.mapset, "n", false, k.saved)
  end
  if k.buf and vim.api.nvim_buf_is_valid(k.buf) then
    pcall(vim.keymap.del, "n", k.lhs, { buffer = k.buf })
    local saved = k.buf_saved
    if saved then
      -- `mapset` puts a buffer-local dict back into the *current* buffer, which by now may be another one.
      vim.api.nvim_buf_call(k.buf, function()
        pcall(vim.fn.mapset, "n", false, saved)
      end)
    end
  end
end

---@type integer Moves with every `release`: a key that stepped aside is taken again only within the same borrow.
local _borrow = 0

--- Hand back every key currently held, restoring whatever each displaced.
---@return nil
function M.release()
  _borrow = _borrow + 1
  local held = _held
  _held = {}
  -- Last taken first: one key under two spellings displaced our own mapping the second time.
  for i = #held, 1, -1 do
    give_back(held[i])
  end
end

---@internal
--- Take one key, remembering the mapping it displaced.
---@param seen table<string, boolean> keys already taken in this pass
---@param lhs any
---@param rhs fun()
---@param desc string
---@return nil
local function take(seen, lhs, rhs, desc)
  -- The same key listed twice -- both scroll directions, or a dismiss key
  -- that is also a scroll key -- would, on release, restore one of our own
  -- mappings as if it had been the user's, and then it would outlive the
  -- float forever.
  if type(lhs) ~= "string" or lhs == "" or seen[lhs] then
    return
  end
  seen[lhs] = true

  local raw = vim.fn.maparg(lhs, "n", false, true)
  -- A separate local, not an overwrite of `raw`: `maparg`'s dict form is
  -- typed as a table, and nilling that same variable is a type change rather
  -- than a narrowing (`LLS-30`).
  ---@type table|nil
  local saved = (type(raw) == "table" and raw.lhs ~= nil) and raw or nil

  -- A buffer-local mapping of the same key wins over any global one: `gO` is the outline in a Markdown, help or
  -- man buffer (set by Neovim's own ftplugin). Such a key is covered buffer-locally too, on this buffer only and
  -- for as long as the float is up -- moving to another buffer dismisses the hover, which releases it. `maparg`
  -- answers with the buffer-local mapping first, so the global one it hides is looked up by its raw lhs.
  local buf, buf_saved = nil, nil
  if saved and saved.buffer == 1 then
    buf, buf_saved = vim.api.nvim_get_current_buf(), saved
    saved = nil
    for _, m in ipairs(vim.api.nvim_get_keymap("n")) do
      -- `nvim_get_keymap` gives the same dict shape as `maparg(..., true)`, so it goes back through `mapset`
      if m.lhsraw == buf_saved.lhsraw then
        saved = m
        break
      end
    end
  end

  -- Inside an entered float (`:Hover focus`) the borrowed keys are the reader's again: they are global
  -- mappings, so without this `j`, `y` or `q` would keep acting on the hover instead of in the float.
  local function wrapped(...)
    if require("hover.float").is_focused() then
      local typed = vim.api.nvim_replace_termcodes(lhs, true, false, true)
      vim.api.nvim_feedkeys(typed, "n", false)
      return
    end
    return rhs(...)
  end

  local ok = pcall(vim.keymap.set, "n", lhs, wrapped, { desc = desc, nowait = true, silent = true })
  if not ok then
    return
  end
  if buf then
    local opts = { buffer = buf, desc = desc, nowait = true, silent = true }
    if not pcall(vim.keymap.set, "n", lhs, wrapped, opts) then
      buf, buf_saved = nil, nil
    end
  end
  _held[#_held + 1] = { lhs = lhs, saved = saved, buf = buf, buf_saved = buf_saved }
end

---@internal
--- Whether the mouse pointer is over the float on screen.
---
--- Asked only for the wheel, and only because a wheel *points*: `+` acts on
--- the one float there is, wherever the pointer happens to be, and a wheel
--- has to act on what it is aimed at or it is not a wheel.
---
--- `getmousepos()` is used for its coordinates and **not** for its `winid`:
--- the float is `focusable = false`, and a non-focusable float is invisible
--- to that field -- measured 2026-09-02, it names the window underneath. The
--- rectangle test lives in `hover.float`, which owns that geometry.
---@return boolean
local function pointer_over_float()
  local ok, pos = pcall(vim.fn.getmousepos)
  if not ok or type(pos) ~= "table" then
    return false
  end
  return require("hover.float").contains(pos.screenrow, pos.screencol)
end

---@internal
--- Let a mouse key that was not aimed at the float do what it does without this plugin: the key is handed back,
--- typed again, and taken once more when it has run. So whatever the reader mapped it to runs as they wrote it --
--- an expression, a buffer-local mapping, the built-in -- which calling a saved right-hand side would not give.
---@param lhs string
---@param rhs fun()
---@param desc string
---@return nil
local function step_aside(lhs, rhs, desc)
  for i = #_held, 1, -1 do
    if _held[i].lhs == lhs then
      give_back(table.remove(_held, i))
    end
  end
  local typed = vim.api.nvim_replace_termcodes(lhs, true, false, true)
  vim.api.nvim_feedkeys(typed, "im", false)
  local borrow = _borrow
  vim.schedule(function()
    if borrow == _borrow and require("hover.float").is_open() then
      take({}, lhs, rhs, desc)
    end
  end)
end

---@internal
--- Take a mouse key that acts on the float under the pointer and on nothing else.
---@param seen table<string, boolean>
---@param lhs any
---@param desc string
---@param act fun(row: integer, col: integer, over: boolean): boolean|nil what it does; `false` when it was not meant
---@return nil
local function take_aimed(seen, lhs, desc, act)
  local function rhs()
    local ok, pos = pcall(vim.fn.getmousepos)
    local row, col = 0, 0
    if ok and type(pos) == "table" then
      row, col = pos.screenrow, pos.screencol
    end
    if act(row, col, require("hover.float").contains(row, col)) == false then
      step_aside(lhs, rhs, desc)
    end
  end
  take(seen, lhs, rhs, desc)
end

---@internal
--- The press, drag and release keys of a mouse button, plain and as the 2nd to 4th of quick clicks: Neovim names
--- those differently, and unbound the second quick stroke would paste. Empty for a key that is no button press.
---@param lhs any
---@return { press: string, drag: string, release: string }[]
local function button_keys(lhs)
  local mods, button = tostring(lhs):match("^<([^>]-)(%w+)Mouse>$")
  if not button or not vim.tbl_contains({ "Left", "Middle", "Right", "X1", "X2" }, button) then
    return {}
  end
  local out = {}
  for _, count in ipairs(mods:match("%d") and { "" } or { "", "2-", "3-", "4-" }) do
    local base = "<" .. count .. mods .. button
    out[#out + 1] =
      { press = base .. "Mouse>", drag = base .. "Drag>", release = base .. "Release>" }
  end
  return out
end

--- Bind the keys the hover on screen borrows: the dismiss keys always, the
--- scroll keys only when there is something to scroll, `+` / `-` only when
--- there is a picture, and the resize wheel for anything at all.
---
--- The asymmetry is the point. Every hover can be waved away, so `q` and
--- `<Esc>` are bound for all of them -- including a picture, which has
--- nothing to scroll. Scrolling an image, or a file that already fits in the
--- float, is meaningless, so those keys are left alone entirely and keep
--- whatever they mean elsewhere.
---
--- **Navigating is the narrowest condition of them all, and the best argued.**
--- `nav_keys` are bound only while the hover is *zoomed in* -- not merely
--- drawn. They are motions, like `+` and `-`, but with one difference that
--- settles it: the thing `h` would otherwise do over a float is move the
--- cursor, and the dismissal hangs on `CursorMoved`, so the unbound key takes
--- the picture away. Nobody presses `h` at a magnified picture meaning that.
---
--- **Resize is bound on two different conditions, and the split is about
--- what a key costs.** `+` and `-` are real motions in normal mode; taking
--- them over a picture is worth it, taking them over every float that happens
--- to be up is not. So they stay on `content.canvas` -- what a drawn hover has
--- and a text one does not. The wheel costs nobody anything and applies to any
--- hover, and `:Hover resize` costs no key at all.
--- **Why the handlers arrive in a table.** This started with one condition
--- and one callback, grew a second, and the third is where a positional
--- argument stops being readable -- `borrow(c, f, g, h, true)` says nothing
--- about which of them pans. A fourth condition is one key here.
---@param content Hover.Content|nil
---@param handlers { next_answer?: fun(), has_answers?: boolean, scroll?: fun(delta: integer), resize?: fun(delta: integer), nav?: fun(dx: integer, dy: integer), zoom?: fun(delta: integer), zoomed?: boolean, zoomable?: boolean, mouse_zoom?: Hover.MouseZoomHandlers, zen?: fun(), transport?: fun(), transport_step?: fun(delta: integer), transport_seek?: fun(direction: integer), dir_browse?: boolean, dir_click?: fun(line0: integer), dir_expand?: fun(): boolean, git_fetch?: fun() }
---@return nil
function M.borrow(content, handlers)
  handlers = handlers or {}
  local rerender, resize = handlers.scroll, handlers.resize
  local nav, zoom = handlers.nav, handlers.zoom
  local next_answer = handlers.next_answer
  M.release()

  local cfg = require("hover.config").get()
  local seen = {}

  -- Dismiss first, so a key configured for both wins as a dismissal: the one
  -- that always works beats the one that only sometimes applies.
  for _, lhs in ipairs(M.keylist(cfg.dismiss_keys)) do
    take(seen, lhs, function()
      hover().dismiss()
    end, "hover: dismiss this hover")
  end

  -- Before the scroll keys, so a key configured for both opens rather than
  -- scrolls: opening is the action a reader means by pressing something, and
  -- scrolling has two keys of its own either way.
  for _, lhs in ipairs(M.keylist(cfg.open_keys)) do
    take(seen, lhs, function()
      local opened, reason = hover().open()
      -- Without a reason the opener has already said what went wrong.
      if not opened and reason then
        require("hover.notify").info(reason)
      end
    end, "hover: open what this hover is showing")
  end

  -- Copy, for every hover: there is always something on screen to take, and
  -- the float itself can never be entered to take it the ordinary way.
  local cp = type(cfg.copy_keys) == "table" and cfg.copy_keys or {}
  for _, lhs in ipairs(M.keylist(cp.copy)) do
    take(seen, lhs, function()
      hover().copy(function(ok, message)
        local notify = require("hover.notify");
        (ok and notify.info or notify.warn)(message)
      end)
    end, "hover: copy what this hover shows")
  end

  -- OCR of the picture on screen, for every hover: a hover with no picture
  -- answers with one line.
  local oc = type(cfg.ocr_keys) == "table" and cfg.ocr_keys or {}
  for _, lhs in ipairs(M.keylist(oc.ocr)) do
    take(seen, lhs, function()
      local ok, message = hover().ocr()
      local notify = require("hover.notify");
      (ok and notify.info or notify.warn)(message)
    end, "hover: read the text of the picture this hover shows")
  end

  -- Only while the hover says a commit is missing and its repository has a
  -- remote to ask.
  if handlers.git_fetch then
    local gk = type(cfg.git_keys) == "table" and cfg.git_keys or {}
    for _, lhs in ipairs(M.keylist(gk.fetch)) do
      take(seen, lhs, handlers.git_fetch, "hover: fetch the missing commit from its remote")
    end
  end

  -- Full screen, for *any* hover, and before the scroll keys so a key in both
  -- lists keeps the older meaning.
  --
  -- **The widest borrow condition here, and the argument is the same one the
  -- narrow ones make: what does the key cost.** `resize_keys.larger` is
  -- narrowed to a drawn hover because `+` is a real motion and taking it over
  -- every float is not worth it. `F` is find-character-backwards: pressed on
  -- its own it waits for a second character and completes nothing, so a
  -- reader loses no finished operation for as long as the float lasts -- the
  -- same trade `>` and `=` make. And a text preview is exactly where the room
  -- is worth the most: twenty lines becomes fifty.
  if handlers.zen then
    local zn = type(cfg.zen_keys) == "table" and cfg.zen_keys or {}
    for _, lhs in ipairs(M.keylist(zn.toggle)) do
      take(seen, lhs, function()
        handlers.zen()
      end, "hover: full screen, and back")
    end
  end

  -- Transport, before the scroll keys so a key configured for both keeps the
  -- older meaning -- and bound only for content that says it can play. The
  -- narrow condition is the same argument the others make: `<Space>` is `l`
  -- in normal mode, which is worth taking over a video and not worth taking
  -- over every float.
  if handlers.transport then
    local tk = type(cfg.transport_keys) == "table" and cfg.transport_keys or {}
    for _, lhs in ipairs(M.keylist(tk.toggle)) do
      take(seen, lhs, function()
        handlers.transport()
      end, "hover: play or pause this video")
    end
    if handlers.transport_step then
      for _, lhs in ipairs(M.keylist(tk.forward)) do
        take(seen, lhs, function()
          handlers.transport_step(1)
        end, "hover: one frame forward")
      end
      for _, lhs in ipairs(M.keylist(tk.back)) do
        take(seen, lhs, function()
          handlers.transport_step(-1)
        end, "hover: one frame back")
      end
    end
    if handlers.transport_seek then
      for _, lhs in ipairs(M.keylist(tk.seek_forward)) do
        take(seen, lhs, function()
          handlers.transport_seek(1)
        end, "hover: seek forward")
      end
      for _, lhs in ipairs(M.keylist(tk.seek_back)) do
        take(seen, lhs, function()
          handlers.transport_seek(-1)
        end, "hover: seek back")
      end
    end
  end

  local s = content and content.scroll
  -- Nothing below and nothing above: not scrollable in either direction.
  local at_start = s and (s.offset or 0) == 0 and (s.page or 1) == 1
  -- `rerender and` for the same reason `resize and` and `nav and` appear
  -- below: every handler is optional, and this was the one branch that did
  -- not say so. A caller handing over `resize` but no `scroll` for scrollable
  -- content would have bound a key that calls nil.
  if rerender and s and (s.more or not at_start) then
    local sk = type(cfg.scroll_keys) == "table" and cfg.scroll_keys or {}
    for _, lhs in ipairs(M.keylist(sk.down)) do
      take(seen, lhs, function()
        rerender(1)
      end, "hover: scroll preview down")
    end
    for _, lhs in ipairs(M.keylist(sk.up)) do
      take(seen, lhs, function()
        rerender(-1)
      end, "hover: scroll preview up")
    end
  end

  local rk = type(cfg.resize_keys) == "table" and cfg.resize_keys or {}

  -- After the scroll keys, so a key configured for both keeps the older
  -- meaning. A PDF page is the one content that has both, and paging is what
  -- its keys have always done.
  if resize and content and content.canvas then
    for _, lhs in ipairs(M.keylist(rk.larger)) do
      take(seen, lhs, function()
        resize(1)
      end, "hover: make the picture bigger")
    end
    for _, lhs in ipairs(M.keylist(rk.smaller)) do
      take(seen, lhs, function()
        resize(-1)
      end, "hover: make the picture smaller")
    end
  end

  -- The wheel, for *any* hover, gated on where it points. Silence when it
  -- points elsewhere is the correct answer rather than a missing one: the
  -- chord means nothing else while a float is up, and resizing a float the
  -- pointer is nowhere near would be the surprising half.
  if resize and content then
    for _, lhs in ipairs(M.keylist(rk.wheel_larger)) do
      take(seen, lhs, function()
        if pointer_over_float() then
          resize(1)
        end
      end, "hover: bigger, where the pointer is")
    end
    for _, lhs in ipairs(M.keylist(rk.wheel_smaller)) do
      take(seen, lhs, function()
        if pointer_over_float() then
          resize(-1)
        end
      end, "hover: smaller, where the pointer is")
    end
  end

  -- The zoom, on "this hover *can* be zoomed" rather than "is zoomed".
  --
  -- Wider than the navigation borrow below on purpose, and the difference is
  -- what the keys cost. `>` and `=` are operators rather than motions, so
  -- binding `out` and `reset` while nothing is zoomed costs a reader nothing
  -- and they simply decline. Binding them only *after* a successful zoom
  -- would make the pair appear and disappear under the reader's hands for no
  -- gain.
  --
  -- **After the resize keys, and that ordering is load-bearing now that both
  -- lists hold plain characters.** A key in both is taken once, for resize --
  -- and since every hover reaching here has a picture, an overlap is total
  -- rather than occasional. `-` is the one that invites it, being the obvious
  -- partner for a `_`; `hover.health` reports the clash rather than leaving a
  -- key that resizes where a zoom was asked for.
  if zoom and handlers.zoomable then
    local zk = type(cfg.zoom_keys) == "table" and cfg.zoom_keys or {}
    for _, spec in ipairs({
      { zk.into, 1, "in" },
      { zk.out, -1, "out" },
      -- `zoom` clamps at level 0, so any step past the current one lands on
      -- "the whole picture" exactly -- the same trick `:Hover zoom reset`
      -- uses, rather than a second entry point.
      { zk.reset, -math.huge, "back out entirely" },
    }) do
      local delta = spec[2]
      for _, lhs in ipairs(M.keylist(spec[1])) do
        take(seen, lhs, function()
          zoom(delta)
        end, "hover: zoom " .. spec[3])
      end
    end
  end

  -- The same zoom by mouse, where it points. Unlike the resize wheel these are keys that mean something everywhere
  -- else -- the plain wheel scrolls, the middle button pastes -- so what is not aimed at the float goes on to what
  -- it was meant for. After the resize wheel, so a key configured for both keeps the older meaning.
  local mouse = handlers.mouse_zoom
  if mouse then
    local zk = type(cfg.zoom_keys) == "table" and cfg.zoom_keys or {}
    for _, spec in ipairs({ { zk.wheel_into, 1, "in" }, { zk.wheel_out, -1, "out" } }) do
      for _, lhs in ipairs(M.keylist(spec[1])) do
        take_aimed(
          seen,
          lhs,
          "hover: zoom " .. spec[3] .. " where the pointer is",
          function(row, col, over)
            if not over then
              return false
            end
            mouse.wheel(spec[2], row, col)
          end
        )
      end
    end
    for _, lhs in ipairs(M.keylist(zk.drag)) do
      for _, key in ipairs(button_keys(lhs)) do
        take_aimed(seen, key.press, "hover: take hold of the picture", function(row, col, over)
          mouse.let_go()
          if not over then
            return false
          end
          mouse.grab(row, col)
        end)
        take_aimed(seen, key.drag, "hover: move the picture", function(row, col, over)
          return mouse.drag(row, col) or over
        end)
        take_aimed(seen, key.release, "hover: let go of the picture", function(row, col, over)
          local held = mouse.drag(row, col)
          mouse.let_go()
          return held or over
        end)
      end
    end
  end

  -- Only for a position hover, and only where a second contribution could
  -- exist. `has_answers` counts registrations rather than answers on purpose:
  -- finding out who *would* answer means calling all of them on every hover,
  -- which is the cost `on_request` exists to avoid. A key bound where nothing
  -- further answers costs one press and a message.
  if next_answer and handlers.has_answers then
    local pk = type(cfg.position_keys) == "table" and cfg.position_keys or {}
    for _, lhs in ipairs(M.keylist(pk.next)) do
      take(seen, lhs, function()
        next_answer()
      end, "hover: the next plugin with something to say here")
    end
  end

  -- On the narrowest conditions there are: only while the hover is actually
  -- magnified, or is a directory's mini filetree. Nothing to move towards
  -- otherwise, and unlike the chords above these are motions -- the one kind
  -- of key worth handing back the instant it stops earning its place.
  --
  -- **Two callers, one key list, and that is deliberate rather than an
  -- overload.** A directory hover is never zoomed and a zoomed hover is never
  -- a directory, so the conditions never both hold -- `hover.init` hands over
  -- `M.dir_nav` in the one case and `M.nav` in the other, and this module
  -- never has to know which. `h`/`l` read as "up a level" / "into the
  -- selected entry" there, the same left-right-is-a-level convention a
  -- ranger-style file manager already uses, rather than as panning.
  if nav and (handlers.zoomed or handlers.dir_browse) then
    local nk = type(cfg.nav_keys) == "table" and cfg.nav_keys or {}
    for _, spec in ipairs({
      { nk.left, -1, 0, "left" },
      { nk.right, 1, 0, "right" },
      { nk.up, 0, -1, "up" },
      { nk.down, 0, 1, "down" },
    }) do
      local dx, dy = spec[2], spec[3]
      for _, lhs in ipairs(M.keylist(spec[1])) do
        take(seen, lhs, function()
          nav(dx, dy)
        end, "hover: move the magnified view, or the directory selection, " .. spec[4])
      end
    end
  end

  -- The directory hover's click-to-open, on the same pointer-aimed rule the
  -- resize wheel uses -- except a click has a default meaning everywhere else
  -- in the editor (position the cursor, switch windows), and the wheel's Alt
  -- chord never did. Swallowing `<LeftMouse>` outright would freeze ordinary
  -- clicking anywhere on screen for as long as a directory hover is up, so a
  -- click that does not land on the float is replayed as a real left-button
  -- press through `nvim_input_mouse` -- the low-level event, not a fed key --
  -- so it drives Neovim's own click handling directly rather than re-entering
  -- this same mapping and recursing on it.
  --
  -- **Assumes the left button specifically**, whatever `dir_keys.click` is
  -- reconfigured to: there is exactly one "the click this key would otherwise
  -- perform" to fall back to, and the default -- the only button this is
  -- documented for -- is it.
  if handlers.dir_click and handlers.dir_browse then
    local dk = type(cfg.dir_keys) == "table" and cfg.dir_keys or {}
    for _, lhs in ipairs(M.keylist(dk.click)) do
      take(seen, lhs, function()
        local ok, pos = pcall(vim.fn.getmousepos)
        local line = ok
          and type(pos) == "table"
          and require("hover.float").contains(pos.screenrow, pos.screencol)
          and require("hover.float").line_at(pos.screenrow)
        if line then
          handlers.dir_click(line)
        elseif ok and type(pos) == "table" then
          vim.api.nvim_input_mouse("left", "press", "", 0, pos.screenrow - 1, pos.screencol - 1)
        end
      end, "hover: open the directory entry under the pointer")
    end
  end

  -- A folder of the mini filetree open in place. No key by default (`dir_keys.expand = {}`): the listing
  -- is flat unless the reader asks, and the handler is only handed over where the listing can do it.
  if handlers.dir_expand and handlers.dir_browse then
    local dk = type(cfg.dir_keys) == "table" and cfg.dir_keys or {}
    for _, lhs in ipairs(M.keylist(dk.expand)) do
      take(seen, lhs, function()
        handlers.dir_expand()
      end, "hover: show the selected folder open in place, or close it")
    end
  end

  -- For every hover, and last: a key configured for something else keeps that meaning.
  require("hover.bindings.middle_click").guard(seen)
end

local release_keys = M.release

--- Hand back every key currently held, the middle mouse button included.
---@return nil
function M.release()
  -- Taken last, so given back first.
  require("hover.bindings.middle_click").release()
  release_keys()
end

--- Whether any key is currently held. Read by `:checkhealth hover`, which
--- would otherwise have to guess.
---@return boolean
function M.is_borrowing()
  return #_held > 0
end

---@class Hover.OwnedKey
---@field raw string The key as Neovim stores it (`lhsraw`), which a later change of `mapleader` does not move.
---@field saved? table The global mapping it displaced, restored when the key is given up.

---@type table<string, Hover.OwnedKey> Keys `setup()` has bound; module-local, not global.
local _owned = {}

local SHOW_DESC = "Hover: show what is under the cursor"

---@internal
--- The global normal-mode mapping a test accepts. Not `maparg`: that answers with a buffer-local mapping of the
--- current buffer first, and an owned key is a global one.
---@param list table[] what `nvim_get_keymap("n")` returned
---@param accept fun(map: table): boolean
---@return table|nil
local function find_map(list, accept)
  for _, map in ipairs(list) do
    if accept(map) then
      return map
    end
  end
  return nil
end

---@internal
--- Bind one owned key, remembering the mapping it displaces.
---@param lhs string
---@return nil
local function own(lhs)
  local before = vim.api.nvim_get_keymap("n")
  local function rhs()
    -- `force`, because a key pressed on purpose is not the volume problem
    -- the switches exist to solve: it answers for a web link with the web
    -- switch off, and in `mode = "manual"`, which is the mode it is for.
    hover().show({ force = true })
  end
  if not pcall(vim.keymap.set, "n", lhs, rhs, { desc = SHOW_DESC }) then
    return
  end
  -- The mapping that is new, not the one that calls `rhs`: whoever wraps `vim.keymap.set` (runtime-analysis.nvim counts
  -- keys that way) binds a function of its own around it.
  local bound = find_map(vim.api.nvim_get_keymap("n"), function(map)
    return map.desc == SHOW_DESC
      and not find_map(before, function(old)
        return old.lhsraw == map.lhsraw and old.callback == map.callback
      end)
  end)
  if not bound then
    return
  end
  local raw = bound.lhsraw
  _owned[lhs] = {
    raw = raw,
    -- Never one of our own (the same key spelled twice, a reloaded module): it would outlive the configuration.
    saved = find_map(before, function(map)
      return map.lhsraw == raw and map.desc ~= SHOW_DESC
    end),
  }
end

---@internal
--- Give one owned key up and restore what it displaced, unless somebody else has mapped or deleted it since.
---@param lhs string
---@return nil
local function unown(lhs)
  local key = _owned[lhs]
  _owned[lhs] = nil
  local bound = find_map(vim.api.nvim_get_keymap("n"), function(map)
    return map.lhsraw == key.raw and map.desc == SHOW_DESC
  end)
  if bound and pcall(vim.keymap.del, "n", bound.lhs) and key.saved then
    pcall(vim.fn.mapset, "n", false, key.saved)
  end
end

--- Bind the keymaps the user configured this plugin to own.
---
--- Callable again: a key already bound is left as it is, one the configuration names now is bound, and one it no
--- longer names is handed back, with the mapping it had before. Every entry is individually disableable through
--- `keymaps.<name> = false` -- which is also the default, so a plugin that never asked for a key never gets one.
---@return nil
function M.setup()
  local keymaps = require("hover.config").get().keymaps
  if type(keymaps) ~= "table" then
    return
  end

  local wanted = {}
  for _, lhs in ipairs(M.keylist(keymaps.show)) do
    wanted[lhs] = true
  end
  local drop, add = {}, {}
  for lhs in pairs(_owned) do
    if not wanted[lhs] then
      drop[#drop + 1] = lhs
    end
  end
  for lhs in pairs(wanted) do
    if not _owned[lhs] then
      add[#add + 1] = lhs
    end
  end
  if #drop + #add == 0 then
    return
  end

  -- A float on screen holds keys of its own: one of them would be taken for the user's mapping and restored later.
  if M.is_borrowing() then
    hover().hide()
  end
  for _, lhs in ipairs(drop) do
    unown(lhs)
  end
  for _, lhs in ipairs(add) do
    own(lhs)
  end
end

--- Drop the owned keymaps, so a re-`setup()` binds them afresh. Paired with
--- `setup()` for a teardown-then-setup cycle (`PRIN-01`: the record is
--- module-local, never a global).
--- CDX: no caller anywhere in lua/ -- verify this is still wanted
--- as public API (e.g. for a host's reload cycle) before trimming it.
---@return nil
function M.teardown()
  for _, lhs in ipairs(vim.tbl_keys(_owned)) do
    unown(lhs)
  end
end

return M
