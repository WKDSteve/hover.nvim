-- TESTS/sheets/_screen.lua -- the drawn screen as text, for the sheets that look at it. Not a sheet; a sheet's first
-- step runs it with `dofile` after _helpers.lua.

---The screen, one string per row, as drawn.
---@return string[]
function _G.screen_rows()
  vim.cmd.redraw()
  local rows = {}
  for row = 1, vim.o.lines do
    local cells = {}
    for col = 1, vim.o.columns do
      cells[col] = vim.fn.screenstring(row, col)
    end
    rows[row] = table.concat(cells)
  end
  return rows
end

---Whether `text` stands within one row of the screen, or an error that shows the screen.
---@param text string
---@return boolean
function _G.on_screen(text)
  local rows = _G.screen_rows()
  for _, row in ipairs(rows) do
    if row:find(text, 1, true) then
      return true
    end
  end
  error(("no %q on the screen:\n%s"):format(text, table.concat(rows, "\n")), 0)
end

---Every floating window.
---@return integer[]
function _G.floats()
  return vim.tbl_filter(function(w)
    return vim.api.nvim_win_get_config(w).relative ~= ""
  end, vim.api.nvim_list_wins())
end

---The frame of the one float, read off the screen: four corners, both sides on every row, a closed bottom edge and a
---top edge with nothing but the title in it. An error names the cell that is something else.
---@param title string  what the top edge has to hold
---@return boolean
function _G.frame_whole(title)
  vim.cmd.redraw()
  local win = assert(_G.float(), "no float")
  local pos = vim.api.nvim_win_get_position(win)
  local top, left = pos[1] + 1, pos[2] + 1
  local bottom = top + vim.api.nvim_win_get_height(win) + 1
  local right = left + vim.api.nvim_win_get_width(win) + 1
  local function cell(row, col, want)
    local got = vim.fn.screenstring(row, col)
    if got ~= want then
      error(
        ("cell %d,%d is %q, wanted %q (%d,%d to %d,%d on %dx%d)"):format(
          row,
          col,
          got,
          want,
          top,
          left,
          bottom,
          right,
          vim.o.columns,
          vim.o.lines
        ),
        0
      )
    end
  end
  cell(top, left, "╭")
  cell(top, right, "╮")
  cell(bottom, left, "╰")
  cell(bottom, right, "╯")
  for row = top + 1, bottom - 1 do
    cell(row, left, "│")
    cell(row, right, "│")
  end
  local edge = {}
  for col = left + 1, right - 1 do
    cell(bottom, col, "─")
    edge[#edge + 1] = vim.fn.screenstring(top, col)
  end
  local rest = table.concat(edge):gsub(vim.pesc(title), "", 1):gsub("─", "")
  _G.has(table.concat(edge), title)
  if vim.trim(rest) ~= "" then
    error(("the top edge holds %q besides the title"):format(rest), 0)
  end
  return true
end
