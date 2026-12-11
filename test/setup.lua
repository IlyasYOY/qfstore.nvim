vim.opt.runtimepath:prepend(vim.fn.getcwd())
vim.opt.swapfile = false
vim.opt.shadafile = "NONE"
vim.opt.undofile = false
vim.cmd.runtime "plugin/qfstore.lua"
