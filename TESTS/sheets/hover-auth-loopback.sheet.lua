-- Hand check: `:Hover links web fetch` against a real server, and what `links.auth` sends it.
-- The server is TESTS/sheets/fixtures/loopback/server.py, two https listeners and one http listener on 127.0.0.1 that
-- write down every request with its Authorization header. curl is the real one, through lib.nvim's transport. Read from
-- the server's side, so what is checked is what arrived and not what a command line promises:
--   * the title and the description of the page are in the hover;
--   * the header arrives at the named host over https, as Bearer and (with `user`) as Basic;
--   * it does not arrive at another host name, at another port, over http, after a redirect to another host or port, or
--     with the variable unset; a redirect to http is not followed at all;
--   * all of that also with a `location-trusted` line in the reader's own .curlrc.
-- The certificate is made for the run and trusted by this child only (CURL_CA_BUNDLE). The token is a made-up value.
-- No `feature`: python3 and openssl are no dependency, and a feature sheet may not skip under CI.
local steps = {
  {
    lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
    local server = vim.fn.getcwd() .. "/TESTS/sheets/fixtures/loopback/server.py"
    dofile(vim.fn.getcwd() .. "/TESTS/sheets/_bindings.lua")
    _G.sandbox()
    local function at(name) return _G.root .. "/" .. name end
    local made = vim.system({ "openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "2",
      "-subj", "/CN=localhost", "-addext", "subjectAltName=DNS:localhost,IP:127.0.0.1",
      "-keyout", at("key.pem"), "-out", at("cert.pem") }):wait(20000)
    assert(made.code == 0, made.stderr)
    vim.env.CURL_CA_BUNDLE = at("cert.pem")
    vim.env.no_proxy = "*"
    -- the worst a reader's own curl configuration can say about credentials
    vim.fn.writefile({ "location-trusted" }, at(".curlrc"))
    vim.env.CURL_HOME = _G.root
    -- the stdin stays open as long as this editor runs: the server ends with it
    _G.server = vim.system({ "python3", "-I", server, at("cert.pem"), at("key.pem"), at("log"), at("ports") },
      { stdin = true })
    vim.fn.writefile({}, at("log"))
    assert(vim.wait(10000, function() return vim.uv.fs_stat(at("ports")) ~= nil end, 20), "the server did not start")
    _G.port = vim.json.decode(table.concat(vim.fn.readfile(at("ports")), "\n"))
    _G.arrived = function() return vim.fn.readfile(at("log")) end

    ---The auth rules, with fetching as it is.
    _G.auth = function(...)
      require("hover").setup({ links = { auth = { ... } } })
    end
    vim.env.HOVER_SHEET_TOKEN = "sheet-token-0451"
    vim.env.HOVER_SHEET_UNSET = nil
    ---A note with one link; the hover's caches and the server's log start empty.
    _G.link = function(url)
      vim.fn.writefile({}, at("log"))
      require("hover.preview.url").reset()
      require("hover.cache").reset()
      _G.open("notes.md", "# Notes", "", "see " .. url .. " there")
      vim.api.nvim_win_set_cursor(0, { 3, 10 })
    end]],
    timeout = 40000,
    note = "hover as the config sets it up; a certificate, the server on 127.0.0.1, `location-trusted` in .curlrc",
  },
  { keys = ":Hover links web fetch on<CR>", note = "fetching on, typed" },
  { expect = [[_G.sw("fetch") and _G.sw("web")]] },
}

