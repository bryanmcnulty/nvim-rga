---ripgrep-all picker for snacks.nvim. Public API: `rga()` and `setup()`.
---@class Rga
local M = {}

---Plugin configuration options
---@class Rga.Config: snacks.picker.grep.Config
---@field args string[]? Command-line arguments passed to `rga`
---@field names boolean? Also match the search against file and directory paths (toggle: `<a-n>`)

---@type Rga.Config
local defaults = {}

---The converted-file preview's `rga-preproc`, killed when the preview moves on
---@type vim.SystemObj?
local preproc

---The first `max` lines of a text file, CRLF normalized
---@param path string
---@param max integer
---@return string[]? lines nil if the file can't be read or is binary (NUL in the first 8 KB)
local function read(path, max)
	local ok, head = pcall(vim.fn.readblob, path, 0, 8192)
	if ok and not head:find("%z") then
		return vim.fn.readfile(path, "", max)
	end
end

---"converted" if an rga adapter produced the matched text (PDF, docx, archives, HTML, ...):
---its line number then refers to rga-preproc output, so the file's own line won't match.
---"text" otherwise. Path matches (no `pos`) only need to read as text. Cached on the item.
---@param item snacks.picker.Item
---@return "text"|"converted"
local function kind(item)
	if not item.rga_kind then
		local lnum = item.pos and item.pos[1]
		require("snacks.picker.util").resolve(item) -- sets item.line
		local lines = read(require("snacks.picker.util").path(item) or "", lnum or 1)
		local line = lnum and lines and lines[lnum]
		-- prefix only: rga truncates long lines
		local found = lines and (not lnum or line and vim.startswith(line, item.line:sub(1, 100)))
		item.rga_kind = found and "text" or "converted"
	end
	return item.rga_kind
end

---Run `rga` inside a finder's async task, which kills it on abort, and return its output lines.
---@async
---@param args string[]
---@param cwd string?
---@param input string? stdin
---@return string[]
local function run(args, cwd, input)
	local proc = Snacks.util.spawn.new({ cmd = "rga", args = args, cwd = cwd, input = input })
	return vim.split(proc:wait():out(), "\r?\n", { trimempty = true })
end

