---@module 'hover.waiters'
--- Everybody who waits for one conversion, download or render.
---
--- The slow previewers start the work once per document. A question that arrives
--- while it runs gets the placeholder and waits with the others, and every one of
--- them is answered: whoever asked first is usually the one that can no longer
--- show it. `:Hover show` once more, or away from the link and back, is a new
--- request, and `hover` drops the answer to the old one. A render that is given
--- up because another page is asked for (`preview.shot`) answers nobody: what
--- waited for it has been replaced by that very question.
---
---@see hover.preview.office
---@see hover.preview.shot
---@see hover.preview.webpdf

local M = {}

---@class Hover.Waiter
---@field target Hover.Target
---@field opts Hover.PreviewOpts
---@field on_result fun(content: Hover.Content): nil

--- Answer all of them. Those who asked the same thing share one call of
--- `deliver`: a page is drawn once, not once for every `CursorHold` that came by
--- while the work ran. An error on the way to one of them is reported and the
--- others are still answered.
---@param waiters Hover.Waiter[]
---@param deliver fun(target: Hover.Target, opts: Hover.PreviewOpts, done: fun(content: Hover.Content))
---@return nil
function M.serve(waiters, deliver)
  ---@type { target: Hover.Target, opts: Hover.PreviewOpts, callbacks: function[] }[]
  local asked = {}
  for _, waiter in ipairs(waiters) do
    local same
    for _, question in ipairs(asked) do
      if
        vim.deep_equal(question.target, waiter.target)
        and vim.deep_equal(question.opts, waiter.opts)
      then
        same = question
        break
      end
    end
    if not same then
      same = { target = waiter.target, opts = waiter.opts, callbacks = {} }
      asked[#asked + 1] = same
    end
    same.callbacks[#same.callbacks + 1] = waiter.on_result
  end

  ---@param err any
  local function report(err)
    require("hover.notify").warn("a preview could not be shown: " .. tostring(err))
  end

  for _, question in ipairs(asked) do
    local answered = false
    local function done(content)
      answered = true
      for _, on_result in ipairs(question.callbacks) do
        local ok, err = pcall(on_result, content)
        if not ok then
          report(err)
        end
      end
    end
    local ok, err = pcall(deliver, question.target, question.opts, done)
    if not ok then
      report(err)
      if not answered then
        done({ lines = { "(the preview failed)" } })
      end
    end
  end
end

return M
