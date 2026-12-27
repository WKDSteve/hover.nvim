-- Registers `:Hover` and nothing else.
--
-- The command has to exist before `setup()` runs, for one reason: `:Hover
-- mode auto` must be reachable from a session where nothing turned the hover
-- on -- which is exactly the session someone typing it is in. Everything the
-- command can actually do still goes through `hover.enable()`/`setup()`.
--
-- No autocmd, no keymap, no preview machinery: this file must stay cheap,
-- because it runs at startup in every session whether or not the hover is
-- ever used. `hover.bindings.usrcmds` only requires the composer.
--
-- `vim.g.loaded_hover` set by the user (before this file runs) means: no
-- `:Hover` at all, not from here and not from `enable()`/`setup()`.
if vim.g.loaded_hover then
  return
end
vim.g.loaded_hover = true
-- `loaded_hover` alone cannot say who set it; this records that this file did.
vim.g.hover_plugin_loaded = true

pcall(function()
  require("hover.bindings.usrcmds").setup()
end)
