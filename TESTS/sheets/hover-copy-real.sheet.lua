-- Live check: `:Hover copy` / `Y`, the real system clipboard
-- (task hover.nvim/copy-live-check, point "Text-Hover, `Y`, ... in einem anderen Programm einfügen").
-- Automated: a text hover over a file, `Y`, and what another program would paste is read from the clipboard of the
-- machine: exactly the lines on screen, without the title; after `<C-Down>` and `:Hover copy` the scrolled lines.
-- lib.nvim's copy is not stubbed here (hover.copy-register stubs it and checks the register). The sheet writes the
-- clipboard of this machine (`clipboard = "real"`): testing.nvim keeps what it held and puts it back after the run;
-- on CI and where the clipboard is not built (Linux, macOS so far) the sheet is a reported skip.

---The lines `from` to `to` of the target as one Lua pattern that matches only them (a trailing newline or not).
local function exactly(from, to)
  local text = ""
  for i = from, to do
    text = text .. (i > from and "\n" or "") .. ("line %02d of the target"):format(i)
  end
  return "^" .. text:gsub("%p", "%%%0") .. "\n?$"
end

return {
  id = "hover.copy-real",
  feature = "hover.copy",
  title = "hover.nvim: :Hover copy / Y into the real clipboard",
  task = "hover.nvim/copy-live-check",
  engine = "rpc",
  clipboard = "real",
  sizes = { { rows = 24, cols = 80 } },
  steps = {
    {
      lua = 'vim.opt.shortmess:append("I"); vim.o.laststatus = 0; vim.o.ruler = false; require("hover").setup({})',
      note = "hover.nvim with its defaults, the clipboard of the machine",
    },
    {
      lua = [[local root = vim.fn.tempname()
      vim.fn.mkdir(root, "p")
      local lines = {}
      for i = 1, 60 do lines[i] = ("line %02d of the target"):format(i) end
      vim.fn.writefile(lines, root .. "/target.txt")
      vim.o.isfname = "@,48-57,/,.,-,_,+,,,#,$,%,~,=,:"
      vim.cmd.edit(vim.fn.fnameescape(root .. "/notes.md"))
      vim.api.nvim_buf_set_lines(0, 0, -1, false, { "see ./target.txt here" })
      vim.bo.modified = false
      vim.api.nvim_win_set_cursor(0, { 1, 6 })]],
      note = "a buffer naming a 60-line file, the cursor on the name",
    },
    { copy = "before the hover", note = "another program copied something" },
    { keys = ":Hover show<CR>", note = "open the hover" },
    {
      wait = [[#vim.tbl_filter(function(w) return vim.api.nvim_win_get_config(w).relative ~= "" end, vim.api.nvim_list_wins()) > 0]],
      note = "the float is up",
    },
    { settle = 500 },
    { keys = "Y", note = "copy what the hover shows" },
    {
      clipboard = "text",
      match = exactly(1, 19),
      timeout = 5000,
      note = "another program pastes exactly the lines on screen (1 to 19), no title",
    },
    { keys = "<C-Down>", note = "scroll the hover" },
    { settle = 300 },
    { keys = ":Hover copy<CR>", note = ":Hover copy instead of Y" },
    {
      clipboard = "text",
      match = exactly(20, 38),
      timeout = 5000,
      note = "the scrolled lines arrive (a page further: 20 to 38)",
    },
  },
  manual = {
    "Paste into a real target program once (an editor, a mail): the lines arrive as plain lines, nothing else",
  },
}
