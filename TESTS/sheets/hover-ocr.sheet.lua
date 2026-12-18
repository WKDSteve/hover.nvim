-- Live check: `gO` on a picture hover with the real images.nvim and tesseract (task
-- hover.nvim/go-auf-einem-bild-hover-mit-echtem-tesseract-abnehmen, hover.nvim@f87eeb8). A PNG with a line of text,
-- made by ImageMagick (no binary fixture), named in notes.txt and in notes.md (where Neovim's own buffer-local `gO`,
-- the outline, is covered while the hover is up: task hover.nvim/go-in-markdown-puffern-verdeckt): `gO` on its hover opens images.nvim's scratch split
-- `images://ocr/<name>` with the text tesseract read; zoomed in with `>`, `gO` reads the crop on screen. Without
-- tesseract (images.ocr.available stubbed false) `gO` says so in one line, and on a text hover it says the hover shows
-- no picture. A PDF page (made by ImageMagick, rendered by pdfport.nvim with pdftoppm) is read the same way. Without
-- images.nvim, pdfport.nvim, ImageMagick, Ghostscript, pdftoppm or tesseract in the child the sheet is a reported skip
-- (n/a).
return {
  id = "hover.ocr",
  title = "hover.nvim: gO reads the text of the picture on screen with images.nvim and tesseract",
  task = "hover.nvim/abnahme-runde-hover-nvim-im-echten-editor",
  engine = "rpc",
  sizes = { { rows = 30, cols = 100 } },
  requires = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("images.nvim")]],
      reason = "images.nvim is not beside this repository",
    },
    { lua = [[require("images.ocr").available()]], reason = "no tesseract for images.nvim" },
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("pdfport.nvim")]],
      reason = "pdfport.nvim is not beside this repository (the PDF page of the last steps)",
    },
    {
      lua = [[vim.fn.executable("pdftoppm") == 1 and vim.fn.executable("gs") + vim.fn.executable("gswin64c") > 0]],
      reason = "no pdftoppm or Ghostscript (a PDF page cannot be made or rendered)",
    },
    {
      lua = [[require("hover.preview.media").can_zoom()]],
      reason = "no images.convert.crop or no ImageMagick (magick)",
    },
    {
      lua = [[(function()
        local f = vim.fn.tempname() .. ".png"
        vim.fn.system({ "magick", "-size", "4x4", "xc:red", f })
        return vim.v.shell_error == 0 and vim.uv.fs_stat(f) ~= nil
      end)()]],
      reason = "magick reads no picture in the child editor (on Windows: MAGICK_* not handed to an rpc sheet child)",
    },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
      vim.o.laststatus = 0; vim.o.ruler = false
      _G.said = {}
      vim.notify = function(msg) _G.said[#_G.said + 1] = tostring(msg) end
      _G.heard = function(part)
        for _, m in ipairs(_G.said) do
          if m:find(part, 1, true) then return true end
        end
        return false
      end
      _G.ocr_buf = function()
        for _, b in ipairs(vim.api.nvim_list_bufs()) do
          if vim.api.nvim_buf_get_name(b):find("images://ocr/", 1, true) then return b end
        end
      end
      require("hover").setup({})]],
      note = "hover.nvim with its defaults; the notifications collected",
    },
    {
      lua = [[_G.sandbox()
      local said = vim.fn.system({ "magick", "-size", "900x200", "xc:white", "-fill", "black", "-pointsize", "72",
        "-annotate", "+30+130", "HOVER OCR 4711", _G.root .. "/pic.png" })
      assert(vim.v.shell_error == 0, "magick could not make the picture: " .. said)
      vim.o.isfname = "@,48-57,/,.,-,_,+,,,#,$,%,~,=,:"
      vim.fn.writefile({ "some text" }, _G.root .. "/info.txt")
      _G.open("notes.txt", "see ./pic.png here", "and ./info.txt too")
      vim.api.nvim_win_set_cursor(0, { 1, 6 })]],
      note = "a PNG with the line HOVER OCR 4711, notes.txt naming it, the cursor on the name",
    },
    { keys = ":Hover show<CR>", note = "open the picture hover" },
    { wait = [[_G.float() ~= nil]], note = "the float is up" },
    { settle = 300 },
    { keys = "gO", note = "read the picture" },
    {
      wait = [[_G.ocr_buf() ~= nil]],
      timeout = 30000,
      note = "images.nvim opens its scratch split",
    },
    {
      wait = [[_G.has(_G.text(_G.ocr_buf()), "4711")]],
      timeout = 30000,
      note = "it holds the text tesseract read",
    },
    { lua = [[vim.api.nvim_buf_delete(_G.ocr_buf(), { force = true })]] },
    { lua = [[vim.cmd("wincmd t")]] },
    { keys = ":Hover show<CR>", note = "the picture hover again" },
    { wait = [[_G.float() ~= nil]] },
    { settle = 300 },
    { keys = ">", note = "zoom in" },
    { settle = 500 },
    { keys = "gO", note = "read the zoomed view" },
    { wait = [[_G.ocr_buf() ~= nil]], timeout = 30000, note = "the crop on screen is read too" },
    {
      expect = [[vim.api.nvim_buf_get_name(_G.ocr_buf()):find("pic.png", 1, true) == nil]],
      note = "from the crop file, not from the whole picture",
    },
    { lua = [[vim.api.nvim_buf_delete(_G.ocr_buf(), { force = true }); vim.cmd("wincmd t")]] },
    {
      lua = [[_G.said = {}; _G.real_available = require("images.ocr").available
      require("images.ocr").available = function() return false end]],
      note = "tesseract gone",
    },
    { keys = ":Hover show<CR>" },
    { wait = [[_G.float() ~= nil]] },
    { settle = 300 },
    { keys = "gO" },
    {
      wait = [[_G.heard("OCR needs images.nvim and tesseract")]],
      note = "without tesseract gO says so in one line",
    },
    {
      lua = [[require("images.ocr").available = _G.real_available; _G.said = {}; vim.cmd("wincmd t")]],
    },
    {
      lua = [[vim.api.nvim_win_set_cursor(0, { 2, 7 })]],
      note = "the cursor on ./info.txt, a text file",
    },
    { keys = ":Hover show<CR>" },
    { wait = [[_G.float() ~= nil]], note = "a text hover" },
    { settle = 300 },
    { keys = "gO" },
    {
      wait = [[_G.heard("shows no picture")]],
      note = "a text hover answers that it shows no picture",
    },
    {
      lua = [[vim.cmd("wincmd t"); _G.open("notes.md", "see ./pic.png here"); vim.api.nvim_win_set_cursor(0, { 1, 6 })]],
    },
    {
      expect = [[vim.fn.maparg("gO", "n", false, true).buffer == 1]],
      note = "markdown's own gO (the outline) is buffer-local here",
    },
    { keys = ":Hover show<CR>", note = "the picture hover in a markdown buffer" },
    { wait = [[_G.float() ~= nil]] },
    { settle = 300 },
    { keys = "gO", note = "gO reads the picture in a markdown buffer too" },
    {
      wait = [[_G.ocr_buf() ~= nil and _G.has(_G.text(_G.ocr_buf()), "4711")]],
      timeout = 30000,
      note = "gO opens the split with the text, not the outline",
    },
    {
      lua = [[vim.api.nvim_buf_delete(_G.ocr_buf(), { force = true }); vim.cmd("wincmd t"); require("hover").hide()]],
    },
    {
      expect = [[vim.fn.maparg("gO", "n", false, true).desc ~= "hover: read the text of the picture this hover shows"
        and vim.fn.maparg("gO", "n", false, true).buffer == 1]],
      note = "with the hover gone the outline gO is back",
    },
    {
      lua = [[vim.cmd("wincmd t")
      local said = vim.fn.system({ "magick", "-density", "100", "-size", "900x200", "xc:white", "-fill", "black",
        "-pointsize", "72", "-annotate", "+30+130", "PDF PAGE 8150", _G.root .. "/page.pdf" })
      assert(vim.v.shell_error == 0, "magick could not make the PDF: " .. said)
      _G.open("pdfnotes.txt", "see ./page.pdf here")
      vim.api.nvim_win_set_cursor(0, { 1, 6 })]],
      note = "a one-page PDF with the line PDF PAGE 8150, pdfnotes.txt naming it, the cursor on the name",
    },
    { keys = ":Hover show<CR>", note = "the hover of the PDF page" },
    { wait = [[_G.float() ~= nil]], timeout = 30000, note = "the float is up" },
    { settle = 500 },
    { keys = "gO", note = "read the rendered page" },
    {
      wait = [[_G.ocr_buf() ~= nil]],
      timeout = 30000,
      note = "images.nvim opens its scratch split",
    },
    {
      wait = [[_G.has(_G.text(_G.ocr_buf()), "8150")]],
      timeout = 30000,
      note = "it holds the text tesseract read from the rendered PDF page",
    },
    {
      lua = [[vim.api.nvim_buf_delete(_G.ocr_buf(), { force = true }); vim.cmd("wincmd t"); require("hover").hide()]],
    },
  },
  judge = {},
  manual = {},
}
