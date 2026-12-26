# Lua API

Everything a plugin or a config can call. `:help hover-api` is the same list offline.

A function that acts on the float on screen returns `false` when there is nothing to act
on, so it is safe to bind unconditionally. Two return nothing: `hide`, and `copy`, which
answers through the `report` function it needs.

---

## Opening and closing

| Function | Does |
| --- | --- |
| `hover.setup(opts)` | Configure and return. Does **not** switch anything on |
| `hover.enable(opts)` | Configure *and* install the trigger, attach open buffers, apply the keymaps. Idempotent — its augroups are cleared and rebuilt on every call |
| `hover.show(opts)` | One hover at the cursor. `opts.force` opens every volume switch, but not the mode |
| `hover.hide()` | Close the float |
| `hover.open()` | As `:Hover open`. Returns whether it opened, plus a reason if not |
| `hover.copy(report)` | As `:Hover copy`; `report(ok, message)` is called once |
| `hover.ocr()` | As `:Hover ocr`. Returns whether it started, plus a message |
| `hover.focus()` | As `:Hover focus`. Returns whether the float was entered, plus why not |
| `hover.dismiss()` | Close it **and keep it away** while the cursor stays on this target |
| `hover.pin(on)` | Keep this float while the cursor goes elsewhere; omitted, it toggles |
| `hover.target_under_cursor(bufnr, opts)` | The target under the cursor, or `nil` |
| `hover.preview_target(target, cb, opts)` | For other plugins: what a path or an address stands for, as text (`Hover.Content`), without a float. Returns a `{ cancel }` handle; see below |

### `hover.preview_target(target, cb, opts)`

Asks the hover what a link target is, for a plugin that shows previews of its own (ui.nvim's slot
panel does). `target` is classified like a link in a document: a scheme or `www.` makes an address,
anything else a path (relative to the directory of `opts.source_path`, or the working directory).
`cb` receives a `Hover.Content` -- `lines`, and `filetype`, `title`, `highlight` where they apply --
**exactly once**, unless the returned handle's `cancel()` ran first (the request is not aborted, the
callback just never runs). For a local target it may run before the function returns; for a fetched
address it runs later, on the main loop.

- **A preview a plugin registered for the type wins**, as for the hover (markdown.nvim resolves
  `#heading` anchors this way). The answer is not kept in `hover.cache`.
- **Text only.** A picture, PDF, office document or video answers with a badge (what it is, how big),
  whatever its bytes look like; a network (UNC), device or pipe path (`\\server\share`,
  `\\.\pipe\name`) is not followed; lines never hold a newline; no browser is started and no PDF
  is downloaded.
- **An address is fetched only if you may:** `links.web` and `links.fetch` are on, or the caller passes `fetch = true`
  (its own consent, e.g. a keypress that asks for exactly this); `fetch = false` forces offline. A
  host named in `links.auth` gets its credential, and the last answer is kept, so asking again costs
  no second request.
