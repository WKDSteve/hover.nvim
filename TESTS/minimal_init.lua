-- TESTS/minimal_init.lua -- puts this plugin and its dependencies on the runtimepath.
--
--   nvim -n -i NONE --headless -u TESTS/minimal_init.lua ...
--
-- It runs nothing itself. A dependency that cannot be found is FATAL (NEW-40): the message names
-- all the places that were searched and the process exits with code 1, so that a run which could
-- not load its dependency never looks green. Each dependency <name> is looked up in, in this order:
--   1. $<NAME>_DIR                  (lib.nvim -> $LIB_NVIM_DIR)
--   2. <repo>/.deps/<name>          (what CI checks out)
--   3. <repo>/../<name>             (a sibling checkout)
--   4. stdpath('data')/lazy/<name>  (what a plugin manager installed)
--   5. $REPOS_DIR/<name>            (the root of all checkouts, when the machine sets it)
--   6. <main checkout>/../<name>    (in a git worktree, the siblings of the checkout it was made from:
--                                    a worktree under .claude/worktrees has none beside it)
-- An override (1) that is set but wrong decides alone; it is never skipped.

local this = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p")
local root = vim.fs.dirname(vim.fs.dirname(vim.fs.normalize(this, { expand_env = false })))

local DEPS =
  { "testing.nvim", "lib.nvim", "ui.nvim", "filetree.nvim", "images.nvim", "fileops.nvim" }

-- Named above so the runner hands it to the child editors as $FILETREE_NVIM_DIR (`ci commit` runs in a worktree,
-- where it is no sibling), and so the cache keys the sheets on it. But it is neither required nor put on the
-- runtimepath: the test sheet hover.http-preview-beside-explorer adds it in its own child (TESTS/sheets/_helpers.lua
-- `add_deps`), which is a reported skip without it, and TESTS/dirtree_spec.lua adds it for its cases on the real tree
-- and takes it off again (it reads `vim.g.hover_sheets_filetree_nvim`, set below; pending without a checkout).
-- images.nvim is named for the same hand-over ($IMAGES_NVIM_DIR, for the test sheet hover.copy-zoom-crop); the zoom
-- specs put it on the runtimepath further down (`add_optional`), and a run without it skips them.
-- fileops.nvim likewise ($FILEOPS_NVIM_DIR): only the test sheet hover.fileops-on-hold adds it in its child.
---@type table<string, true>
local SHEETS_ONLY = { ["filetree.nvim"] = true, ["images.nvim"] = true, ["fileops.nvim"] = true }

---@type table<string, string>
local MARKERS = { ["lib.nvim"] = "lua/lib/nvim", ["testing.nvim"] = "lua/testing" }

---@param name string
---@return string
local function env_name(name)
  return (name:upper():gsub("[^%w]", "_")) .. "_DIR"
end

---@param dir string|nil
---@param marker string
---@return boolean
local function valid(dir, marker)
  return dir ~= nil and dir ~= "" and vim.fn.isdirectory(dir .. "/" .. marker) == 1
end

---The checkout this one is a worktree of (nil when it is not one): the parent of git's common dir. Asked once, and
---only when a dependency is not found in the places before it.
local main_checkout_cache
---@return string|nil
local function main_checkout()
  if main_checkout_cache == nil then
    main_checkout_cache = false
    local ok, res = pcall(function()
      return vim
        .system(
          { "git", "-C", root, "rev-parse", "--path-format=absolute", "--git-common-dir" },
          { text = true }
        )
        :wait(10000)
    end)
    local common = ok and res and res.code == 0 and vim.trim(res.stdout or "") or ""
    common = vim.fs.normalize(common, { expand_env = false })
    if common ~= "" and vim.fs.basename(common) == ".git" then
      local main = vim.fs.dirname(common)
      if main ~= root then
        main_checkout_cache = main
      end
    end
  end
  return main_checkout_cache or nil
end

