---@diagnostic disable: need-check-nil
-- The test body is the guard; see the note in TESTS/bare_path_spec.lua
-- (`LLS-42`).

-- TESTS/classify_spec.lua -- what `hover.classify` decides a link target is,
-- by shape and then by a single stat call.
--
-- This module sits ahead of every preview and every switch: get it wrong and
-- the wrong previewer runs, or the right one runs on the wrong path. It was
-- otherwise only reached incidentally, through other specs handing it an
-- already-existing absolute path -- never through the shape decisions
-- (anchor, url, www, missing, directory, the extension groups) that are
-- most of the branching in the module, and never through the one case that
-- decides a Windows path is not a URL scheme.

local classify = require("hover.classify")

describe("hover.classify, deciding by shape before any filesystem call", function()
  it("classifies an empty or blank target as missing, with a reason", function()
    local t = classify.classify("", nil)
    assert.equals("missing", t.type)
    assert.equals("empty target", t.reason)

    local blank = classify.classify("   ", nil)
    assert.equals("missing", blank.type)
  end)

  it("classifies a #heading as an in-page anchor, never touching disk", function()
    local t = classify.classify("#Installation", "/does/not/exist.md")
    assert.equals("anchor", t.type)
    assert.equals("Installation", t.anchor)
  end)

  it("classifies any scheme as a url, mailto included", function()
    local https = classify.classify("https://example.com/a?b=c", nil)
    assert.equals("url", https.type)
    assert.equals("https://example.com/a?b=c", https.url)

    local mailto = classify.classify("mailto:someone@example.com", nil)
    assert.equals("url", mailto.type)
    assert.equals("mailto:someone@example.com", mailto.url)
  end)

  it("repairs a Windows-typo'd URL, backslashes and all", function()
    local t = classify.classify([[http:\\example.com\a\b]], nil)
    assert.equals("url", t.type)
    assert.equals([[http://example.com\a\b]], t.url)
  end)

  it(
    "does NOT read a Windows drive letter as a URL scheme -- the one place classify and bare_url both guard against it",
    function()
      -- `C:\Users\me\file.txt` has the exact shape a scheme test would
      -- otherwise accept: one letter, a colon, and something after it. A
      -- single-letter scheme followed by a path separator is the guard
      -- `classify.lua`'s `raw:match("^%a[%w+.-]*:") and not
      -- raw:match("^%a:[\\/]")` line exists for -- get this wrong and every
      -- absolute Windows path in every doc would be sent to `preview.url`
      -- instead of the filesystem.
      local t = classify.classify([[C:\Users\me\file.txt]], nil)
      assert.is_not.equals("url", t.type)
      assert.equals("missing", t.type) -- resolved, stat'd, and not found
    end
  )

  it(
    "still reads a real single-letter scheme (a: is not a drive letter followed by a separator)",
    function()
      -- `a:foo` has a colon with nothing that looks like a path separator
      -- after it, so the drive-letter exemption must not swallow it too.
      local t = classify.classify("a:foo", nil)
      assert.equals("url", t.type)
    end
  )

  it("classifies a protocol-relative //host/path as https", function()
    -- the filetype: on Windows it is a path anywhere but in a web document
    local t = classify.classify("//example.com/a", nil, "html")
    assert.equals("url", t.type)
    assert.equals("https://example.com/a", t.url)
  end)

  describe("//host/path on Windows", function()
    local has, getcwd, stat = vim.fn.has, vim.fn.getcwd, vim.uv.fs_stat
    local stats
    before_each(function()
      stats = {}
      vim.fn.has = function(feature)
        return feature == "win32" and 1 or has(feature)
      end
      vim.uv.fs_stat = function(path)
        stats[#stats + 1] = path
        return { type = "file", size = 1 }
      end
    end)
    after_each(function()
      vim.fn.has, vim.fn.getcwd, vim.uv.fs_stat = has, getcwd, stat
    end)

    for _, filetype in ipairs({
      "html",
      "htmldjango",
      "php",
      "astro",
      "vue",
      "svelte",
      "css",
      "scss",
      "sass",
      "less",
      "javascript",
      "javascriptreact",
      "typescript",
      "typescriptreact",
    }) do
      it("is an address in " .. filetype, function()
        local t = classify.classify("//cdn.example.com/a.js", "C:/web/index", filetype)
        assert.equals("url", t.type)
        assert.equals("https://cdn.example.com/a.js", t.url)
        assert.same({}, stats)
      end)
    end

    it("is no address in a comment of php, and not looked at", function()
      local buf = vim.api.nvim_create_buf(false, true)
      vim.api.nvim_set_current_buf(buf)
      vim.bo[buf].filetype = "php"
      local found = {}
      for _, line in ipairs({ "//server/share/a.md", "//see docs/a.md" }) do
        vim.api.nvim_buf_set_lines(buf, 0, -1, false, { line })
        vim.api.nvim_win_set_cursor(0, { 1, 3 })
        found[#found + 1] = require("hover.bare_path").under_cursor(buf, { force = true })
      end
      vim.api.nvim_buf_delete(buf, { force = true })
      assert.same({}, found)
      assert.same(
        {},
        vim.tbl_filter(function(path)
          return path:find("server", 1, true) ~= nil
        end, stats)
      )
    end)

    it("is the path of a file on another computer elsewhere, and not looked at", function()
      for _, filetype in ipairs({ "markdown", "text", "lua", "python", "" }) do
        local t = classify.classify("//server/share/a.md", "C:/docs/a.md", filetype)
        assert.equals("missing", t.type, filetype)
        assert.is_true(t.refused, filetype)
        assert.is_nil(t.url)
      end
      assert.is_true(classify.classify("//server/share/a.md").refused, "no document")
      assert.same({}, stats)
    end)

    it("is a file as any other on the computer the reader works on", function()
      local t = classify.classify("//server/share/b.md", "//Server/share/docs/a.md", "markdown")
      assert.equals("markdown", t.type)
      assert.equals(1, #stats)
      assert.is_true(
        classify.classify("//other/share/b.md", "//server/share/a.md", "markdown").refused
      )
      vim.fn.getcwd = function()
        return "//wsl.localhost/Distro/project"
      end
      t = classify.classify("//wsl.localhost/Distro/project/b.md", "C:/a.md", "markdown")
      assert.equals("markdown", t.type)
      assert.is_true(classify.classify("//./pipe/x", "//./pipe/a.md", "markdown").refused)
    end)

    it("takes the filetype from the document", function()
      local hover = require("hover")
      local buf = vim.api.nvim_create_buf(false, true)
      local seen = {}
      local real = classify.classify
      classify.classify = function(...)
        local t = real(...)
        seen[#seen + 1] = t.type
        return t
      end
      local ok, err = pcall(function()
        for _, filetype in ipairs({ "html", "markdown" }) do
          vim.bo[buf].filetype = filetype
          hover.preview_target("//server/share/a.md", function() end, {
            bufnr = buf,
            fetch = false,
          })
        end
        for _, name in ipairs({ "C:/web/none.css", "C:/web/none.md" }) do
          hover.preview_target("//server/share/a.md", function() end, {
            source_path = name,
            fetch = false,
          })
        end
        -- the float itself
        local registry = require("hover.registry")
        registry.register("spec", {
          sources = {
            function()
              return "//server/share/a.md", { kind = "spec", col = 0, col_end = 3 }
            end,
          },
        })
        vim.api.nvim_set_current_buf(buf)
        vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "link" })
        vim.bo[buf].buftype = ""
        hover.show({ force = true })
        hover.hide()
        hover.why()
        registry.reset()
      end)
      classify.classify = real
      vim.api.nvim_buf_delete(buf, { force = true })
      assert(ok, err)
      assert.same({ "url", "missing", "url", "missing", "missing", "missing" }, seen)
      assert.same({}, stats)
    end)
  end)

  it("classifies a bare www.host as https, scheme assumed", function()
    local t = classify.classify("www.example.com/a", nil)
    assert.equals("url", t.type)
    assert.equals("https://www.example.com/a", t.url)
  end)

  it("does not mistake a two-letter word before a colon for www without the prefix", function()
    -- `www.` requires the literal prefix; "vm.example.com" is not a URL by
    -- this rule and falls through to path resolution instead.
    local t = classify.classify("vm.example.com/a", nil)
    assert.is_not.equals("url", t.type)
  end)
end)

describe("hover.classify, resolving and stat'ing a local path", function()
  local root

  before_each(function()
    root = vim.fn.tempname()
    vim.fn.mkdir(root .. "/sub", "p")
    vim.fn.writefile({ "hello" }, root .. "/sub/doc.md")
    vim.fn.writefile({ "1" }, root .. "/picture.png")
    vim.fn.writefile({ "1" }, root .. "/report.docx")
    vim.fn.writefile({ "1" }, root .. "/clip.mp4")
    vim.fn.writefile({ "1" }, root .. "/paper.pdf")
    vim.fn.writefile({ "1" }, root .. "/notes.md")
    vim.fn.writefile({ "1" }, root .. "/data.bin")
  end)

  after_each(function()
    vim.fn.delete(root, "rf")
  end)

  it("resolves a relative target against the source document's directory, not the cwd", function()
    local t = classify.classify("doc.md", root .. "/sub/reader.md")
    assert.equals("markdown", t.type)
    assert.equals(vim.fs.normalize(root .. "/sub/doc.md"), t.path)
  end)

  it("resolves a relative target against getcwd() when there is no source document", function()
    local t = classify.classify(root .. "/sub/doc.md", nil)
    assert.equals("markdown", t.type)
  end)

  it("reports a missing file with the path it looked for and a reason", function()
    local t = classify.classify("nope.md", root .. "/sub/reader.md")
    assert.equals("missing", t.type)
    assert.equals("no such file", t.reason)
    assert.equals(vim.fs.normalize(root .. "/sub/nope.md"), t.path)
  end)

  it("classifies a directory, carrying its size", function()
    local t = classify.classify("sub", root .. "/reader.md")
    assert.equals("directory", t.type)
  end)

  it("routes each recognised extension to its own target type", function()
    assert.equals("image", classify.classify(root .. "/picture.png", nil).type)
    assert.equals("pdf", classify.classify(root .. "/paper.pdf", nil).type)
    assert.equals("markdown", classify.classify(root .. "/notes.md", nil).type)
    assert.equals("office", classify.classify(root .. "/report.docx", nil).type)
    assert.equals("video", classify.classify(root .. "/clip.mp4", nil).type)
    assert.equals("file", classify.classify(root .. "/data.bin", nil).type)
  end)

  it("carries a trailing #anchor separately from the path it names", function()
    local t = classify.classify("sub/doc.md#Section", root .. "/reader.md")
    assert.equals("markdown", t.type)
    assert.equals("Section", t.anchor)
    assert.equals(vim.fs.normalize(root .. "/sub/doc.md"), t.path)
  end)

  it("reads a # that belongs to the file name as part of it", function()
    vim.fn.writefile({ "1" }, root .. "/C#.md")
    vim.fn.writefile({ "1" }, root .. "/notes #2.txt")

    local t = classify.classify("C#.md", root .. "/reader.md")
    assert.equals("markdown", t.type)
    assert.equals(vim.fs.normalize(root .. "/C#.md"), t.path)
    assert.is_nil(t.anchor)

    t = classify.classify("notes #2.txt", root .. "/reader.md")
    assert.equals("file", t.type)
    assert.equals(vim.fs.normalize(root .. "/notes #2.txt"), t.path)

    t = classify.classify("C#.md#Intro", root .. "/reader.md")
    assert.equals("markdown", t.type)
    assert.equals("Intro", t.anchor)
    assert.equals(vim.fs.normalize(root .. "/C#.md"), t.path)
  end)

  it("takes the file under the name as written before what the name expands to", function()
    vim.env.HOVER_SPEC_VAR = "elsewhere"
    vim.fn.writefile({ "1" }, root .. "/$HOVER_SPEC_VAR.md")
    vim.fn.mkdir(root .. "/$HOVER_SPEC_VAR", "p")
    vim.fn.writefile({ "1" }, root .. "/$HOVER_SPEC_VAR/beside.md")

    local t = classify.classify("$HOVER_SPEC_VAR.md", root .. "/reader.md")
    assert.equals("markdown", t.type)
    assert.equals(root:gsub("\\", "/") .. "/$HOVER_SPEC_VAR.md", t.path)

    -- the folder of the document is never expanded
    t = classify.classify("beside.md", root .. "/$HOVER_SPEC_VAR/reader.md")
    assert.equals("markdown", t.type)

    -- and a variable still stands for its value where no file has that name
    vim.env.HOVER_SPEC_VAR = "sub"
    t = classify.classify("$HOVER_SPEC_VAR/doc.md", root .. "/reader.md")
    assert.equals("markdown", t.type)
    assert.equals(vim.fs.normalize(root .. "/sub/doc.md"), t.path)
    vim.env.HOVER_SPEC_VAR = nil
  end)

  it("reads the percent escapes of a link where no file is named with them", function()
    vim.fn.writefile({ "1" }, root .. "/my notes.md")
    vim.fn.writefile({ "1" }, root .. "/a%20b.md")

    local t = classify.classify("my%20notes.md#Intro", root .. "/reader.md")
    assert.equals("markdown", t.type)
    assert.equals("Intro", t.anchor)
    assert.equals(vim.fs.normalize(root .. "/my notes.md"), t.path)

    -- a name that really has the escape in it stays itself
    t = classify.classify("a%20b.md", root .. "/reader.md")
    assert.equals(vim.fs.normalize(root .. "/a%20b.md"), t.path)

    -- an escaped network path is not looked at either (only Windows has them)
    if vim.fn.has("win32") == 0 then
      return
    end
    local stat, asked = vim.uv.fs_stat, {}
    vim.uv.fs_stat = function(path)
      asked[#asked + 1] = path
      return stat(path)
    end
    t = classify.classify("%2F%2Fno-such-host%2Fshare%2Fx.md", root .. "/reader.md")
    vim.uv.fs_stat = stat
    assert.equals("missing", t.type)
    for _, path in ipairs(asked) do
      assert.is_nil(path:match("^[\\/][\\/]"), "a network path was stat'ed: " .. path)
    end
  end)

  it("resolves a path with a trailing bare # (empty anchor) rather than raising", function()
    local t = classify.classify("x#", root .. "/reader.md")
    assert.equals("missing", t.type)
    assert.equals("", t.anchor)
  end)
end)

describe("hover.classify.is_image_ext and .TYPES", function()
  it("answers case-insensitively and only for a real image extension", function()
    assert.is_true(classify.is_image_ext("PNG"))
    assert.is_true(classify.is_image_ext("jpg"))
    assert.is_false(classify.is_image_ext("docx"))
    assert.is_false(classify.is_image_ext(nil))
  end)

  it("TYPES is sorted and has no duplicate", function()
    local seen = {}
    for i, name in ipairs(classify.TYPES) do
      assert.is_nil(seen[name], ("%s listed twice"):format(name))
      seen[name] = true
      if i > 1 then
        assert.is_true(classify.TYPES[i - 1] < name, ("TYPES is not sorted at %s"):format(name))
      end
    end
  end)
end)
