vim.api.nvim_create_user_command("Rga", function(args)
	require("rga").rga({ search = args.args })
end, { nargs = "?", desc = "Search with ripgrep-all" })
