---@module 'hover.bindings.autocmds'
---@brief What wakes the hover, and which buffers it wakes in.
---@description
--- **Why the plugin installs its own trigger.** While this framework lived
--- inside `lib.nvim`, the only thing that turned it on was markdown.nvim's
--- own `FileType` autocmd -- and that plugin is lazy-loaded on markdown
--- filetypes. Open a `.txt` in a fresh session and markdown.nvim never
--- loads, so nothing ever attached: the hover worked in other filetypes only
--- after some markdown file had been opened first, which reads as "it
--- randomly doesn't work". A feature that is explicitly not about markdown
--- cannot have its trigger gated on a markdown plugin loading.
---
--- **Two triggers, and the difference matters.** `CursorHold` follows
--- `'updatetime'` -- a global usually set for something else entirely -- and
--- fires after *any* keystroke followed by quiet, cursor movement or not.
--- That is also the root of why the dismissal has to suppress rather than
--- close: a float dismissed with `hide()` comes straight back while the
--- reader stands still. The `"cursor"` trigger is `CursorMoved` plus this
--- plugin's own debounce, so `delay_ms` means what it says and nothing fires
--- while the cursor does not move.
---
---@see hover.config
---@see hover.bindings.keymaps

local M = {}

local api = vim.api
local autocmd = require("lib.nvim.bindings.autocmd")

--- What `attach` installed for each buffer: its augroup, and the id of every
--- autocmd made through the wrapper -- what `forget` needs to take it all back.
---@type table<integer, { group: integer, ids: integer[], mouse?: boolean }>
local installed = {}

--- Buffers `attach` was asked for while nothing could answer in one, so a
--- switch turned on later reaches them (`M.retry`).
---@type table<integer, true>
local declined = {}

---@internal
--- Take back what `attach` installed for `bufnr`: every autocmd AND its record
--- (`autocmd.delete`), then the group, which is empty by then.
---
--- A wiped buffer takes its buffer-local autocmds with it, but not their
--- records in `lib.nvim.bindings.autocmd`, and not the group. Those are only
--- dropped by `delete(id)` or by asking for the same group again -- and the name
--- carries the buffer number, which is never asked for twice. Left alone, every
--- buffer that was ever attached leaves two records and an empty augroup behind
--- for the rest of the session.
---@param bufnr integer
---@return nil
local function forget(bufnr)
  local state = installed[bufnr]
  installed[bufnr] = nil
  if not state then
    return
  end
  for _, id in ipairs(state.ids) do
    pcall(autocmd.delete, id)
  end
  pcall(api.nvim_del_augroup_by_id, state.group)
end

---@internal
--- Deferred back-reference; see the note in `hover.bindings.keymaps`.
---@return table
local function hover()
  -- Bound first: `require` returns the module *and* the loader value, and
  -- returning the call directly would declare a one-value function that
  -- yields two (`ERR-64`).
  local mod = require("hover")
  return mod
end

---@internal
--- Whether a link hover finds by itself could open by itself in `bufnr`.
---
--- Two readings of its own, `hover.md_link` in a markdown buffer and
--- `hover.bare_url` in any. Both need `links`, and both are asked with the
--- type the target would have: a link nothing opens by itself is no reason to
--- wake. An address needs `links.web` as well, or a pin that covers it, which
--- then opens as the file it shows.
---@param bufnr integer|nil
---@return boolean
local function link_could_open(bufnr)
  local config = require("hover.config")
  if not config.links_enabled() then
    return false
  end
  if config.web_enabled() and config.auto_hover_for("url") then
    return true
  end
  if
    not (bufnr and require("hover.md_link").is_markdown(bufnr)) and not require("hover.pins").any()
  then
    return false
  end
  for _, name in ipairs(require("hover.classify").TYPES) do
    -- Neither is what link syntax leads to here: an address was asked about
    -- above, and a commit id is not written as a link.
    if name ~= "url" and name ~= "git" and config.auto_hover_for(name) then
      return true
    end
  end
  return false
end

