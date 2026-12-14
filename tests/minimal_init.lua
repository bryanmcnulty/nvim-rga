-- Test runtime: this plugin, plenary.nvim and snacks.nvim. Missing dependencies are cloned into
-- .deps/ with git, so tests run on any OS without make; PLENARY_DIR/SNACKS_DIR override the paths.
local root = vim.fs.normalize(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h"))

---Path to the `repo` checkout (`vim.env[env]`, or .deps/<name>), cloned if missing.
---@param env string
---@param repo string "owner/name" on GitHub
---@return string
local function dep(env, repo)
	local dir = vim.env[env] or (root .. "/.deps/" .. vim.fs.basename(repo))
	if not vim.uv.fs_stat(dir) then
		local out = vim.system({ "git", "clone", "--depth", "1", "https://github.com/" .. repo, dir }):wait()
		assert(out.code == 0, "cloning " .. repo .. " failed:\n" .. (out.stderr or ""))
	end
	return dir
end

vim.opt.rtp:prepend(root)
vim.opt.rtp:prepend(dep("PLENARY_DIR", "nvim-lua/plenary.nvim"))
vim.opt.rtp:prepend(dep("SNACKS_DIR", "folke/snacks.nvim"))
vim.opt.swapfile = false

-- Started with --noplugin, so load plugin scripts explicitly.
vim.cmd.runtime("plugin/plenary.vim")
vim.cmd.runtime("plugin/rga.lua")
require("snacks").setup({ picker = { enabled = true } })
