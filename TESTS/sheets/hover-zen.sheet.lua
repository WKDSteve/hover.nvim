-- Hand check: zen (`F` on a hover, `:Hover zen`) read off the drawn screen.
--   * the same file, built against the height of the editor: its lines follow each other on the screen from the first
--     one, far more of them than in the ordinary float;
--   * the pin in the title, the frame whole, still one float and the same windows below it;
--   * pinned: a cursor move does not close it;
--   * `F` again and `q`: windows, cursor, view, options, buffers and the borrowed keys are as before the hover.
-- The numbers behind it (budget, centring, the pin a reader set) are zen_spec.lua.
return {
  id = "hover.zen",
  feature = "hover.zen",
  title = "hover.nvim: zen shows the file over the height of the screen, pinned, in the one float, and leaves nothing behind",
  engine = "rpc",
  sizes = { { rows = 24, cols = 80 }, { rows = 50, cols = 140 } },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
      dofile(vim.fn.getcwd() .. "/TESTS/sheets/_screen.lua")
      dofile(vim.fn.getcwd() .. "/TESTS/sheets/_bindings.lua")
      _G.sandbox()
      local guide = {}
      for i = 1, 200 do guide[i] = ("guide line %03d"):format(i) end
      vim.fn.writefile(guide, _G.root .. "/guide.txt")
      local note = { "# Notes", "", "see guide.txt for the guide" }
      for i = 4, 60 do note[i] = ("note line %02d"):format(i) end
      _G.open("notes.md", unpack(note))
      vim.keymap.set("n", "F", "<Cmd>let g:own_f = 1<CR>", { desc = "the reader's own F" })
      vim.api.nvim_win_set_cursor(0, { 3, 6 })

      ---How many lines of the guide the screen shows, each on the row after the one before, from line 001.
      _G.guide_rows = function()
        local count, last = 0, nil
        for i, row in ipairs(_G.screen_rows()) do
          local n = row:match("guide line (%d%d%d)")
          if n then
            count = count + 1
            if tonumber(n) ~= count or (last and i ~= last + 1) then
              error(("row %d shows guide line %s as number %d"):format(i, n, count), 0)
            end
            last = i
          end
        end
        return count
      end

      ---Everything a hover could leave changed.
      _G.state = function()
        local keys = {}
        for _, m in ipairs(vim.api.nvim_get_keymap("n")) do keys[#keys + 1] = m.lhs .. " " .. (m.desc or "") end
        for _, m in ipairs(vim.api.nvim_buf_get_keymap(0, "n")) do keys[#keys + 1] = "b " .. m.lhs .. " " .. (m.desc or "") end
        table.sort(keys)
        local options = {}
        for name, info in pairs(vim.api.nvim_get_all_options_info()) do
          if info.scope == "global" or info.scope == "win" then
            local ok, value = pcall(vim.api.nvim_get_option_value, name, {})
            options[name] = ok and value or nil
          end
        end
        local screen = _G.screen_rows()
        screen[#screen] = nil -- the command typed last
        return { wins = vim.api.nvim_list_wins(), win = vim.api.nvim_get_current_win(), layout = vim.fn.winlayout(),
          view = vim.fn.winsaveview(), bufs = vim.api.nvim_list_bufs(), keys = keys, options = options,
          text = _G.text(), screen = screen }
      end
      _G.same = function(a, b)
        for name, value in pairs(a) do
          if not vim.deep_equal(value, b[name]) then
            error(("%s changed: %s, before %s"):format(name, vim.inspect(b[name]):sub(1, 600), vim.inspect(value):sub(1, 600)), 0)
          end
        end
        return true
      end]],
      note = "a file of 200 lines, a note naming it, an own mapping on F; readers of the drawn screen",
    },
    { lua = [[_G.before = _G.state()]], note = "how it is before" },

    { keys = ":Hover show<CR>", note = "the ordinary hover" },
    { wait = [[_G.float() ~= nil and _G.guide_rows() > 0]] },
    { lua = [[_G.ordinary, _G.first, _G.wins_before = _G.guide_rows(), _G.float(), _G.wins()]] },
    { keys = "F", note = "zen by its key" },
    {
      wait = [[_G.float() ~= nil and _G.guide_rows() > _G.ordinary]],
      note = "more of the same file",
    },
    { settle = 2000 },
    {
      expect = [[_G.guide_rows() >= vim.o.lines - 8]],
      note = "over the height of the screen, one line after the other",
    },
    {
      expect = [[_G.frame_whole("📌 guide.txt")]],
      note = "the frame whole, the pin and the file in it",
    },
    {
      expect = [[_G.eq(#_G.floats(), 1) and _G.eq(_G.wins(), _G.wins_before)]],
      note = "no window beside it",
    },
    { keys = "2j", note = "a cursor move" },
    { settle = 2000 },
    {
      expect = [[_G.eq(#_G.floats(), 1) and _G.guide_rows() >= vim.o.lines - 8]],
      note = "does not close it",
    },
    { keys = "2k" },
    { keys = "F", note = "back" },
    {
      wait = [[_G.float() ~= nil and _G.guide_rows() == _G.ordinary]],
      note = "the ordinary hover again",
    },
    { expect = [[_G.eq(#_G.floats(), 1)]] },
    { expect = [[not pcall(_G.on_screen, "📌")]], note = "without the pin" },
    { keys = "q", note = "close it" },
    { wait = [[_G.float() == nil]] },
    { settle = 2000 },
    { expect = [[_G.same(_G.before, _G.state())]], note = "everything as before" },

    { keys = ":Hover show<CR>", note = "once more, closed out of zen" },
    { wait = [[_G.float() ~= nil]] },
    { keys = "F" },
    { wait = [[_G.guide_rows() > _G.ordinary]] },
    { keys = "q" },
    { wait = [[_G.float() == nil]] },
    { settle = 2000 },
    { expect = [[_G.same(_G.before, _G.state())]], note = "everything as before" },
    { keys = "F" },
    { expect = [[vim.g.own_f == 1]], note = "F is the reader's own again" },
  },
  manual = { "zen on a picture and a PDF page in a terminal that draws pictures" },
}
