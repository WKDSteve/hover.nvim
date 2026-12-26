---@diagnostic disable: need-check-nil
-- The test body is the guard; see the note in TESTS/bare_path_spec.lua (`LLS-42`).

-- TESTS/pointer_spec.lua -- reading a position instead of the cursor.

local bare = require("hover.bare_path")

describe("hover.pointer: <cfile> at a position", function()
  local prev_isfname, buf, prev_buf

  before_each(function()
    prev_isfname = vim.o.isfname
    prev_buf = vim.api.nvim_get_current_buf()
    buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_set_current_buf(buf)
  end)

  after_each(function()
    vim.o.isfname = prev_isfname
    vim.api.nvim_set_current_buf(prev_buf)
    vim.api.nvim_buf_delete(buf, { force = true })
  end)

  local lines = {
    "see ./a.txt here, ./docs/a.md. and a.md... x.txt.. x.txt:! a. .",
    [[(./paren.txt) [./br.lua] {./c.lua} <./d> "./q" 'r.txt' `s.txt` foo(bar/baz.lua)]],
    "Ärger/über.txt und ./日本語/ファイル.md, é.lua —dash— ./a—b „zitat“",
    [[my\ file.txt and a \ b trail\ \ lead.txt a\ b\ c]],
    "~/notes.md ~user/y $HOME/x.lua ${VAR}/y %D%/e",
    [[C:\Users\x\a.txt d:/x y C: a:b 1:2:3 src\mod\a.lua:12 a.lua:12:7: a.lua:10-20]],
    "https://example.com/a?x=1&y=2#f file:///tmp/a.txt http://h:8080/p?q=1&r=2, ok x:// ftp:\\\\h\\x",
    "git@github.com:a/b.git key=./val.txt 50% / 27% a,b.txt ,, .. ... :: !! what? a? x.txt?",
    "\t./tab.txt\tnext //server/share/x \\\\srv\\sh\\f ../../x ./ path...nvim/init.lua …nvim/init.lua",
  }

  for name, isfname in pairs({
    ["the default"] = false,
    unix = "@,48-57,/,.,-,_,+,,,#,$,%,~,=",
    windows = "@,48-57,/,\\,.,-,_,+,,,#,$,%,{,},[,],:,@-@,!,~,=",
    ["with a space"] = "@,48-57,/,.,-,_,:,32",
    digits = "@,48-57",
  }) do
    it("reads what expand('<cfile>') reads on every character, 'isfname' " .. name, function()
      vim.o.isfname = isfname or vim.o.isfname
      for _, line in ipairs(lines) do
        vim.api.nvim_buf_set_lines(buf, 0, -1, false, { line })
        for _, byte in ipairs(vim.str_utf_pos(line)) do
          vim.api.nvim_win_set_cursor(0, { 1, byte - 1 })
          local ok, want = pcall(vim.fn.expand, "<cfile>")
          local got = bare._cfile_at(line, byte - 1)
          assert.are.equal(ok and want or "", got, ("col %d of %q"):format(byte - 1, line))
        end
      end
    end)
  end
end)
