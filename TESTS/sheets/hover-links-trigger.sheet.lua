-- Bare paths and commit ids off, no plugin registered: a markdown link still opens by itself, because hover reads link
-- syntax itself. With real keys and the real CursorHold:
--   * the cursor rests on the text of a link and the file it names opens;
--   * a buffer in which no link could open by itself has no trigger: a text file, a markdown buffer with `links` off or
--     with every type a link can be waiting for `:Hover show`;
--   * `:Hover links on` and `:Hover auto url`, typed later, reach the buffers opened before them.
-- hover.bindings-effects has the switch `links` with bare paths on, where the trigger is there for the paths.
local steps = {
  {
    lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
    dofile(vim.fn.getcwd() .. "/TESTS/sheets/_bindings.lua")
    require("hover").setup({ paths = { enabled = false }, git = { auto = false } })
    require("hover.bindings.autocmds").detach_all()
    require("hover").enable()
    vim.o.updatetime = 200
    _G.triggers = function()
      return #vim.tbl_filter(function(a)
        return (a.desc or ""):find("hover.nvim", 1, true) ~= nil
      end, vim.api.nvim_get_autocmds({ event = "CursorHold", buffer = 0 }))
    end
    _G.sandbox()
    vim.fn.writefile({ "guide line 01" }, _G.root .. "/guide.txt")
    _G.open("plain.txt", "see https://example.test/page here", "plain words")
    _G.open("notes.md", "see [the guide](guide.txt) here", "plain words")]],
    note = "bare paths and commit ids off, no other plugin; a text file and a note with a link",
  },
  { expect = [[not require("hover.registry").has_sources()]] },
}

local function add(step)
  steps[#steps + 1] = step
end

---Rest on `keys` and wait for a float with `text`, then leave it.
local function opens(keys, text, note)
  add({ keys = keys, note = note })
  add({
    wait = ("_G.float_text():find(%q, 1, true) ~= nil"):format(text),
    timeout = 3000,
    note = note .. ": the hover opens by itself",
  })
  add({ keys = "2G0", note = "away" })
  add({ wait = [[_G.float() == nil]] })
end

-- a file waits for `:Hover show` by default, pictures and PDFs do not: a link may be one, so the trigger is there
add({ keys = ":Hover auto file<CR>" })
opens("1G06l", "guide line 01", "the text of the link")
add({ expect = [[_G.eq(_G.triggers(), 1)]], note = "the note has its trigger" })

add({ keys = ":edit plain.txt<CR>" })
add({
  expect = [[_G.eq(_G.triggers(), 0)]],
  note = "a text file has none: nothing in it could open",
})
add({ keys = ":Hover links web on<CR>" })
add({ expect = [[_G.eq(_G.triggers(), 0)]], note = "nor with web links that wait to be asked for" })
add({ keys = ":Hover auto url<CR>" })
opens("1G05l", "example.test", "an address in the text file, once addresses open by themselves")

add({ keys = ":Hover links off<CR>" })
add({
  lua = [[_G.open("later.md", "see [the guide](guide.txt) here", "plain words")]],
  note = "a note opened with links off",
})
add({ expect = [[_G.eq(_G.triggers(), 0)]], note = "has no trigger" })
add({ keys = ":Hover links on<CR>" })
opens("1G06l", "guide line 01", "links on again, in the note opened before")

add({ keys = ":Hover auto none<CR>" })
add({ lua = [[_G.open("quiet.md", "see [the guide](guide.txt) here", "plain words")]] })
add({
  expect = [[_G.eq(_G.triggers(), 0)]],
  note = "no trigger where every type waits to be asked for",
})
add({ keys = ":Hover auto file<CR>" })
opens("1G06l", "guide line 01", "a file opens by itself again, in the note opened before")

return {
  id = "hover.links-trigger",
  title = "hover.nvim: a markdown link opens by itself with bare paths and commit ids off, and no buffer wakes for nothing",
  engine = "rpc",
  sizes = { { rows = 24, cols = 80 } },
  steps = steps,
}
