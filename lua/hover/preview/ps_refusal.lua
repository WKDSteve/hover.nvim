---@module 'hover.preview.ps_refusal'
---@brief Says so when PowerShell refuses one of the helper scripts.
---@description
--- The Windows helpers are `.ps1` files run with `-File`, under the execution
--- policy of the machine: hover.nvim passes no policy switch. Under
--- `Restricted` (the default of Windows PowerShell on a client) and `AllSigned`
--- such a script does not run at all, and without a word the reader would only
--- see that the player opens on the wrong screen.
---
--- The message of PowerShell is translated (German Windows, for one), so only
--- the names it never translates are looked for: the exception category
--- `PSSecurityException` and the error id `UnauthorizedAccess`.

local M = {}

local reported = false

---Whether `stderr` is PowerShell refusing to run a script file.
---@param stderr string|nil
---@return boolean
function M.is_refusal(stderr)
  if type(stderr) ~= "string" then
    return false
  end
  if stderr:find("PSSecurityException", 1, true) then
    return true
  end
  -- A script's own `UnauthorizedAccessException,...` is not a refusal.
  return stderr:find("FullyQualifiedErrorId%s*:%s*UnauthorizedAccess%f[^%a,]") ~= nil
end

---Warn once per session when `result` is such a refusal. Safe in a luv callback.
---@param result { code?: integer, stderr?: string }|nil
---@return boolean refused
function M.check(result)
  if not result or result.code == 0 or not M.is_refusal(result.stderr) then
    return false
  end
  if not reported then
    reported = true
    vim.schedule(function()
      require("hover.notify").warn(
        "PowerShell refused to run a helper script: the execution policy of this machine does "
          .. "not allow it (Restricted and AllSigned refuse local, unsigned scripts). "
          .. "hover.nvim does not bypass the policy, so a video player is not placed on the "
          .. "screen of the terminal."
      )
    end)
  end
  return true
end

---For specs: report again.
---@return nil
function M.reset()
  reported = false
end

return M
