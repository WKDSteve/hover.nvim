---@module 'hover.classify'
---@brief Decide what kind of thing a link target points at.
---@description
--- Pure classification: target string (+ the document it was found in) in,
--- a `Hover.Target` out. No I/O beyond one `uv.fs_stat` to tell "exists" from
--- "missing" (a name that is not there is asked about in its other readings
--- too), and no preview work — that is
--- `hover.preview`'s job.
---
--- Ordering matters: anchors and URLs are decided by *shape* before
--- anything touches the filesystem, so a `#heading` or an `https://` target
--- never produces a stat call.

local M = {}

local uv = vim.uv or vim.loop
local expand_path = require("lib.nvim.cross.fs.expand_path")

--- Extensions that get a picture-shaped preview. Kept in sync with
--- `markdown.handler.image`'s own notion of "this is an image" by intent;
--- deliberately a superset (an `.avif` hover is harmless even where the
--- opener would not special-case it).
local IMAGE_EXT = {
  png = true,
  jpg = true,
  jpeg = true,
  gif = true,
  webp = true,
  bmp = true,
  ico = true,
  avif = true,
  svg = true,
}

local MARKDOWN_EXT = { md = true, markdown = true, mdx = true }

---@internal
---@param path string
---@return string|nil
local function extension(path)
  local ext = path:match("%.([%w]+)$")
  return ext and ext:lower() or nil
end

---@internal
--- Resolve `target` against the directory of `source_path`. An absolute
--- target is returned normalized; a relative one is joined onto the
--- document's own directory, which is what a markdown link means — not the
--- editor's cwd, which is where a naive `fnamemodify(":p")` would put it.
---@param target string
---@param source_path string|nil
---@param as_written? boolean take the `$name` and `%name%` in it for letters of the name
---@return string path
---@return string|nil joined A relative one as it was put together, before `..` is resolved
---@return string|nil base
local function resolve_path(target, source_path, as_written)
  -- expand_path, not vim.fn.expand (SEC-34): `target` is a markdown link
  -- target parsed out of the document, not a Vim cmdline special.
  local expanded = as_written and target or expand_path(target)
  -- `vim.fs.normalize` would expand `$name` once more, the folder of the
  -- document included: a folder can be called `$id`.
  local literal = { expand_env = false }
  if expanded:match("^/") or expanded:match("^%a:[\\/]") or expanded:match("^[\\/][\\/]") then
    return vim.fs.normalize(expanded, literal)
  end
  local base = source_path and source_path ~= "" and vim.fs.dirname(source_path) or vim.fn.getcwd()
  -- Not `base .. "/" ..` when base ends in a separator (`/`, `C:/`): a leading
  -- `//` is what a network path looks like.
  local joined = (base:gsub("[\\/]+$", "")) .. "/" .. expanded
  return vim.fs.normalize(joined, literal), joined, base
end

local MODULE = "lib.nvim.fs.foreign_host"

---@type fun(path: string): string|nil
local lib_host

---@internal
--- What a lib.nvim without the module leaves: a path that is plainly on this
--- computer is, any other one is not looked at.
---@param path string
---@return string|nil
local function careful(path)
  local scheme = path:match("^(%a[%w+.-]*):")
  if scheme then
    return scheme:lower() == "file" and "" or nil
  end
  local rooted = path:find("^[/\\]") and path ~= "/"
  return rooted and not path:find("^/[^/\\?]") and "" or nil
end

---@internal
--- The other computer `path` is on; "" when it is not clear which one.
---@param path string
---@return string|nil
local function host_of(path)
  if not lib_host then
    local ok, found = pcall(require, MODULE)
    lib_host = ok and type(found) == "function" and found or nil
    if not lib_host then
      lib_host = careful
      vim.schedule(function()
        require("hover.notify").warn(
          ("lib.nvim is too old, it has no %s: until it is updated, a hover looks at no path that may be on another computer"):format(
            MODULE
          )
        )
      end)
    end
  end
  return lib_host(path)
