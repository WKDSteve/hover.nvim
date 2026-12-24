-- Hand check: `<CR>` on a video hover, pressed twice in a row faster than a player starts.
--   * never more than one player; after the second press none that hover started runs, and the still is back;
--   * the editor answers in between, also while the question for the monitor (a slow program here) is still open;
--   * the same with the player of the system instead of an mpv window (the nvim config's `use_mpv = false`): one player
--     for the two presses, the still back. That player is not hover's to stop, so it is not asked for.
-- The video is a real one of two seconds, made and read by ffmpeg through media.nvim. The players and `xdotool` are
-- recording stand-ins (`fakes`) that keep running until they are stopped; images.nvim is a stand-in that records what it
-- is asked to draw. No `feature`: media.nvim and ffmpeg are no dependency.
local SETUP = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("media.nvim")
dofile(vim.fn.getcwd() .. "/TESTS/sheets/_screen.lua")
_G.drawn = {}
package.loaded.images = { show = function() end }
package.loaded["images.anchor"] = { draw = function(_, _, path) _G.drawn[#_G.drawn + 1] = path end }
dofile(vim.fn.getcwd() .. "/TESTS/sheets/_bindings.lua")
_G.calls = function(name)
  return require("testing.fake_programs").read(vim.env.TESTING_FAKES, name)
end
---The still is on screen: a drawing in the float, nothing said about a player, <CR> hover's.
_G.still = function(draws)
  return _G.float() ~= nil and #_G.drawn >= draws and not _G.float_text():find("▶", 1, true)
    and not _G.float_text():find("extracting", 1, true)
end
_G.sandbox()
local made = vim.system({ "ffmpeg", "-loglevel", "error", "-f", "lavfi", "-i", "testsrc=size=160x90:rate=10:duration=2",
  "-pix_fmt", "yuv420p", _G.root .. "/clip.mp4" }):wait(20000)
assert(made.code == 0, made.stderr)
_G.open("notes.md", "see ./clip.mp4 here", "", "plain words")]]

local steps = {}
local function add(step)
  steps[#steps + 1] = step
end

---The hover of the video with its still, `_G.n` the drawings so far.
local function show(note)
  add({ keys = "1G05l" })
  add({ lua = "_G.drawn = {}" })
  add({ keys = ":Hover show<CR>", note = note })
  add({ wait = [[_G.still(1)]], timeout = 15000, note = "its still is drawn" })
end

-- ---------- an mpv window ----------
add({
  lua = SETUP,
  timeout = 30000,
  note = "hover as the nvim config sets it up, a video of two seconds",
})
add({
  lua = [[require("hover").setup({ video = { use_mpv = true } })]],
  note = "with the mpv window",
})
show("the video")
add({ keys = "<CR><CR>", note = "<CR> twice" })
add({ wait = [[_G.still(2)]], timeout = 10000, note = "the still is back" })
add({ steady = 2600 })
add({
  expect = [[_G.eq(#_G.calls("mpv"), 0)]],
  note = "no player was started for a press taken back",
})
add({ expect = [[_G.eq(#_G.floats(), 1)]] })

add({ keys = "<CR>", timeout = 1500, note = "<CR> once: back before the monitor is known" })
add({ wait = [[_G.float_text():find("playing in an mpv window", 1, true) ~= nil]] })
add({
  keys = ":let g:typed = 1<CR>",
  timeout = 1500,
  note = "a command while the monitor is still asked for",
})
add({
  expect = [[vim.g.typed == 1 and #_G.calls("mpv") == 0]],
  timeout = 1500,
  note = "ran before the player was there",
})
add({ wait = [[#_G.calls("mpv") == 1]], timeout = 10000, note = "then one player" })
add({
  expect = [[_G.eq(vim.fs.basename(_G.calls("mpv")[1].argv[#_G.calls("mpv")[1].argv]), "clip.mp4")]],
  note = "for the video",
})
add({ expect = [[_G.eq(require("media.core.player").live_count(), 1)]] })
add({ lua = "_G.drawn = {}" })
add({ keys = "<CR>", note = "<CR> again" })
add({ wait = [[_G.still(1)]], timeout = 10000, note = "the still is back" })
add({
  expect = [[_G.eq(require("media.core.player").live_count(), 0)]],
  note = "the player is stopped",
})

add({ keys = "<CR><CR><CR>", note = "three presses: playing" })
add({ wait = [[#_G.calls("mpv") == 2]], timeout = 10000, note = "one more player" })
add({ steady = 2600 })
add({
  expect = [[_G.eq(#_G.calls("mpv"), 2) and _G.eq(require("media.core.player").live_count(), 1)]],
  note = "and only one",
})
add({ keys = "3G", note = "the cursor moves away" })
add({ wait = [[_G.float() == nil]], note = "the hover goes" })
add({ wait = [[require("media.core.player").live_count() == 0]], note = "and the player with it" })

-- ---------- the player of the system ----------
add({ restart = true, note = "a new editor: the config's own choice, the player of the system" })
add({ lua = SETUP, timeout = 30000 })
show("the video")
add({ keys = "<CR><CR>", note = "<CR> twice" })
add({ wait = [[_G.still(2)]], timeout = 10000, note = "the still is back" })
add({ steady = 1500 })
add({ expect = [[_G.eq(#_G.calls("vlc"), 1)]], note = "one player" })
add({ expect = [[_G.eq(#_G.calls("mpv"), 2)]], note = "no mpv" })
add({ keys = ":let g:typed = 1<CR>", timeout = 1500 })
add({
  expect = [[vim.g.typed == 1 and _G.float() ~= nil]],
  note = "the editor answers, the hover is there",
})
add({ keys = "q" })
add({ wait = [[_G.float() == nil]] })

return {
  id = "hover.video-enter",
  title = "hover.nvim: <CR> twice on a video starts one player at most, brings the still back, and the editor answers",
  engine = "rpc",
  sizes = { { rows = 24, cols = 80 } },
  fakes = {
    mpv = { sleep_ms = 60000 },
    vlc = { sleep_ms = 8000 },
    xdotool = { sleep_ms = 2000, exit_code = 1 },
  },
  requires = {
    {
      lua = [[vim.fn.has("linux") == 1 and vim.fn.has("wsl") == 0]],
      reason = "the question for the monitor is xdotool on Linux only",
    },
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("media.nvim")]],
      reason = "media.nvim is not beside this repository",
    },
    {
      lua = [[vim.fn.executable("ffmpeg") == 1 and vim.fn.executable("ffprobe") == 1]],
      reason = "no ffmpeg",
    },
  },
  steps = steps,
  manual = {
    "In a terminal that draws pictures: the still, the mpv window beside it, on the monitor of the terminal (two monitors)",
  },
}