local found, failures = {}, {}
for _, name in ipairs(DEPS) do
  local marker = MARKERS[name] or "lua"
  local override = vim.env[env_name(name)]
  local places = {
    { "$" .. env_name(name), override },
    { (".deps/%s"):format(name), root .. "/.deps/" .. name },
    { ("../%s"):format(name), vim.fs.dirname(root) .. "/" .. name },
    {
      ("stdpath('data')/lazy/%s"):format(name),
      vim.fs.normalize(vim.fn.stdpath("data"), { expand_env = false }) .. "/lazy/" .. name,
    },
  }
  local repos_dir = vim.env.REPOS_DIR
  local hit
  if override ~= nil and override ~= "" then
    if valid(override, marker) then
      hit = override
    end
  else
    for i = 2, #places do
      if valid(places[i][2], marker) then
        hit = places[i][2]
        break
      end
    end
  end
  -- 5. and 6. only when 2. to 4. found nothing: a worktree under .claude/worktrees has no siblings
  local repos_place = repos_dir ~= nil
      and repos_dir ~= ""
      and vim.fs.normalize(repos_dir) .. "/" .. name
    or nil
  if not hit and not (override ~= nil and override ~= "") then
    local main = main_checkout()
    places[#places + 1] = { ("$REPOS_DIR/%s"):format(name), repos_place }
    places[#places + 1] = {
      "beside the main checkout of this worktree",
      main and (vim.fs.dirname(main) .. "/" .. name) or "not a worktree",
    }
    if valid(repos_place, marker) then
      hit = repos_place
    elseif main and valid(vim.fs.dirname(main) .. "/" .. name, marker) then
      hit = vim.fs.dirname(main) .. "/" .. name
    end
  end
  if hit then
    found[name] = hit
  elseif not SHEETS_ONLY[name] then
    local lines = { ("error: dependency '%s' not found. Searched, in this order:"):format(name) }
    for i, p in ipairs(places) do
      lines[#lines + 1] = ("  %d. %s (%s)"):format(i, p[1], p[2] or "unset")
    end
    lines[#lines + 1] = ("Set $%s, or clone it to .deps/%s, or place it beside this repo."):format(
      env_name(name),
      name
    )
    failures[#failures + 1] = table.concat(lines, "\n")
  end
end

if #failures > 0 then
  io.stderr:write(table.concat(failures, "\n"), "\n")
  os.exit(1)
end

-- nothing of the machine reaches a spec from here on (the lookup above may use an installed dependency)
if vim.uv.fs_stat(root .. "/TESTS/isolate.lua") then
  -- a failing isolation must end the run: after an error in `-u` the editor would go on with the machine's data
  local ok, err = xpcall(function()
    dofile(root .. "/TESTS/isolate.lua")
  end, debug.traceback)
  if not ok then
    io.stderr:write("error: TESTS/isolate.lua failed: " .. tostring(err) .. "\n")
    os.exit(1)
  end
end

---A directory called `$NAME`: behind a backslash `runtimepath` takes it as written (not on Windows).
---@param dir string
---@return string
local function entry(dir)
  return vim.fn.has("win32") == 1 and dir or (dir:gsub("%$", "\\$"))
end

vim.opt.rtp:prepend(entry(root))
for _, name in ipairs(DEPS) do
  if not SHEETS_ONLY[name] then
    vim.opt.rtp:append(entry(found[name]))
  end
end
vim.g.hover_sheets_filetree_nvim = found["filetree.nvim"]
vim.g.hover_sheets_images_nvim = found["images.nvim"]
vim.g.hover_sheets_fileops_nvim = found["fileops.nvim"]

-- Carried over from scripts/minimal_init.lua (removed by the migration): what the suite needs
-- besides the runtimepath. Review each block; the diff of the removed file shows all of it.

--- images.nvim is *optional*, unlike the two above, and the difference is
--- deliberate: hover.nvim runs without it, and only the zoom specs need it --
--- only for the half that shells out to ImageMagick. Absent, those skip and
--- say so, the same stance images.nvim takes in its own `convert_spec`. A
--- missing optional dependency must not fail a run the way a missing harness
--- does (`NEW-40` is about the harness).
--- **The candidate list is built rather than written as a literal, and that is
--- not a style choice.** It was a literal whose first entry was
--- `vim.env[env_var]`, and with the variable unset that is a `nil` at index 1
--- -- a hole, which `ipairs` stops at immediately. The loop below ran **zero**
--- times, so neither the `.deps/` checkout nor the sibling was ever tried, and
--- images.nvim was found only by anyone who happened to have the environment
--- variable exported. `#t` reports 3 for `{ nil, "a", "b" }` while `ipairs`
--- yields nothing, which is why it reads as a three-element list.
---
--- `add_dep` above builds its list the careful way and always did. This one
--- did not, and the two were written the same afternoon.
---@param env_var string
---@param deps_name string
---@param marker string
local function add_optional(env_var, deps_name, marker)
  if pcall(require, marker) then
    return
  end
  local candidates = {}
  local env_val = vim.env[env_var]
  if env_val and env_val ~= "" then
    candidates[#candidates + 1] = env_val
  end
  candidates[#candidates + 1] = vim.fn.getcwd() .. "/.deps/" .. deps_name
  candidates[#candidates + 1] = vim.fs.dirname(vim.fn.getcwd()) .. "/" .. deps_name

  for _, dir in ipairs(candidates) do
    if dir and dir ~= "" and vim.fn.isdirectory(dir) == 1 then
      vim.opt.rtp:append(dir)
      if pcall(require, marker) then
        return
      end
    end
  end
end

-- ui.nvim is optional in the plugin itself (status_view.lua pcalls ui.kit
-- and hover.nvim falls back to a plain message without it), but
-- TESTS/status_view_spec.lua asserts the board actually opens, so the suite
-- cannot pass without it -- same treatment as lib.nvim above.
add_optional("IMAGES_NVIM_DIR", "images.nvim", "images.convert")

--- No first-run popup during a test run, and the reason is a red macOS leg
--- rather than tidiness.
---
--- `hover.setup()` calls `lib.nvim.deps.show_once("hover.nvim")`, which opens
--- a floating window listing the declared external tools that are missing --
--- deliberately through `vim.schedule`, so it lands on the *next* event-loop
--- tick rather than inline. A spec that calls `setup()` and then waits gets
--- that float inside its own wait, out of nowhere, and
--- `TESTS/status_view_spec.lua` read it as the dwell tooltip firing 1.8
--- seconds early.
---
--- Two things made it look like a macOS bug. It shows only where a declared
--- tool is actually missing, which is a property of the runner, not of the
--- code; and it is marked seen on disk
--- (`stdpath("cache")/lib.nvim/cache/lib.nvim.deps.first_run.json`), once per
--- cache directory, so only the *first* spec child in a whole run can see it
--- at all. Two spec files call `setup()` -- `registry_spec` and
--- `status_view_spec` -- and which one the old runner schedules first differs per
--- platform: `registry_spec` went first on Linux and Windows and quietly
--- absorbed the popup, `status_view_spec` went first on macOS and asserted
--- against it.
---
--- `vim.g.lib_nvim_deps_disable_first_run` is that popup's own documented
--- opt-out, and it is the right one here for a second reason: it declines
--- *without* marking anything seen. Running the suite therefore no longer
--- consumes the contributor's real first-run popup for hover.nvim in their
--- own Neovim, which it had been doing every time.
vim.g.lib_nvim_deps_disable_first_run = true

-- Swap and shada stay off for the whole suite, including the old runner's child
-- processes that reuse this file: stale swap files fail suites with E326.
vim.o.swapfile = false
vim.o.shadafile = "NONE"

return { root = root, deps = found }