end

--- Whether `path` is a network (UNC) path: `\\server\share`, `//server/share`,
--- `\\?\UNC\...`. Touching one is a synchronous SMB connection -- up to
--- twenty seconds when the host is gone, and on Windows a place the account's
--- credentials are offered -- so a path *taken from a document* is not followed
--- there. A path the reader configured themselves (a pin) goes through `M.file`
--- and is not affected.
---
--- The rule is `lib.nvim.fs.foreign_host`: the text alone decides. The long forms of a *local* path (`\\?\C:\...`,
--- `\\?\Volume{GUID}\...`) are none, a device that can reach a server
--- (`\\.\GLOBALROOT\...`, a `..` behind the drive) and a pipe
--- (`\\.\pipe\name`, which blocks a reader until the other end writes) are.
---@param path string
---@return boolean
function M.is_network_path(path)
  if type(path) ~= "string" then
    return false
  end
  -- Only Windows takes any other text (`/??/UNC/...`, `file:`) to another
  -- computer; elsewhere it is an ordinary path.
  if vim.fn.has("win32") == 0 and not path:match("^[\\/][\\/]") then
    return false
  end
  -- `//` alone starts a comment: no computer, and nothing to look at either
  return path:match("^[\\/][\\/]+$") ~= nil or host_of(path) ~= nil
end

--- Whether `path`, as written in the document `source_path`, is on a computer
--- the reader does not work on already: neither that of the document nor that of
--- the working directory. A project on a share or under `//wsl.localhost` names
--- its own files.
---@param path string
---@param source_path string|nil
---@return boolean
function M.is_foreign(path, source_path)
  if not M.is_network_path(path) then
    return false
  end
  local host = host_of(path)
  -- one without a clear name is nobody's own
  if not host or host == "" then
    return true
  end
  return host ~= host_of(source_path or "") and host ~= host_of(vim.fn.getcwd())
end

--- Filetypes in which `//host/x` is an address without its scheme: a page, its
--- parts, and what is mostly the template of one. In php and the scripts `//`
--- starts a comment, too; a comment is no link, and a bare word under the cursor
--- is not looked up as an address (`hover.bare_path`).
local WEB_FILETYPES = {
  html = true,
  htmldjango = true,
  php = true,
  astro = true,
  vue = true,
  svelte = true,
  css = true,
  scss = true,
  sass = true,
  less = true,
  javascript = true,
  javascriptreact = true,
  typescript = true,
  typescriptreact = true,
}

--- Whether `path`, made of the folder `base` and a text from a document, is on
--- another computer than `base`: `../../..` can lead there, and so can a
--- separator at both ends of the seam. Only on Windows, where the system
--- resolves it that way.
---@param path string
---@param base string
---@return boolean
function M.leaves_computer(path, base)
  if vim.fn.has("win32") == 0 then
    return false
  end
  local host = host_of(path)
  return host ~= nil and (host == "" or host ~= host_of(base))
end

---@internal
--- Repair a URL written with Windows separators.
---
--- `http:\\example.com` is what a Windows keyboard produces when the habit
--- wins, and it is still perfectly clear what was meant. Normalizing it here
--- rather than in the preview means everything downstream — the split for
--- display, the `^https?://` test that decides fetchability — sees one shape
--- and not two.
---@param url string
---@return string
local function normalize_url(url)
  -- Only a *backslash* separator is repaired, and only when there is one:
  -- `mailto:someone@example.com` has no separator at all and must not grow a
  -- `//`, and a correctly written `http://` needs no help.
  local scheme, rest = url:match("^(%a[%w+.-]*):\\+(.*)$")
  if scheme then
    return scheme .. "://" .. rest
  end
  return url
end

