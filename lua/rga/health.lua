local rga_hint = {
	"macOS: brew install rga | Windows: choco install ripgrep-all, or scoop install rga",
	"Linux: pacman -S ripgrep-all, or cargo install ripgrep-all",
	"Or a release binary: https://github.com/phiresky/ripgrep-all/releases",
}

-- Optional tools used by rga adapters: { executable, file types, install hint }
local tools = {
	{ "pdftotext", "PDF", "apt install poppler-utils | brew/pacman/choco install poppler" },
	{ "pandoc", "docx/epub/odt/html", "apt/brew/pacman/choco install pandoc" },
	{ "ffmpeg", "audio/video metadata", "apt/brew/pacman/choco install ffmpeg" },
}

return {
	check = function()
		vim.health.start("rga")
		for _, exe in ipairs({ "rga", "rga-preproc" }) do
			if vim.fn.executable(exe) == 1 then
				vim.health.ok("Found " .. vim.fn.exepath(exe))
			else
				vim.health.error(exe .. " not found", rga_hint)
			end
		end
		if not pcall(require, "snacks.picker") then
			vim.health.error("snacks.picker not found", 'Add "folke/snacks.nvim" to dependencies')
		end
		for _, t in ipairs(tools) do
			if vim.fn.executable(t[1]) == 1 then
				vim.health.ok(("Found %s (%s)"):format(t[1], t[2]))
			else
				vim.health.warn(("%s not found: %s files won't be searched"):format(t[1], t[2]), t[3])
			end
		end
	end,
}