local function add(step)
  steps[#steps + 1] = step
end

---Hover `url` (a Lua expression) with the rules `rules` (Lua, the arguments of `_G.auth`), and compare what arrived.
---@param note string
---@param rules string
---@param url string
---@param shows string     text of the hover
---@param arrived string   a Lua list, the server's log
local function hover(note, rules, url, shows, arrived)
  add({ lua = ("_G.auth(%s); _G.link(%s)"):format(rules, url), note = note })
  add({ keys = ":Hover show<CR>" })
  add({
    wait = ("_G.float() ~= nil and _G.float_text():find(%q, 1, true) ~= nil"):format(shows),
    timeout = 10000,
    note = note .. ": the hover shows " .. shows,
  })
  add({ steady = 200 })
  add({ expect = ("_G.eq(_G.arrived(), %s)"):format(arrived), note = note .. ": what arrived" })
  add({ keys = "q" })
  add({ wait = [[_G.float() == nil]] })
end

local BEARER = "Bearer sheet-token-0451"
local MAIN = [[{ match = "127.0.0.1:" .. _G.port.main, token_env = "HOVER_SHEET_TOKEN" }]]
local function https(path)
  return ('"https://127.0.0.1:" .. _G.port.main .. "%s"'):format(path)
end

add({ lua = "_G.auth(); _G.link(" .. https("/page") .. ")", note = "no rule" })
add({ keys = ":Hover show<CR>" })
add({
  wait = [[_G.float_text():find("Loopback page", 1, true) ~= nil]],
  timeout = 10000,
  note = "the title arrives",
})
add({
  expect = [[_G.has(_G.float_text(), "A page served on this machine.")]],
  note = "the description",
})
add({ expect = [[_G.has(_G.float_text(), "HTTP 200")]], note = "the status" })
add({
  expect = [[_G.eq(_G.arrived(), { "main 127.0.0.1 /page -" })]],
  note = "one request, no header",
})
add({ keys = "q" })
add({ wait = [[_G.float() == nil]] })

hover(
  "the named host",
  MAIN,
  https("/page"),
  "Loopback page",
  '{ "main 127.0.0.1 /page ' .. BEARER .. '" }'
)
hover(
  "the named host with a user",
  [[{ match = "127.0.0.1:" .. _G.port.main, user = "me", token_env = "HOVER_SHEET_TOKEN" }]],
  https("/page"),
  "Loopback page",
  [[{ "main 127.0.0.1 /page Basic " .. vim.base64.encode("me:sheet-token-0451") }]]
)
hover(
  "another host name",
  MAIN,
  [["https://localhost:" .. _G.port.main .. "/page"]],
  "Loopback page",
  '{ "main localhost /page -" }'
)
hover(
  "another port",
  MAIN,
  [["https://127.0.0.1:" .. _G.port.other .. "/page"]],
  "Loopback page",
  '{ "other 127.0.0.1 /page -" }'
)
hover(
  "a rule without the port",
  [[{ match = "127.0.0.1", token_env = "HOVER_SHEET_TOKEN" }]],
  https("/page"),
  "Loopback page",
  '{ "main 127.0.0.1 /page -" }'
)
hover(
  "http",
  [[{ match = "127.0.0.1:" .. _G.port.plain, token_env = "HOVER_SHEET_TOKEN" }]],
  [["http://127.0.0.1:" .. _G.port.plain .. "/page"]],
  "Loopback page",
  '{ "plain 127.0.0.1 /page -" }'
)
hover(
  "the variable unset",
  [[{ match = "127.0.0.1:" .. _G.port.main, token_env = "HOVER_SHEET_UNSET" }, ]] .. MAIN,
  https("/page"),
  "Loopback page",
  '{ "main 127.0.0.1 /page -" }'
)
hover(
  "a redirect on the same host",
  MAIN,
  https("/private/to-same"),
  "Loopback page",
  ('{ "main 127.0.0.1 /private/to-same %s", "main 127.0.0.1 /private/page %s" }'):format(
    BEARER,
    BEARER
  )
)
hover(
  "a redirect to another host",
  MAIN,
  https("/private/to-host"),
  "Loopback page",
  ('{ "main 127.0.0.1 /private/to-host %s", "main localhost /landed -" }'):format(BEARER)
)
hover(
  "a redirect to another port",
  MAIN,
  https("/private/to-port"),
  "Loopback page",
  ('{ "main 127.0.0.1 /private/to-port %s", "other 127.0.0.1 /landed -" }'):format(BEARER)
)
hover(
  "a redirect to http",
  MAIN,
  https("/private/to-http"),
  "✗ no answer",
  ('{ "main 127.0.0.1 /private/to-http %s" }'):format(BEARER)
)

-- The download behind `links web fetch pdf` builds its own curl command line: the page is asked for once for its type and
-- once for the file, and both keep the same rules. The file is no real PDF, so the hover ends on a message.
add({ keys = ":Hover links web fetch pdf on<CR>", note = "PDF links on, typed" })
hover(
  "a PDF at the named host",
  MAIN,
  https("/private/doc.pdf"),
  "(the download is not a complete PDF",
  ('{ "main 127.0.0.1 /private/doc.pdf %s", "main 127.0.0.1 /private/doc.pdf %s" }'):format(
    BEARER,
    BEARER
  )
)
hover(
  "a PDF a redirect moves to another host",
  MAIN,
  https("/private/doc-to-host.pdf"),
  "(the download is not a complete PDF",
  ('{ "main 127.0.0.1 /private/doc-to-host.pdf %s", "main localhost /doc.pdf -", "main 127.0.0.1 /private/doc-to-host.pdf %s", "main localhost /doc.pdf -" }'):format(
    BEARER,
    BEARER
  )
)

return {
  id = "hover.auth-loopback",
  title = "hover.nvim: a page on a loopback server arrives, its credential only at the named host and only over https",
  engine = "rpc",
  sizes = { { rows = 24, cols = 80 } },
  requires = {
    {
      lua = [[vim.fn.has("linux") == 1 and vim.fn.executable("curl") == 1 and vim.fn.executable("python3") == 1
        and vim.fn.executable("openssl") == 1]],
      reason = "the loopback server needs Linux with curl, python3 and openssl",
    },
  },
  steps = steps,
  manual = {
    "Once against a real host of your own behind a login: the page or the PDF arrives (docs/FEATURES/AUTH.md)",
  },
}
