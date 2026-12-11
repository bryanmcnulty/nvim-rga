---ripgrep-all picker for snacks.nvim. Public API: `rga()` and `setup()`.
---@class Rga
local M = {}

---Options for `rga()` and `setup()`: any snacks grep picker option, plus rga flags
---@class Rga.Config: snacks.picker.grep.Config
---@field accurate boolean? `--rga-accurate`: match files by mime type instead of extension (slower)
---@field nocache boolean? `--rga-no-cache`: don't cache extracted text
---@field adapters string[]? `--rga-adapters`: adapters to use, in descending priority. "+name" adds one, "-name" removes one
---@field config_file string? `--rga-config-file`: ripgrep-all config file, `~` is expanded
---@field rga_args string[]? Internal: the flags above as rga arguments, set by `rga()`

---How a match relates to the file on disk, see `kind()`
---@alias Rga.Kind
---| "text" # plain text: the match is on the file's own line
---| "decoded" # text with a UTF-8/UTF-16 BOM: the match is on the decoded line
---| "converted" # extracted by an rga adapter: the line number refers to `rga-preproc` output

---Default options, set by `setup()` and merged under the options passed to `rga()`
---@type Rga.Config
local defaults = {}

---Translate Rga.Config fields into rga command line arguments
---@param o Rga.Config
---@return string[]
local function rga_args(o)
	return vim.tbl_filter(function(arg)
		return arg
	end, {
		o.accurate and "--rga-accurate" or false,
		o.nocache and "--rga-no-cache" or false,
		o.adapters and #o.adapters > 0 and "--rga-adapters=" .. table.concat(o.adapters, ",") or false,
		o.config_file and "--rga-config-file=" .. vim.fn.expand(o.config_file) or false,
	})
end

---Byte order mark -> encoding name for `vim.iconv()`.
---ripgrep strips these BOMs and transcodes UTF-16 to UTF-8 before matching.
---@type table<string, string>
local BOMS = { ["\239\187\191"] = "utf-8", ["\255\254"] = "utf-16le", ["\254\255"] = "utf-16be" }

---Lines of a text file as ripgrep sees them: BOM stripped, UTF-16 decoded, CRLF normalized.
---@param path string
---@param max integer? Stop after this many lines (not applied to UTF-16)
---@return string[]? lines nil if the file can't be opened or is binary
---@return boolean? bom whether the file starts with a byte order mark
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
---"decoded" for text with a BOM, "text" otherwise. Cached on the item.
---@param item snacks.picker.Item
---@return Rga.Kind
local function kind(item)
	if not item.rga_kind then
		local util = require("snacks").picker.util
		util.resolve(item) -- sets item.line
		local lines, bom = read(util.path(item) or "", item.pos[1])
		local line = lines and lines[item.pos[1]]
		-- prefix only: rga truncates long lines
		local found = line and vim.startswith(line, item.line:sub(1, 100))
		item.rga_kind = not found and "converted" or bom and "decoded" or "text"
	end
	return item.rga_kind
end

---Show `lines` in the preview window, highlighted as `ft`, with the cursor on the match.
---@param ctx snacks.picker.preview.ctx
---@param lines string[]?
---@param ft string? filetype, defaults to "text"
local function show(ctx, lines, ft)
	ctx.preview:set_lines(lines or {})
	ctx.preview:highlight({ ft = ft or "text" })
	ctx.preview:loc()
end

---snacks' grep finder, running `rga` instead of `rg` with the Rga.Config flags prepended to `args`.
---@type snacks.picker.finder
local function finder(opts, ctx)
	-- grep asks ctx:opts() for its defaults (cmd = "rg"); swap in rga there
	local proxy = setmetatable({
		opts = function(_, o)
			if o and o.cmd then
				o.cmd = "rga"
			end
			return ctx:opts(o)
		end,
	}, { __index = ctx })
	opts = vim.deepcopy(opts) --[[@as Rga.Config]]
	opts.args = vim.list_extend(vim.list_slice(opts.rga_args or {}), opts.args or {})
	return require("snacks.picker.source.grep").grep(opts, proxy)
end

---Preview a match according to its kind: "text" with snacks' file preview,
---"decoded" as decoded text, "converted" as `rga-preproc` output.
---@type snacks.picker.preview
local function preview(ctx)
	local picker = require("snacks").picker
	local item = ctx.item
	local path = picker.util.path(item)
	if not path then
		ctx.preview:reset()
		return ctx.preview:notify("No file for this item", "warn")
	end
	local k = kind(item)
	if k == "text" then
		return picker.preview.file(ctx)
	end
	ctx.preview:reset()
	ctx.preview:set_title(vim.fn.fnamemodify(path, ":t"))
	if k == "decoded" then -- snacks' file preview would show raw bytes
		return show(ctx, read(path), vim.filetype.match({ filename = path }))
	end
	-- not preview.cmd(): it merges stderr, where rga-preproc logs the adapter name
	local cmd = { "rga-preproc" }
	local opts = ctx.picker.opts --[[@as Rga.Config]]
	vim.list_extend(cmd, opts.rga_args or {})
	cmd[#cmd + 1] = path
	vim.system(
		cmd,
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

---Jump to text matches; open converted files in the system viewer, since their
---line numbers refer to the converted text.
---@type snacks.picker.Action.fn
local function confirm(picker, item, action)
	local Snacks = require("snacks")
	local path = item and Snacks.picker.util.path(item)
	if not (path and kind(item) == "converted") then
		return Snacks.picker.actions.jump(picker, item, action)
	end
	picker:close()
	local _, err = vim.ui.open(path)
	if err then
		vim.notify(err, vim.log.levels.ERROR)
	end
end

---Open the ripgrep-all picker. `opts` override those from `setup()`.
---@param opts Rga.Config?
---@return snacks.Picker
function M.rga(opts)
	opts = vim.tbl_deep_extend("force", {}, defaults, opts or {})
	opts.rga_args = rga_args(opts)
	for _, key in ipairs({ "accurate", "nocache", "adapters", "config_file" }) do
		opts[key] = nil
	end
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
	}, opts))
end

---Set the default options for `rga()`. Replaces any previous defaults.
---@param opts Rga.Config?
function M.setup(opts)
	defaults = opts or {}
end

return M