---@internal
--- What `text` names as a path, read from the document at `source_path`.
---
--- A network path *written in the document* is not followed. A relative link
--- in a document that itself lives on a share resolves onto that share, and
--- the connection is already there: that is the reader's own place.
---@param text string The path part of the target.
---@param raw string The target as written, kept in `raw`.
---@param anchor string|nil
---@param source_path string|nil
---@param as_written? boolean see `resolve_path`
---@return Hover.Target
local function local_target(text, raw, anchor, source_path, as_written)
  -- A file that is there under the very name (`$username.tsx`, `%TEMP%.md`)
  -- is the one meant, whatever the name would expand to.
  if not as_written and expand_path(text) ~= text then
    local there = local_target(text, raw, anchor, source_path, true)
    if there.type ~= "missing" then
      return there
    end
  end
  local path, joined, base = resolve_path(text, source_path, as_written)
  if
    M.is_foreign(as_written and text or expand_path(text), source_path)
    or (joined and base and M.leaves_computer(joined, base))
  then
    return {
      type = "missing",
      raw = raw,
      path = path,
      anchor = anchor,
      reason = "network, device and pipe paths are not previewed",
      refused = true,
    }
  end
  return M.file(path, raw, anchor)
end

--- Classify a link target.
---@param target string Raw target as `link_scan` reported it.
---@param source_path string|nil Absolute path of the document the link lives in.
---@param filetype string|nil That document's filetype: on Windows it decides what `//host/x` is.
---@return Hover.Target
function M.classify(target, source_path, filetype)
  local raw = vim.trim(target or "")

  if raw == "" then
    return { type = "missing", raw = raw, reason = "empty target" }
  end

  -- In-page anchor: `#heading`. Decided on shape, before any filesystem call.
  if raw:sub(1, 1) == "#" then
    return { type = "anchor", raw = raw, anchor = raw:sub(2) }
  end

  -- A scheme means it is a URL, full stop -- including mailto: and friends,
  -- which get classified but not fetched (see preview/url.lua).
  if raw:match("^%a[%w+.-]*:") and not raw:match("^%a:[\\/]") then
    return { type = "url", raw = raw, url = normalize_url(raw) }
  end
  -- `//host/x`: on Windows the path of a file on another computer, unless the
  -- document is one where it is an address. Elsewhere always an address.
  if raw:match("^//") and (vim.fn.has("win32") == 0 or WEB_FILETYPES[filetype or ""]) then
    return { type = "url", raw = raw, url = "https:" .. raw }
  end
  -- `www.example.com` with the scheme left off: a host, written as a host,
  -- and never a relative path that happens to exist. Assumed https, which is
  -- what a browser's address bar would do with it too.
  if raw:match("^www%.[%w%-]") then
    return { type = "url", raw = raw, url = "https://" .. raw }
  end

  -- Local path, possibly with a trailing #anchor.
  local path_part, anchor = raw:match("^(.-)#(.*)$")
  path_part = path_part or raw
  if path_part == "" then
    path_part = raw
  end

  local found = local_target(path_part, raw, anchor, source_path)
  if found.type ~= "missing" or found.refused then
    return found
  end

  -- `#` is also a character of file names (`C#.md`, `notes #2.txt`): where the
  -- text before it names nothing, the name is read up to a later `#`, or whole.
  local from = #path_part + 2
  while anchor do
    local at = raw:find("#", from, true)
    local longer = local_target(
      at and raw:sub(1, at - 1) or raw,
      raw,
      at and raw:sub(at + 1) or nil,
      source_path
    )
    if longer.type ~= "missing" then
      return longer
    end
    if not at then
      break
    end
    from = at + 1
  end

  -- A markdown link writes a space as `%20`. What that gives is a name, never
  -- a variable to expand, and it passes the same network check as any other.
  local decoded = path_part:gsub("%%(%x%x)", function(hex)
    return string.char(tonumber(hex, 16))
  end)
  if decoded ~= path_part and not decoded:find("%c") then
    local named = local_target(decoded, raw, anchor, source_path, true)
    if named.type ~= "missing" then
      return named
    end
  end
  return found
end

