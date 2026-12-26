-- Feature hover.mouse-trigger (TESTS/sheets/features.lua): with `trigger = { "mouse" }` the hover is about what the
-- mouse pointer rests on. Real pointer moves (nvim_input_mouse on the attached UI, 'mousemoveevent' on): the file
-- under the pointer opens while the text cursor stays where it is; on the float itself it stays; over other text,
-- behind the end of a line, on the number column, the status line and a closed fold nothing opens; a line in another
-- window is read in that window; a `<MouseMove>` mapping of the reader keeps running; beside "CursorHold" neither
-- takes the other's float.
local steps = {
  {
    lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
    vim.o.ruler = false
    vim.o.mouse = "a"
    vim.o.mousemoveevent = true
    vim.o.number = true
    _G.moves = 0
    vim.keymap.set("n", "<MouseMove>", function() _G.moves = _G.moves + 1 end)
    _G.sandbox()
    vim.fn.writefile({ "body of the target" }, _G.root .. "/target.txt")
    vim.fn.writefile({ "body of the other" }, _G.root .. "/other.txt")
    require("hover").enable({ trigger = { "mouse" }, delay_ms = 50, persist = false, auto_hover = { file = true } })
    _G.open("notes.txt", "see ./target.txt here", "plain words", "", "and ./other.txt", "folded one", "folded two")
    vim.cmd("5,6fold")
    vim.api.nvim_win_set_cursor(0, { 2, 3 })
    _G.win = vim.api.nvim_get_current_win()
    -- Move the pointer onto a byte column (1-based) of a line of a window.
    _G.point = function(win, lnum, col, off)
      local p = vim.fn.screenpos(win, lnum, col)
      assert(p.row > 0, "not on the screen")
      vim.api.nvim_input_mouse("move", "", "", 0, p.row - 1, p.col - 1 + (off or 0))
    end
    _G.cell = function(row, col) vim.api.nvim_input_mouse("move", "", "", 0, row, col) end]],
    note = "a note naming two files, the text cursor on the plain words",
  },
}

local function add(step)
  steps[#steps + 1] = step
end

local function opens(lua, text, note)
  add({ lua = lua, note = note })
  add({
    wait = ("_G.float_text():find(%q, 1, true) ~= nil"):format(text),
    timeout = 3000,
    note = note .. ": the hover opens",
  })
end

local function closes(lua, note)
  add({ lua = lua, note = note })
  add({ wait = [[_G.float() == nil]], timeout = 3000, note = note .. ": no float" })
end

---Point at `lua` while nothing is open: nothing may open.
local function nothing(lua, note)
  add({ lua = lua, note = note })
  add({ settle = 250 })
  add({ expect = [[_G.float() == nil]], note = note .. ": nothing opens" })
end

opens([[_G.point(_G.win, 1, 7)]], "body of the target", "the pointer on the path")
add({
  expect = [[_G.eq(vim.api.nvim_win_get_cursor(_G.win), { 2, 3 })]],
  note = "the text cursor has not moved",
})
add({ expect = [[_G.moves > 0]], note = "the reader's own <MouseMove> mapping ran" })
add({
  lua = [[local pos = vim.api.nvim_win_get_position(_G.float())
  _G.cell(pos[1] + 1, pos[2] + 2)]],
  note = "the pointer on the float itself",
})
add({ settle = 250 })
add({ expect = [[_G.float() ~= nil]], note = "it stays" })
closes([[_G.point(_G.win, 2, 2)]], "the pointer on other words")
nothing([[_G.point(_G.win, 2, 11, 6)]], "behind the end of a line")
nothing([[_G.cell(vim.fn.screenpos(_G.win, 1, 1).row - 1, 0)]], "on the number column")
nothing([[_G.cell(vim.o.lines - 2, 6)]], "on the status line")
nothing([[_G.point(_G.win, 5, 1)]], "on a closed fold")
opens([[_G.point(_G.win, 4, 8)]], "body of the other", "the pointer on the second path")
closes([[_G.point(_G.win, 2, 2)]], "and away")

-- another window
add({
  lua = [[vim.cmd("botright vnew")
  _G.right = vim.api.nvim_get_current_win()]],
  note = "an empty window beside the note, the reader in it",
})
opens(
  [[_G.point(_G.win, 1, 7)]],
  "body of the target",
  "the pointer over the window that is not current"
)
add({
  expect = [[_G.eq(vim.api.nvim_get_current_win(), _G.right)]],
  note = "the reader stays where they were",
})
closes([[_G.point(_G.right, 1, 1)]], "the pointer into the empty window")
add({ lua = [[vim.cmd("close")]] })

-- beside CursorHold
add({
  lua = [[vim.o.updatetime = 100
  require("hover").enable({ trigger = { "CursorHold", "mouse" }, delay_ms = 50, persist = false, auto_hover = { file = true } })
  vim.api.nvim_win_set_cursor(_G.win, { 2, 0 })]],
  note = "both triggers",
})
opens([[_G.point(_G.win, 1, 7)]], "body of the target", "pointer on a path, cursor on words")
add({ settle = 600 })
add({
  expect = [[_G.has(_G.float_text(), "body of the target")]],
  note = "CursorHold has not taken it",
})
add({ keys = "4G0fo", note = "the cursor onto the second path" })
add({
  wait = [[_G.float_text():find("body of the other", 1, true) ~= nil]],
  timeout = 3000,
  note = "the cursor's hover",
})
add({ lua = [[_G.point(_G.win, 2, 2)]], note = "the pointer over plain words" })
add({ settle = 300 })
add({
  expect = [[_G.has(_G.float_text(), "body of the other")]],
  note = "the pointer on nothing leaves the cursor's hover",
})

return {
  id = "hover.mouse-trigger",
  feature = "hover.mouse-trigger",
  title = 'hover.nvim: trigger = { "mouse" } shows what the pointer rests on, not the text cursor',
  engine = "rpc",
  sizes = { { rows = 24, cols = 80 } },
  steps = steps,
  manual = {
    "With a real mouse in a terminal that reports moves: rest on a path, slide onto the float and away, over two splits",
  },
}