--- Whether anything installed could actually produce a hover.
---
--- hover.nvim can be installed with none of its optional contributors, so a
--- user must not pay for autocmds that can never show anything. Four ways
--- to be useful, and at least one has to hold:
---
---  * a registered source (markdown.nvim's link scanner),
---  * bare-path detection or commit ids, which need nothing installed at all,
---  * a link hover reads itself, in a buffer where one could open by itself, or
---  * a registered position preview, with the `positions` switch on.
---
--- Previews are deliberately *not* checked. Every target type has a built-in
--- answer here -- a file gets its first lines, a directory its entries, an
--- image without any drawing provider still gets its dimensions and size
--- from `preview.media`'s metadata path. A missing images.nvim or pdfport
--- degrades a picture to a description; it never makes the hover useless.
---@param bufnr? integer the buffer asked about; without one, what holds in every buffer
---@return boolean
function M.anything_to_show(bufnr)
  local config = require("hover.config")
  if config.paths_enabled() or config.git_auto() or link_could_open(bufnr) then
    return true
  end
  local registry = require("hover.registry")
  if registry.has_sources() then
    return true
  end
  -- A position preview answers without a target, so a buffer where nothing
  -- else could is still worth waking for -- as long as the class is on.
  -- Missing this is how the whole kind would silently do nothing in exactly
  -- the configuration someone would build to try it out.
  return config.positions_enabled() and registry.has_positions()
end

--- Install the hover autocmds for `bufnr`.
---
--- The hover attaches on every filetype by default (a path is not a markdown
--- phenomenon), so the buffers that must be excluded are excluded here
--- rather than by pattern: a picker, a file tree, a terminal or a dashboard
--- has no document to hover in, and a float opening over one is always
--- wrong. A non-empty `'buftype'` catches all of them in one check, which a
--- filetype blocklist could never keep up with.
---@param bufnr integer
---@return nil
function M.attach(bufnr)
  local config = require("hover.config")
  if not config.is_enabled() then
    return
  end
  if not require("lib.nvim.safe_api").is_valid_buffer(bufnr) then
    return
  end
  if vim.bo[bufnr].buftype ~= "" then
    return
  end
  -- Nothing registered, bare paths off and no link to read: no autocmd at
  -- all, rather than one that wakes on every CursorHold to find there is
  -- nothing it can answer with.
  if not M.anything_to_show(bufnr) then
    declined[bufnr] = true
    return
  end
  declined[bufnr] = nil

  local group = autocmd.group("HoverBuf" .. bufnr, true)
  -- Asking for the group cleared it, records included, so a re-attach starts
  -- from nothing here too.
  local ids = {}
  installed[bufnr] = { group = group, ids = ids }

  -- `mode = "manual"` gets the hide autocmds below and no trigger: an
  -- explicit `show({ force = true })` still answers in full, and nothing
  -- opens a float on its own. That is the whole mode.
  if config.is_auto() then
    local triggers = config.get().trigger or { "CursorHold" }

    if vim.tbl_contains(triggers, "CursorHold") then
      ids[#ids + 1] = autocmd.create("CursorHold", function()
        hover().trigger()
      end, {
        group = group,
        buffer = bufnr,
        desc = "[hover.nvim] show the target under the cursor on CursorHold",
      })
    end

    if vim.tbl_contains(triggers, "cursor") then
      ids[#ids + 1] = autocmd.create("CursorMoved", function()
        hover().trigger()
      end, {
        group = group,
        buffer = bufnr,
        desc = "[hover.nvim] show the target under the cursor, debounced by delay_ms",
      })
    end

    if vim.tbl_contains(triggers, "mouse") then
      -- No autocmd: the pointer moves without the cursor. See `hover.pointer`.
      installed[bufnr].mouse = true
      require("hover.pointer").watch()
    end
  end

  ids[#ids + 1] = autocmd.create({ "BufLeave", "InsertEnter" }, function()
    -- Not `hide()`: leaving the buffer and entering insert are exactly the
    -- moments someone pinned a float *for*.
    hover().hide_unless_pinned()
  end, {
    group = group,
    buffer = bufnr,
    desc = "[hover.nvim] hide when leaving the buffer or entering insert",
  })

  -- The buffer going away is the moment to take everything back (see `forget`).
  -- Buffer-local, so it dies with the buffer like the others; its own record is
  -- among the ids it deletes.
  ids[#ids + 1] = autocmd.create("BufWipeout", function()
    forget(bufnr)
  end, {
    group = group,
    buffer = bufnr,
    desc = "[hover.nvim] forget this buffer's autocmds and their records when it is wiped",
  })
end

--- Switch the hover on globally: install the `FileType` autocmd that
--- attaches it to every matching buffer, and attach it to the buffers that
--- are already open.
---
--- Idempotent -- the augroup is cleared on each call, so calling it from two
--- plugins leaves one autocmd, not two. Already-open buffers are attached
--- directly, because `FileType` has long since fired for them and would
--- otherwise leave the very buffer the user is sitting in without a hover
--- until they reopen it.
---@return nil
function M.enable()
  local config = require("hover.config")
  if not config.is_enabled() then
    return
  end

  -- The trigger list may have changed: a buffer attached below asks for the pointer anew.
  require("hover.pointer").stop()
  local group = autocmd.group("HoverEnable", true)
  autocmd.create("FileType", function(ev)
    M.attach(ev.buf)
  end, {
    group = group,
    pattern = config.get().filetypes or "*",
    desc = "[hover.nvim] attach the path/link hover to this buffer",
  })

  for _, buf in ipairs(api.nvim_list_bufs()) do
    if api.nvim_buf_is_loaded(buf) then
      pcall(M.attach, buf)
    end
  end
end

--- Whether the pointer resting over `bufnr` asks for a hover.
---@param bufnr integer
---@return boolean
function M.watches_pointer(bufnr)
  return installed[bufnr] ~= nil and installed[bufnr].mouse == true
end

--- Ask again for the buffers that were declined because nothing could answer
--- in them. For a switch or an `auto_hover` type that was just turned on: without this `:Hover paths on`
--- said that paths hover, and in every buffer opened before it none did.
---@return nil
function M.retry()
  local waiting = vim.tbl_keys(declined)
  declined = {}
  for _, buf in ipairs(waiting) do
    M.attach(buf)
  end
end

--- Remove every autocmd this module installed, in every buffer -- with their
--- records and groups, not just the autocmds.
---
--- Needed by the mode switch: going from "auto" to "manual" has to take the
--- triggers away from buffers that already have them, and re-`enable()`
--- alone only re-registers -- `autocmd.group(..., true)` clears the group it
--- is given, and the per-buffer groups are not that one.
---@return nil
function M.detach_all()
  pcall(autocmd.group, "HoverEnable", true)
  require("hover.pointer").stop()
  declined = {}
  local tracked = vim.tbl_keys(installed)
  for _, buf in ipairs(tracked) do
    forget(buf)
  end
  -- A group this module instance did not install (a reloaded module lost its
  -- state, the autocmds stayed): clear it the old way, then drop it. Only where
  -- one exists -- asking for a name creates the group.
  for _, buf in ipairs(api.nvim_list_bufs()) do
    if pcall(api.nvim_get_autocmds, { group = "HoverBuf" .. buf }) then
      local ok, group = pcall(autocmd.group, "HoverBuf" .. buf, true)
      if ok then
        pcall(api.nvim_del_augroup_by_id, group)
      end
    end
  end
end

return M
