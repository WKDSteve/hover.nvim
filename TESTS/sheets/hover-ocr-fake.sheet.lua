-- Hand check: `gO` on a picture hover, tesseract a recording stand-in (`fakes`) that answers with two lines of text.
--   * tesseract is started once, for the file on screen, and only after the key;
--   * its text stands in images.nvim's scratch split, on the screen, and the note is unchanged;
--   * with tesseract gone, and on a text hover, `gO` says so in one line and starts nothing;
--   * with the hover gone, gO is the reader's own again.
-- images.nvim is the real one. What tesseract reads out of a real picture, a zoomed one and a PDF page is hover.ocr,
-- which needs the real program. No `feature`: images.nvim is no dependency.
return {
  id = "hover.ocr-fake",
  title = "hover.nvim: gO hands the picture on screen to tesseract once and shows its text, or says what is missing",
  engine = "rpc",
  sizes = { { rows = 24, cols = 80 } },
  fakes = { tesseract = { stdout = "STAND-IN TEXT 4711\nsecond line\n" } },
  requires = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("images.nvim")]],
      reason = "images.nvim is not beside this repository",
    },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
      dofile(vim.fn.getcwd() .. "/TESTS/sheets/_screen.lua")
      dofile(vim.fn.getcwd() .. "/TESTS/sheets/_bindings.lua")
      _G.reads = function()
        return require("testing.fake_programs").read(vim.env.TESTING_FAKES, "tesseract")
      end
      _G.sandbox()
      -- one white pixel
      local png = vim.base64.decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+ip1sAAAAASUVORK5CYII=")
      local fd = assert(io.open(_G.root .. "/pic.png", "wb"))
      fd:write(png); fd:close()
      vim.fn.writefile({ "some text" }, _G.root .. "/info.txt")
      _G.open("notes.txt", "see ./pic.png here", "and ./info.txt too")
      vim.keymap.set("n", "gO", "<Cmd>let g:own_go = 1<CR>")]],
      note = "hover as the nvim config sets it up, a picture, tesseract a stand-in, an own mapping on gO",
    },
    { keys = "1G05l" },
    { keys = ":Hover show<CR>", note = "the picture hover" },
    { wait = [[_G.float() ~= nil]] },
    { steady = 300 },
    { expect = [[_G.eq(#_G.reads(), 0)]], note = "nothing is read before the key" },
    { keys = "gO", note = "read it" },
    {
      wait = [[pcall(_G.on_screen, "STAND-IN TEXT 4711")]],
      timeout = 10000,
      note = "the text is on the screen",
    },
    { expect = [[_G.on_screen("second line")]] },
    { expect = [[_G.eq(#_G.reads(), 1)]], note = "one start" },
    {
      expect = [[_G.eq(vim.fs.normalize(_G.reads()[1].argv[1]), _G.root .. "/pic.png")]],
      note = "for the picture on screen",
    },
    { expect = [[vim.bo.buftype == "nofile" and #_G.wins() == 2]], note = "in a scratch split" },
    { keys = ":bwipeout!<CR>", note = "close it" },
    {
      expect = [[_G.eq(#_G.wins(), 1) and _G.has(_G.text(), "see ./pic.png here")]],
      note = "the note is as it was",
    },
    { expect = [[not vim.bo.modified]] },

    { keys = "2G05l", note = "a text file" },
    { lua = "_G.forget()" },
    { keys = ":Hover show<CR>" },
    { wait = [[_G.float() ~= nil and _G.float_text():find("some text", 1, true) ~= nil]] },
    { keys = "gO" },
    {
      wait = [[_G.noted("this hover shows no picture to read")]],
      note = "says that there is no picture",
    },
    { keys = "q" },
    { wait = [[_G.float() == nil]] },

    {
      lua = [[vim.env.PATH = _G.root
      -- images.nvim looks into the install folder of the Windows installer, too: an installed one is no stand-in
      local stat = vim.uv.fs_stat
      vim.uv.fs_stat = function(path, ...)
        if type(path) == "string" and path:find("Tesseract-OCR", 1, true) then return nil end
        return stat(path, ...)
      end
      require("images.ocr").clear(); _G.forget()]],
      note = "tesseract gone, from the PATH and from its install folder",
    },
    { keys = "1G05l" },
    { keys = ":Hover show<CR>" },
    { wait = [[_G.float() ~= nil]] },
    { keys = "gO" },
    { wait = [[_G.noted("OCR needs images.nvim and tesseract")]], note = "names what is missing" },
    {
      expect = [[_G.eq(#_G.reads(), 1) and _G.float() ~= nil]],
      note = "starts nothing, the hover stays",
    },
    { keys = "q" },
    { wait = [[_G.float() == nil]] },
    { expect = [[vim.g.own_go == nil]] },
    { keys = "gO" },
    { expect = [[vim.g.own_go == 1]], note = "gO is the reader's own again" },
  },
  manual = { "hover.ocr where tesseract is installed: a real picture, a zoomed one, a PDF page" },
}
