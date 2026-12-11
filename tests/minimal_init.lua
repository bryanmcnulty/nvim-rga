-- Test runtime: this plugin, plenary.nvim and snacks.nvim (paths set by the Makefile).
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
vim.opt.rtp:prepend(root)
vim.opt.rtp:prepend(vim.env.PLENARY_DIR or (root .. "/.deps/plenary.nvim"))
vim.opt.rtp:prepend(vim.env.SNACKS_DIR or (root .. "/.deps/snacks.nvim"))
vim.opt.swapfile = false

-- Started with --noplugin, so load plugin scripts explicitly.
vim.cmd.runtime("plugin/plenary.vim")
vim.cmd.runtime("plugin/rga.lua")
require("snacks").setup({ picker = { enabled = true } })
