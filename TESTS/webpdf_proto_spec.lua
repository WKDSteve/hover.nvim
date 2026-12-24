---@diagnostic disable: need-check-nil
-- TESTS/webpdf_proto_spec.lua -- the PDF download follows redirects to http(s) only, like the fetch before it. Nothing is
-- downloaded; `vim.system` is a stand-in that keeps the argv.

local webpdf = require("hover.preview.webpdf")

describe("hover.preview.webpdf, the download command", function()
  local saved_system, saved_executable, argv

  before_each(function()
    saved_system = vim.system
    saved_executable = vim.fn.executable
    vim.system = function(cmd)
      argv = cmd
      return {}
    end
    vim.fn.executable = function()
      return 1
    end
    webpdf.reset()
  end)

  after_each(function()
    webpdf.reset()
    vim.system = saved_system
    vim.fn.executable = saved_executable
  end)

  it("holds the request and every redirect to http and https", function()
    local url = "https://proto.example/" .. vim.uv.hrtime() .. ".pdf"
    webpdf.preview(
      { type = "url", raw = url, url = url },
      { headers = { ["content-type"] = "application/pdf", ["content-length"] = "1000" } },
      { url_pdf_max_bytes = 25000000, url_pdf_cache_days = 0 },
      function() end
    )
    local text = table.concat(argv, " ")
    assert.is_truthy(text:find("--proto =http,https", 1, true), text)
    assert.is_truthy(text:find("--proto-redir =http,https", 1, true), text)
  end)
end)
