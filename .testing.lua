-- .testing.lua -- configuration of testing.nvim for this project.
-- Written by `testing migrate`; edit freely (it is never overwritten). Every key is optional; the
-- keys are documented in testing.nvim's docs/CONFIG.md. Loading this file executes it (same trust
-- as running the specs).
return {
  -- Lua module root of the project.
  plugin = "hover",
  -- How the spec files are run: "auto" = sniffed per file, "h" = on the project's own TESTS/harness.lua,
  -- "script" = a self-running script in its own process.
  dialect = "auto",
  -- Dependencies (directory names) put on the runtimepath: $<NAME>_DIR, .deps/<name>, ../<name>,
  -- stdpath('data')/lazy/<name>. images.nvim is optional and NOT listed: TESTS/minimal_init.lua adds
  -- it only when it finds one, so a runner without it skips the zoom crop check instead of failing.
  deps = { "lib.nvim", "ui.nvim" },
  -- "none" = all specs in one nvim, "file" = one nvim per spec file
  -- (nothing leaks from one file into the next).
  isolated = "file",
  -- A test sheet is one case that starts a child editor and, for two of them, sets up filetree.nvim in it: under
  -- load (a full run beside other sessions, 2026-11-15) hover.directory-expand and hover.http-preview-beside-explorer
  -- each ran into the default of 10 s per case once and were green when run again.
  timeouts = { case_ms = 30000 },
  -- "c" = child started from a -c command (v:vim_did_enter is 0, <cword> works),
  -- "l" = `nvim -l`.
  host = "c",
  -- Environment variables the specs read; a child editor inherits an allowlist only (never secrets).
  -- FILETREE_NVIM_DIR: how filetree.nvim reaches the test sheet hover.http-preview-beside-explorer from the worktree
  -- of `ci commit`, where it is no sibling (TESTS/minimal_init.lua names it, the sheet adds it). IMAGES_NVIM_DIR: the
  -- same for images.nvim and the test sheet hover.copy-zoom-crop, FILEOPS_NVIM_DIR for fileops.nvim and the test sheet
  -- hover.fileops-on-hold; MEDIA_NVIM_DIR, OPEN_NVIM_DIR and PDFPORT_NVIM_DIR for the sheets that hand something to them.
  env_allow = {
    "MAGICK_*",
    "FILETREE_NVIM_DIR",
    "IMAGES_NVIM_DIR",
    "FILEOPS_NVIM_DIR",
    "MEDIA_NVIM_DIR",
    "OPEN_NVIM_DIR",
    "PDFPORT_NVIM_DIR",
  },
  -- The old runner let a case without assertions pass. Two cases in monitor_spec.lua
  -- ("parses a well-formed line ..." and "reports no screen index ...") return early when this
  -- Neovim build has no detectable platform, which is deliberate there, so they stay a warning.
  assertions = "warn",
  guards = {
    -- Measured clean over the whole suite (0 findings): these nets stay strict.
    fs = "error",
    scheduled_error = "error",
    prompt = "error",
    deprecation = "error",
    -- Every spec file runs in its own child (isolated = "file"), so what setup() leaves behind
    -- (HoverEnable / HoverPersist / HoverPlayback autocmds, :Hover, the lib.nvim toast autocmd,
    -- the ui.nvim :KitPreview command) dies with the file. Between the cases of one file it is
    -- intended (setup() is idempotent), and the syntax / dependency highlight groups a spec
    -- loads (css*, lua*, Kit*, ImagesBlock_*) are the runtime's. Measured: 130 warnings of that
    -- kind and nothing else, so the guard is off rather than allowlisted case by case.
    state = "off",
    -- Processes are watched; the ones below are the legitimate ones (see guard_allow).
    process_net = "error",
  },
  guard_allow = {
    spawn = {
      -- bare_git_spec.lua: "starts git when the request is explicit" runs real `git cat-file` / `git show`.
      "git",
      -- git_spec.lua: lib.nvim ends a git and what it started with it, on Windows
      "taskkill",
      -- zoom_spec.lua: the crop check cuts a generated picture with the real ImageMagick (only with images.nvim).
      "magick",
      -- hover.copy-real (`clipboard = "real"`): testing.sheet saves and restores the system clipboard with it
      "powershell",
      -- external_spec.lua: the argv handed to the player is asserted (the spec stubs vim.system, vlc is never needed).
      "vlc",
      -- sheets_spec.lua: every test sheet (TESTS/sheets/) runs in a child editor.
      "nvim",
    },
  },
  -- The runner counts which commands, keymaps and autocommands the specs exercise (docs/SURFACE.md of testing.nvim);
  -- `scripts/test.sh surface` compares that with surface.baseline.json (a regression gate, not a percentage).
  surface = { track = true },
  -- gated: a failed conformance check makes `scripts/test.sh conformance` exit 1 (docs/CONFORMANCE.md of testing.nvim)
  conformance = { gate = true },
  ci = {
    -- The GitHub workflow, generated: `testing init --workflow=public --force` writes .github/workflows/ci.yml from
    -- this (testing.nvim docs/WORKFLOW-CI.md); the step workflow-in-sync keeps the two together.
    workflow = {
      name = "hover.nvim",
      layout = "hosted",
      -- the steps that depend on the platform: the windows and macOS legs run only these
      platform = { "suite", "conformance" },
      -- `testing ci land`: a check branch ci/** runs the hosted legs, main moves to a commit only once it is green there
      land = { mac_later = true },
      -- more checkouts below .deps/, not on the runtimepath of the specs
      checkouts = {
        {
          repo = "WKDSteve/filetree.nvim",
          -- filetree.nvim publishes ci-verified since 2026-11-09 (its job publish-ci-verified).
          ref = "ci-verified",
          why = "only the test sheets load it: hover.http-preview-beside-explorer and hover.directory-expand (its own tree)",
        },
        {
          repo = "WKDSteve/fileops.nvim",
          ref = "ci-verified",
          why = "only the test sheet hover.fileops-on-hold loads it (on_hold beside hover on CursorHold)",
        },
      },
      publish = { why = "markdown.nvim and reposcope.nvim check out hover.nvim at ci-verified" },
    },
    steps = {
      ["workflow-in-sync"] = { preset = "workflow-in-sync" },
    },
  },
}