---Finder for file and directory paths matching the search, with the same regex,
---smart-case and file filters as the content search. Directories are those
---containing at least one listed file.
---@param opts Rga.Config
---@param ctx snacks.picker.finder.ctx
---@return snacks.picker.finder.async
local function names(opts, ctx)
	local pattern, pargs = Snacks.picker.util.parse(ctx.filter.search)
	local roots = vim.tbl_map(vim.fs.normalize, opts.dirs or {}) ---@type string[]
	local cwd = #roots == 0 and vim.fs.normalize(opts.cwd or vim.uv.cwd() or ".") or nil

	-- "/" separators on every platform: rg uses "\" on Windows
	local files = { "--files", "--path-separator=/", "--glob=!.git", "--glob=!.bare" }
	files[#files + 1] = opts.hidden and "--hidden" or "--no-hidden"
	files[#files + 1] = opts.ignored and "--no-ignore" or nil
	files[#files + 1] = opts.follow and "-L" or nil
	---Add `fmt` formatted with each of `v`: snacks' `glob` and `ft` take a string or a list
	---@param fmt string
	---@param v string|string[]|nil
	local function add(fmt, v)
		for _, s in ipairs(type(v) == "table" and v or { v }) do
			files[#files + 1] = fmt:format(s)
		end
	end
	add("--glob=!%s", opts.exclude)
	add("--glob=%s", opts.glob)
	add("--type=%s", opts.ft)
	vim.list_extend(vim.list_extend(files, pargs), roots)
	local match = { "--color=never", "--smart-case", opts.regex == false and "--fixed-strings" or nil }
	vim.list_extend(vim.list_extend(match, pargs), { "-e", pattern })

	---@async
	return function(cb)
		-- each new directory (trailing "/") goes right before its first file; walks stop at
		-- the cwd ("."), a search root or a filesystem root ("/", "C:/": the dirname fixpoint)
		local paths, seen = {}, { ["."] = true } ---@type string[], table<string, boolean>
		for _, root in ipairs(roots) do
			seen[root] = true
		end
		for _, file in ipairs(run(files, cwd)) do
			local dirs = {} ---@type string[]
			local dir = vim.fs.dirname(file)
			while not seen[dir] and vim.fs.dirname(dir) ~= dir do
				seen[dir] = true
				table.insert(dirs, 1, dir .. "/")
				dir = vim.fs.dirname(dir)
			end
			vim.list_extend(paths, dirs)
			paths[#paths + 1] = file
		end
		for _, path in ipairs(run(match, cwd, table.concat(paths, "\n"))) do
			local dir = vim.endswith(path, "/")
			path = dir and path:sub(1, -2) or path
			-- directories are always previewed and opened like text files
			cb({ text = path, file = path, cwd = cwd, dir = dir or nil, rga_kind = dir and "text" or nil })
		end
	end
end

---snacks' grep finder, running `rga` instead of `rg`. With `names`, path matches from `names()` come first.
---@type snacks.picker.finder
local function finder(opts, ctx)
	---@cast opts Rga.Config
	-- grep passes cmd = "rg" to ctx:opts(), where it beats the picker options: swap in rga there
	local grep = require("snacks.picker.source.grep").grep(
		opts,
		setmetatable({
			opts = function(_, o)
				o.cmd = "rga"
				return ctx:opts(o)
			end,
		}, { __index = ctx })
	)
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
---"converted" as `rga-preproc` output.
---@type snacks.picker.preview
local function preview(ctx)
	if preproc and not preproc:is_closing() then
		preproc:kill("sigterm")
	end
	local item, path = ctx.item, Snacks.picker.util.path(ctx.item)
	if not path or kind(item) == "text" then
		return Snacks.picker.preview.file(ctx) -- also reports a missing file
	end
	ctx.preview:reset()
	ctx.preview:set_title(vim.fs.basename(path))
	-- not preview.cmd(): it merges stderr, where rga-preproc logs the adapter name
	local cmd = vim.list_extend({ "rga-preproc" }, (ctx.picker.opts --[[@as Rga.Config]]).args or {})
	cmd[#cmd + 1] = path
	preproc = vim.system(
		cmd,
		{ text = true },
		vim.schedule_wrap(function(out)
			if ctx.preview.item ~= item or out.signal ~= 0 then -- superseded
				return
			elseif out.code ~= 0 then
				return ctx.preview:notify(out.stderr, "error")
			end
			ctx.preview:set_lines(vim.split(out.stdout, "\n"))
			ctx.preview:loc()
		end)
	)
end

---Jump to text matches; open converted files in the system viewer, since their
---line numbers refer to the converted text.
---@type snacks.picker.Action.fn
local function confirm(picker, item, action)
	local path = item and Snacks.picker.util.path(item)
	if not (path and kind(item) == "converted") then
		return Snacks.picker.actions.jump(picker, item, action)
	end
	picker:close()
	local _, err = vim.ui.open(path)
	if err then
		Snacks.notify.error(err, { title = "rga" })
	end
end

---Open the ripgrep-all picker. `opts` override those from `setup()`.
---@param opts Rga.Config?
---@return snacks.Picker
function M.rga(opts)
	-- snacks' grep picker defaults: regex, live, format, ...
	return Snacks.picker.pick(vim.tbl_deep_extend("force", require("snacks.picker.config.sources").grep, {
		title = "ripgrep-all",
		finder = finder,
		preview = preview,
		confirm = confirm,
		toggles = { names = "n" },
		win = {
			input = { keys = { ["<a-n>"] = { "toggle_names", mode = { "i", "n" } } } },
			list = { keys = { ["<a-n>"] = "toggle_names" } },
		},
	}, defaults, opts or {}))
end

---Set the default options for `rga()`. Replaces any previous defaults.
---@param opts Rga.Config?
function M.setup(opts)
	defaults = opts or {}
end

return M