- Other options: `max_lines`, `max_width` (default: the hover's own), `timeout_ms`, `line`/`line_end`
  (a text file starts there), `source_path` (the document the target is written in; a relative path
  is resolved against it, and a network path written in the target is refused unless it is on the
  computer of that document or of the working directory. On Windows `//host/x` is such a path; it is
  an `https:` address in the filetypes html, htmldjango, php, astro, vue, svelte, css, scss, sass,
  less, javascript, javascriptreact, typescript and typescriptreact, and everywhere on the other
  systems) and `bufnr` (that document's buffer, which a registered
  `#anchor` preview needs; found by `source_path` when that buffer is loaded).

`dismiss` rather than `hide` is what a key should call: under `CursorHold` the event fires
again after any keystroke followed by quiet, so `hide()` makes the float vanish and then
brings it straight back.

## Acting on the float on screen

| Function | Does |
| --- | --- |
| `hover.scroll(delta)` | Next/previous screenful of lines, or PDF page. Does not re-resolve the cursor — the hover keeps showing what it was showing |
| `hover.resize(delta)` | Multiply the box the previewer is given by 1.25 per step. A picture is drawn larger, a text preview shows more lines |
| `hover.zen(on)` | The same box, set to the editor's own size, and the float centred; omitted, it toggles. Returns `asked`, plus the reason where a refusal is worth naming. Pins by default — see [ZEN.md](FEATURES/ZEN.md) |
| `hover.zenned()` | Whether the hover on screen is full screen |
| `hover.zoom(delta)` | Magnify a *detail*: the box stays, the view narrows by 1.5 per step. Not an alias for `resize` |
| `hover.nav(dx, dy)` | Move the magnified view. `dx` is -1 left, 1 right; `dy` is -1 up, 1 down |
| `hover.next_position()` | Step to the next plugin answering for this place |
| `hover.set_border(name)` | Change the frame of the float already on screen |

`resize` and `zen` decline for a *position* preview, whose content came from another
plugin and cannot be asked again at a larger size. `zoom` declines when there is no
picture, or no detail left.

## Mode and switches

| Function | Does |
| --- | --- |
| `hover.mode()` | The mode in effect right now |
| `hover.set_mode(mode)` | `"auto"` \| `"manual"` \| `"off"`. Returns the mode, or `nil` plus a message |
| `hover.toggle(on)` | Off, or back to `"auto"` |
| `hover.set(name, on)` | Turn a single switch on, off, or over. The names are what `hover.switches.names()` returns |
| `hover.enabled(name)` | Whether one switch is in effect, implications included |
| `hover.set_auto(which)` | Which target types open by themselves |
| `hover.set_all(on)` | Every switch, every type and the mode at once, as `:Hover all` |
| `hover.status()` | `{ mode, switches, auto }` — for a statusline or a report. Each switch carries `enabled` (the chain folded in), `flag` (its own value) and `route` (the words to type at it) |
| `hover.why()` | Which gate declined at this cursor position |

`set_mode` keeps `vim.g.hover_disable` in step, so the runtime switch and the spec setting
are one setting rather than two that can disagree.

---

## The registry

A plugin registers *into* hover.nvim rather than hover.nvim reaching for it. Nothing about
this requires a plugin around it — `setup`'s `contribute` field takes the identical table.

```lua
require("hover.registry").register("your.nvim", {
  -- "what is under the cursor?" Return a raw target string, or nil.
  -- Tried in registration order, before the built-in bare-path source.
  sources = {
    function(bufnr, row, col)
      return find_target(bufnr, row, col)  -- , { kind = "yours" }
    end,
  },
  -- "how do I preview a target of this type?" Keyed by the type `classify`
  -- produced; returning nil declines and the built-in preview runs.
  previews = {
    anchor = function(target, opts, bufnr) return section_of(target, bufnr) end,
  },
  -- "is there anything to say about this place?" Asked only after every
  -- source declined, because a target is the more specific reading of the
  -- same place. Returns content -- there is nothing to classify -- now or
  -- later (see "An answer that comes later" below).
  positions = {
    function(bufnr, row, col)
      local note = something_about(bufnr, row)
      if not note then
        return nil       -- silence is the common answer, and must stay cheap
      end
      return { lines = { note }, title = "your.nvim" }
    end,
  },
})
```

Target types a preview can claim: `image`, `pdf`, `office`, `video`, `markdown`,
`file`, `directory`, `url`, `anchor`, `missing`, `git`.

### Several previews for one type

More than one plugin may register a preview for the same type — testing.nvim previews
its spec files and casedesk.nvim the logs of a case, and both register `file`. The
previews of a type form a **chain**: they are asked in registration order, the first that
answers wins, one that returns nil (or throws) hands the target to the next, and the
built-in preview answers when every one declined. So a preview should decline every
target that is not its own rather than render it.

To go ahead of a plugin that registered earlier — an override in your own config, say —
give the entry a priority (higher is asked first, default 0):

```lua
previews = {
  file = { fn = function(target, opts, bufnr) end, priority = 10 },
},
```

`registry.preview(target, opts, bufnr)` asks the chain the way the hover does;
`registry.preview_names(type)` lists who is in it, in order. `registry.preview_for(type)`
is kept for older callers: the one registered function, or with several a function that
asks the chain as it stood when it was called.

**Re-registering under the same name replaces that plugin's contribution**, so a `setup()`
that runs twice does not leave two copies firing on every hover; its previews keep their
place in the chain. A source that throws is
skipped and the next one still runs.

### When your answer is expensive

Both `sources` and `positions` accept a table entry instead of a bare function:

```lua
positions = {
  { fn = function(bufnr, row, col) end, on_request = true },
}
```

Such a contribution is asked **only for an explicit request** — `:Hover show`, or a key
bound to it — and never on the automatic trigger. The flag exists because how expensive
your answer is, is knowledge only you have: measured, a git start costs ~41 ms, a
`docker --version` 230 ms, `podman --version` 490 ms, the same whether they hit or miss.

It also does **not** count as "something that could answer" when the trigger decides
whether to install itself at all. A buffer whose only contribution is request-only gets no
`CursorHold` — one that woke, asked nobody and slept again would be pure cost.

### An answer that comes later

A position preview that has to wait — for a server, a process — need not block Neovim. It is
handed a fourth argument, returns a **pending** answer and calls that function with the real one:

```lua
positions = {
  { on_request = true, fn = function(bufnr, row, col, on_result)
    if not on_result then
      return answer_now(bufnr, row, col)   -- nobody can wait: block, or return nil
    end
    local job = start(bufnr, row, col, function(text)
      -- any context is fine, also a libuv callback
      on_result(text and { lines = { text }, title = "your.nvim" } or nil)
    end)
    return {
      pending = true,
      title = "your.nvim",
      lines = { "asking…" },               -- the placeholder; leave out for none
      cancel = function() job:kill() end,  -- nobody waits any more
    }
  end },
}
```

`fn(bufnr, row, col, on_result?)` returns one of:

| Return | Meaning |
| --- | --- |
| `nil` (or anything without a non-empty `lines`) | declined; the next contribution is asked |
| `{ lines = {…}, … }` | the answer, as ever; `on_result` is not used |
| `{ pending = true, lines?, title?, cancel?, quiet? }` | the answer comes through `on_result` |

- **`on_result(content|nil)`** — call it once; later calls are ignored. `nil`, or content without
  lines, is a decline after all, and the next contribution is asked. Calling it before returning
  (a cache hit) works, as long as the return value is still the pending table. It may be called from
  a fast event context; hover.nvim goes to the main loop itself. There is **no timeout**: a request
  that can hang is yours to end.
- **`lines`** of the pending table are shown after `placeholder_grace_ms` (default 250). With
  `quiet = true`, or without lines, nothing is shown until there is an answer.
- **`cancel`** — called at most once, and not after `on_result`: another request was made, the
  hover was hidden or waved away, its float was closed, or the pointer left. A cursor that moves on
  while nothing is on screen does not call it at once; the answer is then simply dropped.
- A **pinned** placeholder (`:Hover pin`) keeps its question running wherever the cursor or the
  pointer goes. If nobody answers after all, it closes and says `no answer here`. A new `:Hover show`
  ends that question, so its placeholder goes, also when the new one waits `quiet`.
- A reader inside the placeholder (`:Hover focus`) stays inside when the answer replaces it.
- A late answer is **shown only while the question still stands**: the same buffer in the same
  window, the line unchanged, and the cursor — for the `"mouse"` trigger the pointer, on the same
  word — still there. An answer to a question nobody asked for (the trigger's) is also dropped once
  the mode is no longer `auto`.

`<M-n>` / `:Hover next` waits the same way, keeping the answer on screen until the next one is
there; if nobody answers after all, it stays. A step keeps a pin the reader set, and a reader inside
the float (`:Hover focus`) stays inside.

**Compatibility.** An older hover.nvim passes no fourth argument, so `type(on_result) ==
"function"` is all a contribution needs to check; `require("hover.registry").async_positions` is
`true` where it can, for code that has to decide before it is asked. The same holds for a caller of
`registry.position_at(bufnr, row, col, opts)`: without `opts.on_result` contributions get no
function, and a pending answer counts as a decline (its `cancel` is called). With it, the pending
table is returned — `on_result` gets the answer unless its `cancel` ran first — and the third
return value is what to pass back as `opts.after` (ask on behind it) or `opts.ring` (ask all the
others, starting behind it).

### Three rules that follow from the shape

- **Sources win.** On a path inside a deprecated call, the file is what the reader pointed
  at. Positions are asked only after every source declined.
- **Nothing a position answers is cached.** A target has an identity to key a cache by and
  a position does not; what a position preview answers can depend on the whole buffer, so
  a stale entry would be a *wrong* answer rather than an old one. Freshness belongs to the
  plugin that registered it.
- **It is your job to be quiet.** The framework has no shape heuristic to apply here — it
  cannot know what your answer is about. `:Hover positions off` exists for when that
  judgement turns out wrong, and it is a blunt instrument: it silences every registered
  plugin at once.

`:checkhealth hover` lists every name that registered, with a count per kind and how many
of those entries are `on_request`. That line separates "it never registered" from "it
registered and declined", which look identical from the outside.

Why there are three kinds, why one of them can decline to be asked, and the bug that only
a live wiring could find: [FEATURES/CONTRIBUTIONS.md](FEATURES/CONTRIBUTIONS.md). Who
currently arrives through this door: [integrations.md](integrations.md).
