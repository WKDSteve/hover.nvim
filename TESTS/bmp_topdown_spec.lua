-- TESTS/bmp_topdown_spec.lua -- a top-down BMP stores a negative height; it is the same picture size.

local media = require("hover.preview.media")

describe("media.pixel_size, BMP", function()
  local function le32(n)
    n = n % 0x100000000
    return string.char(
      n % 256,
      math.floor(n / 0x100) % 256,
      math.floor(n / 0x10000) % 256,
      math.floor(n / 0x1000000)
    )
  end

  local function bmp(width, height)
    local path = vim.fn.tempname() .. ".bmp"
    local f = assert(io.open(path, "wb"))
    f:write("BM" .. le32(0) .. le32(0) .. le32(54) .. le32(40) .. le32(width) .. le32(height))
    f:write(string.rep("\0", 28))
    f:close()
    return path
  end

  it("reads the height of a top-down bitmap", function()
    assert.same({ width = 320, height = 200 }, media.pixel_size(bmp(320, -200)))
  end)

  it("reads a bottom-up one as before", function()
    assert.same({ width = 320, height = 200 }, media.pixel_size(bmp(320, 200)))
  end)
end)
