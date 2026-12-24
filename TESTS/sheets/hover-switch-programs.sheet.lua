-- Hand check: the switches that start a program, `:Hover links web fetch pdf`, `links web shot`, `links web shot eager`
-- and `office`, typed, and what each one starts. The programs are recording stand-ins (`fakes`): curl for the download,
-- a browser, LibreOffice. They write no file, so each hover ends on the message that says so.
--   * off, a hover starts nothing; on, it starts the one program its line on the board names, once, for its target;
--   * `shot` alone starts a browser for `:Hover show` only, with `eager` the automatic trigger does, too;
--   * a program that is not there is named in the hover and nothing starts.
-- The page fetch is the stub of _helpers.lua: nothing connects. No program of this machine can take the place of a
-- stand-in: the install folders docs/install.json names are left out (`candidate_paths`), and `chrome` and `soffice` are
-- the first names looked for. hover.bindings-switches has the state and the message of every switch, hover.shot-browser
-- the browser's command line. No `feature`: pdfport.nvim is no dependency.
local SETUP = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("pdfport.nvim")
local document = _G.fixture("pdf-document")
_G.net_stub({ ["https://example.test/report.pdf"] = document, ["https://example.test/page"] = _G.fixture("example-page"),
  ["https://example.test/other"] = _G.fixture("example-page") })
require("lib.nvim.deps.detect").candidate_paths = function() return {} end
-- a shot is only taken where a picture could be drawn
package.loaded.images = { show = function() end }
dofile(vim.fn.getcwd() .. "/TESTS/sheets/_bindings.lua")
require("hover").setup({ links = { shot = { delay_ms = 50 } } })
vim.o.updatetime = 200
_G.sandbox()
vim.fn.writefile({ "no real document" }, _G.root .. "/letter.docx")
_G.open("notes.md", "a PDF https://example.test/report.pdf link", "a page https://example.test/page link",
  "a letter ./letter.docx there", "plain words", "another https://example.test/other link")
---What every stand-in was started with, as "<program> <last argument>".
_G.started = function()
  local out = {}
  for _, name in ipairs({ "chrome", "curl", "soffice" }) do
    for _, call in ipairs(require("testing.fake_programs").read(vim.env.TESTING_FAKES, name)) do
      out[#out + 1] = name .. " " .. vim.fs.basename(call.argv[#call.argv])
    end
  end
  return out
end
_G.args = function(name)
  local calls = require("testing.fake_programs").read(vim.env.TESTING_FAKES, name)
  return calls[#calls].argv
end]]

