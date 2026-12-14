---ripgrep-all picker for snacks.nvim. Public API: `rga()` and `setup()`.
---@class Rga
local M = {}

---Options for `rga()` and `setup()`: any snacks grep picker option, plus rga flags
---@class Rga.Config: snacks.picker.grep.Config
---@field accurate boolean? `--rga-accurate`: match files by mime type instead of extension (slower)
---@field nocache boolean? `--rga-no-cache`: don't cache extracted text
---@field adapters string[]? `--rga-adapters`: adapters to use, in descending priority. "+name" adds one, "-name" removes one
---@field conf string? `--rga-config-file`: ripgrep-all config file
---@field names boolean? Also match the search against file and directory paths (toggle: `<a-n>`)
---@field _args string[]? Internal: the flags above as rga arguments, set by `rga()`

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
		o.conf and "--rga-config-file=" .. vim.fn.expand(o.conf) or false,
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
	-- libuv, not io.open: io.open can't open non-ASCII paths on Windows
	local fd = vim.uv.fs_open(path, "r", 0)
	if not fd then
		return
	end
	local head = vim.uv.fs_read(fd, 8192, 0) or ""
	local bom, enc
	for b, e in pairs(BOMS) do
		if vim.startswith(head, b) then
			bom, enc = b, e
		end
	end
	local utf16 = enc and enc ~= "utf-8"
	if not utf16 and head:find("%z") then
		vim.uv.fs_close(fd)
		return nil, bom ~= nil
	end
	-- read on until `max` lines are complete; UTF-16 must be decoded whole
	local chunks, size, newlines = { head }, #head, select(2, head:gsub("\n", ""))
	while utf16 or not max or newlines < max do
		local data = vim.uv.fs_read(fd, 65536, size)
		if not data or data == "" then
			break
		end
		chunks[#chunks + 1], size = data, size + #data
		newlines = newlines + select(2, data:gsub("\n", ""))
	end
	vim.uv.fs_close(fd)
	local text = table.concat(chunks):sub(bom and #bom + 1 or 1) ---@type string?
	if utf16 then
		text = vim.iconv(text --[[@as string]], enc, "utf-8")
	end
	local lines = text and vim.split(text, "\r?\n")
	if lines and lines[#lines] == "" then
		lines[#lines] = nil
	end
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
		local path = util.path(item) or ""
		if not item.pos then -- a file name match: classify the file itself
			local lines, bom = read(path, 1)
			item.rga_kind = not lines and "converted" or bom and "decoded" or "text"
			return item.rga_kind
		end
		util.resolve(item) -- sets item.line
		local lines, bom = read(path, item.pos[1])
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

---Run `cmd` from inside a finder's async task and return its stdout.
---The process is killed if the task is aborted (e.g. the search changed).
---@async
---@param cmd string[]
---@param opts vim.SystemOpts
---@return string
local function run(cmd, opts)
	local task = assert(require("snacks.picker.util.async").running(), "not in an async task")
	local out ---@type vim.SystemCompleted?
	local proc = vim.system(cmd, opts, function(o)
		out = o
		task:resume()
	end)
	task:on("abort", function()
		pcall(proc.kill, proc, "sigterm")
	end)
	while not out do
		task:suspend()
	end
	return out.stdout or ""
end

---`v` as a list: snacks options like `glob` and `ft` take a string or a list.
---@param v string|string[]|nil
---@return string[]
local function as_list(v)
	return type(v) == "table" and v or { v }
end

---Finder for file and directory paths matching the search, with the same regex,
---smart-case and file filters as the content search. Directories are those
---containing at least one listed file.
---@param opts Rga.Config
---@param ctx snacks.picker.finder.ctx
---@return snacks.picker.finder.result
local function names(opts, ctx)
	local pattern, pargs = require("snacks").picker.util.parse(ctx.filter.search)
	local roots = vim.tbl_map(vim.fs.normalize, opts.dirs or {}) ---@type string[]
	local cwd = #roots == 0 and vim.fs.normalize(opts.cwd or vim.uv.cwd() or ".") or nil

	-- "/" separators on every platform: rg uses "\" on Windows
	local list = { "rga", "--files", "--path-separator", "/", opts.hidden and "--hidden" or "--no-hidden" }
	vim.list_extend(list, { "--glob=!.git", "--glob=!.bare" })
	if opts.ignored then
		list[#list + 1] = "--no-ignore"
	end
	if opts.follow then
		list[#list + 1] = "-L"
	end
	for _, e in ipairs(opts.exclude or {}) do
		vim.list_extend(list, { "-g", "!" .. e })
	end
	for _, g in ipairs(as_list(opts.glob)) do
		vim.list_extend(list, { "-g", g })
	end
	for _, t in ipairs(as_list(opts.ft)) do
		vim.list_extend(list, { "-t", t })
	end
	vim.list_extend(list, pargs)
	vim.list_extend(list, roots)

	local match = { "rga", "--color=never", "--smart-case" }
	if opts.regex == false then
		match[#match + 1] = "--fixed-strings"
	end
	vim.list_extend(match, pargs)
	vim.list_extend(match, { "-e", pattern })

	---@async
	return function(cb)
		-- each new directory (trailing "/") goes right before its first file
		local paths, seen = {}, {} ---@type string[], table<string, boolean>
		for _, file in ipairs(vim.split(run(list, { cwd = cwd, text = true }), "\n", { trimempty = true })) do
			local dirs = {} ---@type string[]
			local dir = vim.fs.dirname(file)
			-- stop at the cwd ("."), a filesystem root ("/", "C:/") or a search root
			while dir ~= "." and vim.fs.dirname(dir) ~= dir and not seen[dir] and not vim.tbl_contains(roots, dir) do
				seen[dir] = true
				table.insert(dirs, 1, dir .. "/")
				dir = vim.fs.dirname(dir)
			end
			vim.list_extend(paths, dirs)
			paths[#paths + 1] = file
		end
		if #paths == 0 then
			return
		end
		local stdin = table.concat(paths, "\n") .. "\n"
		for _, path in
			ipairs(vim.split(run(match, { cwd = cwd, stdin = stdin, text = true }), "\n", { trimempty = true }))
		do
			local dir = vim.endswith(path, "/")
			path = dir and path:sub(1, -2) or path
			-- directories are always previewed and opened like text files
			cb({ text = path, file = path, cwd = cwd, dir = dir or nil, rga_kind = dir and "text" or nil })
		end
	end
end

---snacks' grep finder, running `rga` instead of `rg` with the Rga.Config flags prepended to `args`.
---With `names`, path matches from `names()` come first.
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
	opts.args = vim.list_extend(vim.list_slice(opts._args or {}), opts.args or {})
	local grep = require("snacks.picker.source.grep").grep(opts, proxy)
	if not opts.names or ctx.filter.search == "" then
		return grep
	end
	local paths = names(opts, ctx)
	---@async
	return function(cb)
		paths(cb)
		grep(cb)
	end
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
	vim.list_extend(cmd, opts._args or {})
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
	opts._args = rga_args(opts)
	for _, key in ipairs({ "accurate", "nocache", "adapters", "conf" }) do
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
		toggles = { names = "n" },
		win = {
			input = { keys = { ["<a-n>"] = { "toggle_names", mode = { "i", "n" } } } },
			list = { keys = { ["<a-n>"] = "toggle_names" } },
		},
	}, opts))
end

---Set the default options for `rga()`. Replaces any previous defaults.
---@param opts Rga.Config?
function M.setup(opts)
	defaults = opts or {}
end

return M
