return {
	check = function()
		vim.health.start("rga")
		for _, exe in ipairs({ "rga", "rga-preproc" }) do
			if vim.fn.executable(exe) == 1 then
				vim.health.ok("Found " .. vim.fn.exepath(exe))
			else
				vim.health.error(exe .. " not found", "Install https://github.com/phiresky/ripgrep-all")
			end
		end
		if not pcall(require, "snacks.picker") then
			vim.health.error("snacks.picker not found", 'Add "folke/snacks.nvim" to dependencies')
		end
	end,
}