--- What a file with this extension is, as a target type: `image`, `pdf`,
--- `markdown`, `office`, `video`, or plain `file`.
---
--- Public because "what *would* this have been" is a question with a second
--- asker: `hover.pins` asks it of a pinned file that has gone missing, to
--- decide whether the hover should say so on its own.
---@param ext string|nil Lowercased, without the dot.
---@return "image"|"pdf"|"markdown"|"office"|"video"|"file"
function M.kind_for_ext(ext)
  local kind = "file"
  if ext and IMAGE_EXT[ext] then
    kind = "image"
  elseif ext == "pdf" then
    kind = "pdf"
  elseif ext and MARKDOWN_EXT[ext] then
    kind = "markdown"
  elseif require("hover.formats").is_office(ext) then
    -- Its own type rather than "some binary file", because it is the one
    -- group with a second answer available: LibreOffice can turn it into a
    -- PDF, and a PDF is something this hover can actually show. Everything
    -- else that cannot be read as text is caught by the byte test in
    -- `preview.binary`, which needs no extension to be listed anywhere.
    kind = "office"
  elseif require("hover.formats").is_video(ext) then
    -- The same reasoning as `office`, one group over: it cannot be read as
    -- text, but it is not merely "some binary file" either — ffmpeg lifts a
    -- frame out of it, and a frame is a picture this hover already knows how
    -- to draw.
    kind = "video"
  end

  return kind
end

--- Classify an absolute filesystem path: what is there, by one stat call and
--- the extension.
---
--- The tail of `classify`, public because a caller that already *has* a path
--- must not send it back through the front: `classify` reads `//server/share`
--- as a protocol-relative URL, `www.x` as a host, and everything after a `#`
--- as an anchor -- all of which are wrong for a path the caller knows is one.
--- `hover.pins` is that caller.
---@param abs string An absolute, normalized path.
---@param raw string The target as written, kept in `raw`.
---@param anchor? string
---@return Hover.Target
function M.file(abs, raw, anchor)
  local stat = uv.fs_stat(abs)

  if not stat then
    return {
      type = "missing",
      raw = raw,
      path = abs,
      anchor = anchor,
      reason = "no such file",
    }
  end

  if stat.type == "directory" then
    return { type = "directory", raw = raw, path = abs, size = stat.size }
  end

  -- A FIFO, a device or a socket exists but is not something to read: opening
  -- a named pipe for a preview blocks the editor until someone writes to it.
  if stat.type ~= "file" then
    return {
      type = "missing",
      raw = raw,
      path = abs,
      anchor = anchor,
      reason = "not a regular file",
      refused = true,
    }
  end

  local ext = extension(abs)
  local kind = M.kind_for_ext(ext)

  return {
    type = kind,
    raw = raw,
    path = abs,
    anchor = anchor,
    size = stat.size,
    ext = ext,
  }
end

--- Whether `ext` is one this module considers an image.
---@param ext string|nil
---@return boolean
function M.is_image_ext(ext)
  return ext ~= nil and IMAGE_EXT[ext:lower()] == true
end

---@type string[] Every value `classify` can put in `Hover.Target.type`.
---
--- A list rather than a set, and sorted, because both consumers want an
--- order: `auto_hover`'s completion and the `:checkhealth` line that prints
--- which types open by themselves.
---
--- **It is a second copy of `Hover.Target`'s declared union, and that is the
--- one thing this repository keeps getting wrong** -- a hand-kept list beside
--- a source of truth has fallen behind five times here. So it is not left to
--- care: `TESTS/switches_spec.lua` reads the union out of `@types/init.lua`
--- and compares, the same way `docs_spec` already reads it to check the
--- vimdoc. The union cannot be read at runtime -- it is a LuaLS annotation,
--- not data -- so binding the copy with an assertion is the correct option.
M.TYPES = {
  "anchor",
  "directory",
  "file",
  "git",
  "image",
  "markdown",
  "missing",
  "office",
  "pdf",
  "url",
  "video",
}

return M
