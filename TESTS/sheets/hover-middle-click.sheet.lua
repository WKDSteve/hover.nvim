-- Feature hover.middle-click (TESTS/sheets/features.lua): a middle click on a text hover pastes nothing into the
-- buffer behind it; beside the float it pastes, or does what the reader mapped it to. Real clicks through
-- nvim_input_mouse on the attached UI; the clipboard is a `g:clipboard` of the sheet, never the one of the desktop.
return {
  id = "hover.middle-click",
  feature = "hover.middle-click",
  title = "hover.nvim: a middle click on the float pastes nothing behind it, beside it everything stays as it was",
  engine = "rpc",
  sizes = { { rows = 24, cols = 80 } },
  steps = {
    {
      lua = [[local function copy(lines, regtype) _G.clip = { lines, regtype } end
      local function paste() return _G.clip end
      _G.clip = { { "PASTED" }, "v" }
      vim.g.clipboard = { name = "sheet", copy = { ["+"] = copy, ["*"] = copy }, paste = { ["+"] = paste, ["*"] = paste } }
      dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
      vim.o.laststatus = 0; vim.o.ruler = false
      vim.o.mouse = "a"
      require("hover").setup({})]],
      note = "hover.nvim with its defaults, the mouse on, a clipboard of the sheet's own",
    },
    {
      lua = [[_G.sandbox()
      vim.fn.writefile({ "first line of the target", "second line of the target", "third line of the target" }, _G.root .. "/target.txt")
      local note = { "see ./target.txt here" }
      for i = 2, 20 do note[i] = ("note line %03d, long enough to lie behind the whole float"):format(i) end
      _G.open("notes.md", unpack(note))
      vim.api.nvim_win_set_cursor(0, { 1, 6 })
      _G.note = _G.text()
      _G.click = function(row, col)
        vim.api.nvim_input_mouse("middle", "press", "", 0, row, col)
        vim.api.nvim_input_mouse("middle", "release", "", 0, row, col)
      end
      _G.click_float = function()
        local p = vim.fn.screenpos(_G.float(), 2, 3)
        assert(p.row > 0, "the float is not on the screen")
        _G.click(p.row - 1, p.col - 1)
      end]],
      note = "a note naming a file, the cursor on the name",
    },
    { keys = ":Hover show<CR>", note = "hover the path" },
    { wait = [[_G.float() ~= nil]], note = "the text hover is up" },
    { lua = [[_G.click_float()]], note = "a middle click on the float" },
    { settle = 100 },
    { expect = [[_G.eq(_G.text(), _G.note)]], note = "nothing was pasted behind it" },
    { expect = [[_G.float() ~= nil]], note = "and the hover is still up" },
    { lua = [[_G.click_float(); _G.click_float(); _G.click_float()]], note = "three quick ones" },
    { settle = 100 },
    { expect = [[_G.eq(_G.text(), _G.note)]], note = "nothing either" },
    { keys = "v", note = "Visual mode, the hover still up" },
    { lua = [[_G.click_float()]], note = "a middle click on the float" },
    { settle = 100 },
    { expect = [[_G.eq(_G.text(), _G.note)]], note = "nothing either" },
    { keys = "<Esc>", note = "back to Normal mode: <Esc> ends it, or dismisses the hover" },
    { lua = [[require("hover").hide(); vim.api.nvim_win_set_cursor(0, { 1, 6 })]] },
    { keys = ":Hover show<CR>", note = "the hover again" },
    { wait = [[_G.float() ~= nil]] },
    { lua = [[_G.click(14, 0)]], note = "a middle click beside the float, on line 15" },
    {
      wait = [[vim.api.nvim_buf_get_lines(0, 14, 15, false)[1]:find("PASTED", 1, true) ~= nil]],
      note = "pastes there, as without a hover",
    },
    { wait = [[_G.float() == nil]], note = "and the hover is gone, the cursor has moved" },
    {
      expect = [[_G.eq(vim.fn.maparg("<MiddleMouse>", "n"), "")]],
      note = "with nothing left behind",
    },
    {
      lua = [[vim.cmd("silent undo")
      _G.own = 0
      vim.keymap.set("n", "<MiddleMouse>", function() _G.own = _G.own + 1 end, { desc = "my own" })
      vim.api.nvim_win_set_cursor(0, { 1, 6 })]],
      note = "a middle button of the reader's own",
    },
    { keys = ":Hover show<CR>", note = "the hover again" },
    { wait = [[_G.float() ~= nil]] },
    { lua = [[_G.click_float()]], note = "on the float" },
    { settle = 100 },
    { expect = [[_G.eq(_G.own, 0)]], note = "it does not run" },
    { lua = [[_G.click(14, 0)]], note = "beside the float" },
    { wait = [[_G.own == 1]], note = "it does" },
    { expect = [[_G.eq(_G.text(), _G.note)]], note = "and nothing was pasted" },
    { lua = [[require("hover").hide()]], note = "close the hover" },
    {
      expect = [[_G.eq(vim.fn.maparg("<MiddleMouse>", "n", false, true).desc, "my own")]],
      note = "the reader's mapping is back",
    },
  },
}
