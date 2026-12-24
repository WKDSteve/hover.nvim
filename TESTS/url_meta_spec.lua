---@diagnostic disable: need-check-nil
-- TESTS/url_meta_spec.lua -- the page's <title> and <meta name="description"> are HTML text: character references are
-- resolved and a percent sign is just a percent sign. The network is a stand-in for `lib.nvim.net.curl`.

local cache = require("hover.cache")
local url = require("hover.preview.url")

describe("hover.preview.url title and description", function()
  local saved, body

  before_each(function()
    saved = package.loaded["lib.nvim.net.curl"]
    package.loaded["lib.nvim.net.curl"] = {
      fetch_raw = function(_, _, callback)
        callback(true, {
          status = 200,
          status_text = "OK",
          headers = { ["content-type"] = "application/xhtml" },
          body = body,
        })
      end,
    }
    url.reset()
    cache.reset()
  end)

  after_each(function()
    package.loaded["lib.nvim.net.curl"] = saved
    url.reset()
    cache.reset()
  end)

  ---@return string[]
  local function fetched()
    local content
    url.fetch(
      { type = "url", raw = "https://example.com/a", url = "https://example.com/a" },
      { max_lines = 20 },
      function(c)
        content = c
      end
    )
    return content.lines
  end

  it("resolves character references in both", function()
    body = "<head><title>Tom &amp; Jerry &#8212; &lt;1&gt;</title>"
      .. '<meta name="description" content="A &quot;quoted&quot; word"></head>'
    local lines = fetched()
    assert.same("Tom & Jerry — <1>", lines[2])
    assert.same('A "quoted" word', lines[3])
  end)

  it("leaves percent sequences as written", function()
    body = "<head><title>Encode a space as %20</title>"
      .. '<meta name="description" content="100%25 sure"></head>'
    local lines = fetched()
    assert.same("Encode a space as %20", lines[2])
    assert.same("100%25 sure", lines[3])
  end)

  it("keeps an apostrophe inside a double-quoted description", function()
    body = '<head><meta name="description" content="It\'s the user\'s guide"></head>'
    assert.same("It's the user's guide", fetched()[2])
    -- the last answer is kept per link
    url.reset()
    body = "<head><meta content='Say \"hi\"' name='description'></head>"
    assert.same('Say "hi"', fetched()[2])
  end)

  it("takes the content of the description tag, not of an earlier meta", function()
    body = '<head><meta content="width=device-width" name="viewport">'
      .. '<meta content="a > b" name="description"></head>'
    assert.same("a > b", fetched()[2])
  end)

  it("survives a character reference outside Unicode", function()
    body = "<head><title>a&#99999999999;b&#xFFFFFFFFFF;c</title></head>"
    assert.same("abc", fetched()[2])
    url.reset()
    assert.same({ "xy" }, url.page_text("<body><p>x&#4294967296;y</p></body>", {}))
  end)
end)