local steps = {}
local function add(step)
  steps[#steps + 1] = step
end

---`:Hover <words>`, typed, and the message it gives.
local function type_cmd(words, says)
  add({ lua = "_G.forget()" })
  add({ keys = ":Hover " .. words .. "<CR>", note = ":Hover " .. words })
  add({ wait = ("_G.noted(%q)"):format(says), note = "it says: " .. says })
end

---`:Hover show` on a line: what the hover says in the end, and what was started since the editor began.
local function show(line, says, started, note)
  add({ keys = line .. "G0f/" })
  add({ keys = ":Hover show<CR>", note = note })
  add({
    wait = ("_G.float_text():find(%q, 1, true) ~= nil"):format(says),
    timeout = 8000,
    note = note .. ": the hover says " .. says,
  })
  add({ expect = ("_G.eq(_G.started(), %s)"):format(started), note = note .. ": what was started" })
  add({ keys = "q" })
  add({ wait = [[_G.float() == nil]] })
end

-- ---------- without the programs ----------
add({
  lua = SETUP,
  note = "hover as the nvim config sets it up, pdfport.nvim beside it, the programs stand-ins",
})
add({
  lua = [[_G.path = vim.env.PATH; vim.env.PATH = _G.root]],
  note = "a PATH without any program",
})
type_cmd("links web fetch pdf on", "downloaded and shown as its first page")
show(1, "(curl is not on PATH", "{}", "pdf without curl")
type_cmd("links web shot on", "rendered by a headless browser")
show(2, "(no headless browser found", "{}", "shot without a browser")
type_cmd("office on", "render via PDF")
show(3, "(LibreOffice not on PATH", "{}", "office without LibreOffice")
add({ lua = [[vim.env.PATH = _G.path]] })

-- ---------- with them ----------
add({ restart = true, note = "a new editor, the stand-ins on its PATH" })
add({ lua = SETUP })
add({
  lua = [[require("hover").set_all(false); require("hover").set_mode("auto", { silent = true })
  for _, name in ipairs({ "links", "paths", "images" }) do require("hover").set(name, true) end]],
  note = "the switches that start something are off",
})
type_cmd("links web fetch on", "fetching status code")
show(1, "application/pdf", "{}", "pdf off")
show(2, "HTTP 200", "{}", "shot off")
show(3, "DOCX · ", "{}", "office off")

type_cmd("links web fetch pdf on", "downloaded and shown as its first page")
show(1, "(the document did not download)", [[{ "curl report.pdf" }]], "pdf on")
show(2, "HTTP 200", [[{ "curl report.pdf" }]], "pdf on, a link to a page")
add({ expect = [[vim.tbl_contains(_G.args("curl"), "-o")]], note = "curl downloads into a file" })
type_cmd("links web fetch pdf off", "reports its type and size only")

type_cmd("links web shot on", "rendered by a headless browser")
show(2, "(the page did not render", [[{ "chrome page", "curl report.pdf" }]], "shot on")
add({ expect = [[vim.tbl_contains(_G.args("chrome"), "--headless=new")]], note = "headless" })

-- what opens by itself: links, and the trigger alone starts no browser until `eager`
type_cmd("auto url", "url opens by itself")
add({
  keys = "4G0",
  note = "away: a hover closed with q stays closed until the cursor rested elsewhere",
})
add({ steady = 900 }) -- 'updatetime' and hover's own `delay_ms`
add({ keys = "5G0f/", note = "the cursor rests on a page not asked for yet" })
add({
  wait = [[_G.float_text():find("HTTP 200", 1, true) ~= nil]],
  timeout = 5000,
  note = "the trigger shows the text of the page",
})
add({ steady = 900 })
add({
  expect = [[_G.eq(_G.started(), { "chrome page", "curl report.pdf" })]],
  note = "and starts no browser",
})
add({ keys = "4G0" })
add({ wait = [[_G.float() == nil]] })
type_cmd("links web shot eager on", "the trigger may start a browser by itself")
add({ keys = "5G0f/", note = "the cursor rests on it again" })
add({
  wait = [[_G.float_text():find("(the page did not render", 1, true) ~= nil]],
  timeout = 8000,
  note = "the trigger asked the browser",
})
add({
  expect = [[_G.eq(_G.started(), { "chrome page", "chrome other", "curl report.pdf" })]],
  note = "once",
})
add({ keys = "4G0" })
add({ wait = [[_G.float() == nil]] })
type_cmd("links web shot off", "no browser is started")

type_cmd("office on", "render via PDF")
show(
  3,
  "(conversion failed: ",
  [[{ "chrome page", "chrome other", "curl report.pdf", "soffice letter.docx" }]],
  "office on"
)
add({
  expect = [[vim.tbl_contains(_G.args("soffice"), "--headless") and vim.tbl_contains(_G.args("soffice"), "--convert-to")]],
  note = "LibreOffice converts, without a window",
})

return {
  id = "hover.switch-programs",
  title = "hover.nvim: pdf, shot, shot eager and office start the program their line names, and name one that is missing",
  engine = "rpc",
  sizes = { { rows = 24, cols = 80 } },
  fakes = { "chrome", "curl", "soffice" },
  requires = {
    {
      lua = [[vim.fn.has("win32") == 0]],
      reason = "a PATH without programs is set up as on Linux and macOS",
    },
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("pdfport.nvim")]],
      reason = "pdfport.nvim is not beside this repository",
    },
  },
  steps = steps,
  manual = {
    "links web fetch pdf on a real PDF link, in a terminal that draws pictures: its first page",
    "links web shot on a real page, with the installed browser: the picture of the page",
    "office on a real document, with LibreOffice installed: its first page (the first start takes seconds)",
  },
}
