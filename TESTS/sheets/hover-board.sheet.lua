-- Hand check: the board, `:Hover dashboard`, read off the drawn screen at 80 and 140 columns.
--   * the frame is whole, on every row and with the title in it, also after scrolling;
--   * the mode, every switch and every type that opens by itself has a row with its command, and no row is cut: the
--     sheet walks the board with <Tab> and reads the row under the cursor from the screen, not from the buffer;
--   * the command of a row, typed, moves the switch of that row; <CR> on the row moves it back.
-- hover.bindings-switches opens the board and has its snapshot at 80x24, status_view_spec.lua the rows of the buffer.
return {
  id = "hover.board",
  feature = "hover.board",
  title = "hover.nvim: the board draws the mode and every switch with its command, its frame whole, at 80 and 140 columns",
  engine = "rpc",
  sizes = { { rows = 24, cols = 80 }, { rows = 50, cols = 140 } },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
      dofile(vim.fn.getcwd() .. "/TESTS/sheets/_screen.lua")
      dofile(vim.fn.getcwd() .. "/TESTS/sheets/_bindings.lua")
      -- `y` writes the + register: one of this editor, never the system's
      local held = { {}, "v" }
      local function take(lines, kind) held = { lines, kind } end
      local function give() return held end
      vim.g.clipboard = { name = "sheet", copy = { ["+"] = take, ["*"] = take }, paste = { ["+"] = give, ["*"] = give } }
      _G.sandbox()
      _G.open("notes.md", "# Notes", "", "plain text")

      ---The row of the screen the cursor of the board is on, between the sides of the frame.
      _G.row_here = function()
        vim.cmd.redraw()
        local at = vim.api.nvim_win_get_position(0)
        local row = at[1] + 2 + vim.fn.winline() -- the frame, the winbar
        local cells = {}
        for col = at[2] + 2, at[2] + 1 + vim.api.nvim_win_get_width(0) do
          cells[#cells + 1] = vim.fn.screenstring(row, col)
        end
        return (table.concat(cells):gsub("%s+$", ""))
      end

      ---What the board has to list, in its order: a pattern-free label, the state, the command.
      _G.wanted = function()
        local status = require("hover").status()
        local out = { { "everything", nil, ":Hover all" }, { "mode", status.mode, ":Hover mode" } }
        for _, s in ipairs(status.switches) do
          out[#out + 1] = { s.label, s.enabled and "on" or nil, ":Hover " .. table.concat(s.route, " ") }
        end
        for _, a in ipairs(status.auto) do
          out[#out + 1] = { a.name, a.enabled and "on" or "off", ":Hover auto " .. a.name }
        end
        return out
      end

      ---Walk the board from its first row with <Tab>, as a reader does, and compare each drawn row.
      _G.walk = function()
        vim.api.nvim_win_set_cursor(0, { 1, 0 })
        local tab = vim.api.nvim_replace_termcodes("<Tab>", true, false, true)
        local wanted = _G.wanted()
        for i, want in ipairs(wanted) do
          vim.api.nvim_feedkeys(tab, "xt", false)
          local row = _G.row_here()
          local label, state, route = want[1], want[2], want[3]
          _G.has(row, " " .. label .. " ")
          if state then _G.has(row, " " .. state .. " ") end
          if row:sub(-#route - 1) ~= " " .. route then
            error(("row %d ends otherwise than with %q: %q"):format(i, route, row), 0)
          end
          _G.frame_whole("hover")
        end
        return #wanted > 15
      end]],
      note = "hover.nvim as the nvim config sets it up; readers of the drawn screen",
    },
    { keys = ":Hover dashboard<CR>", note = "the board" },
    { wait = [[_G.float() ~= nil]] },
    { steady = 300 },
    { expect = [[_G.eq(#_G.floats(), 1)]] },
    { expect = [[_G.frame_whole("hover")]], note = "the frame is whole" },
    { expect = [[_G.on_screen("? Keys")]], note = "the legend names the key for the keys" },
    {
      expect = [[_G.walk()]],
      timeout = 20000,
      note = "the mode and every switch, each row with its whole command",
    },

    -- a row and its command are one thing: the row of `:Hover links web`
    {
      lua = [[vim.fn.cursor(1, 1); vim.fn.search([=[:Hover links web$]=], "cW")]],
      note = "the row of links web",
    },
    {
      expect = [[_G.has(_G.row_here(), "○") and _G.has(_G.row_here(), " off ")]],
      note = "drawn as off",
    },
    { keys = "y", note = "take its command" },
    { keys = "q" },
    { wait = [[_G.float() == nil]], note = "the board is closed" },
    { expect = [[_G.eq(vim.fn.getreg('"'), ":Hover links web")]] },
    {
      keys = ':<C-r>"<Home><Del><CR>',
      note = "the command as it was taken, put on the command line",
    },
    { expect = [[_G.sw("web")]] },
    { keys = ":Hover dashboard<CR>" },
    { wait = [[_G.float() ~= nil]] },
    { lua = [[vim.fn.cursor(1, 1); vim.fn.search([=[:Hover links web$]=], "cW")]] },
    {
      expect = [[_G.has(_G.row_here(), "●") and _G.has(_G.row_here(), " on ")]],
      note = "drawn as on",
    },
    { keys = "<CR>", note = "<CR> on the row" },
    { expect = [[not _G.sw("web")]], note = "takes it back" },
    {
      expect = [[_G.has(_G.row_here(), "○") and _G.has(_G.row_here(), " off ")]],
      note = "and draws it so",
    },
    { expect = [[_G.frame_whole("hover")]], note = "the frame after the redraw" },
    { keys = "q" },
    { wait = [[_G.float() == nil]] },
  },
  judge = { "The board reads well: columns aligned, colours telling on from off" },
}
