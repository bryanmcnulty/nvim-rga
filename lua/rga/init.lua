local M = {}

---Extra snacks picker options, set by `setup()`
---@type snacks.picker.Config|{}
M.opts = {}

-- ripgrep strips these BOMs and transcodes UTF-16 to UTF-8 before matching.
local BOMS = { ["\239\187\191"] = "utf-8", ["\255\254"] = "utf-16le", ["\254\255"] = "utf-16be" }

---Lines of a text file as ripgrep sees them, or nil if binary. Also returns whether it had a BOM.
---@param path string
---@param max integer? Stop after this many lines
---@return string[]?, boolean?
local function read(path, max)
	local f = io.open(path, "rb")
	if not f then
		return
	end
	local head = f:read(8192) or ""
	local bom, enc
	for b, e in pairs(BOMS) do
		if vim.startswith(head, b) then
			bom, enc = b, e
		end
	end
	local lines
	if enc and enc ~= "utf-8" then
		local text = vim.iconv((head .. f:read("*a")):sub(#bom + 1), enc, "utf-8")
		lines = text and vim.split(text, "\r?\n")
	elseif not head:find("%z") then
		lines = {}
		f:seek("set", bom and #bom or 0)
		for line in f:lines() do
			lines[#lines + 1] = (line:gsub("\r$", ""))
			if #lines == max then
				break
			end
		end
	end
	f:close()
	return lines, bom ~= nil
end

---"converted" if an rga adapter produced the matched text (PDF, docx, archives, HTML, ...):
---its line number then refers to rga-preproc output, so the file's own line won't match.
---"decoded" for text with a BOM, "text" otherwise.
---@param item snacks.picker.Item
local function kind(item)
	if not item.rga_kind then
		local util = require("snacks").picker.util
		util.resolve(item) -- sets item.line
		local lines, bom = read(util.path(item), item.pos[1])
		local line = lines and lines[item.pos[1]]
		-- prefix only: rga truncates long lines
		local found = line and vim.startswith(line, item.line:sub(1, 100))
		item.rga_kind = not found and "converted" or bom and "decoded" or "text"
	end
	return item.rga_kind
end

local function show(ctx, lines, ft)
	ctx.preview:set_lines(lines)
	ctx.preview:highlight({ ft = ft or "text" })
	ctx.preview:loc()
end

---@type snacks.picker.finder
local function finder(opts, ctx)
	-- snacks' grep finder, with `rga` in place of `rg`
	local proxy = setmetatable({
		opts = function(_, o)
			if o and o.cmd then
				o.cmd = "rga"
			end
			return ctx:opts(o)
		end,
	}, { __index = ctx })
	return require("snacks.picker.source.grep").grep(opts, proxy)
end

---@param ctx snacks.picker.preview.ctx
local function preview(ctx)
	local picker = require("snacks").picker
	local item, k = ctx.item, kind(ctx.item)
	if k == "text" then
		return picker.preview.file(ctx)
	end
	local path = picker.util.path(item)
	ctx.preview:reset()
	ctx.preview:set_title(vim.fn.fnamemodify(path, ":t"))
	if k == "decoded" then -- snacks' file preview would show raw bytes
		return show(ctx, read(path), vim.filetype.match({ filename = path }))
	end
	-- not preview.cmd(): it merges stderr, where rga-preproc logs the adapter name
	vim.system(
		{ "rga-preproc", path },
		{ text = true },
		vim.schedule_wrap(function(out)
			if ctx.preview.item ~= item then
				return
			elseif out.code ~= 0 then
				return ctx.preview:notify(out.stderr, "error")
			end
			show(ctx, vim.split(out.stdout, "\n"))
		end)
	)
end

---Jump to text matches; open converted files in the system viewer.
---@type snacks.picker.Action.fn
local function confirm(picker, item, action)
	if not (item and kind(item) == "converted") then
		return require("snacks").picker.actions.jump(picker, item, action)
	end
	picker:close()
	local _, err = vim.ui.open(require("snacks").picker.util.path(item))
	if err then
		vim.notify(err, vim.log.levels.ERROR)
	end
end

---Open the ripgrep-all picker
---@param opts snacks.picker.Config|{}?
function M.rga(opts)
	return require("snacks").picker.pick(vim.tbl_deep_extend("force", {
		title = "ripgrep-all",
		finder = finder,
		preview = preview,
		confirm = confirm,
		format = "file",
		regex = true,
		show_empty = true,
		live = true,
		supports_live = true,
	}, M.opts, opts or {}))
end

---@param opts snacks.picker.Config|{}?
function M.setup(opts)
	M.opts = opts or {}
end

return M
