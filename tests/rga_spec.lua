local rga = require("rga")

---Fixture files, path -> contents. Each covers an edge case of match classification,
---encoding or path search; all contain "needle" except the path-only ones.
---@type table<string, string>
local FILES = {
	["text.txt"] = "line1\nneedle text\n",
	["crlf.txt"] = "line1\r\nneedle crlf\r\n",
	["ünïcode.txt"] = "line1\nneedle unicode\n", -- non-ASCII path (io.open fails on Windows)
	["long.txt"] = ("a"):rep(600) .. " needle long\n", -- rga truncates long lines
	["utf8bom.txt"] = "\239\187\191needle utf8bom\n",
	["utf16le.txt"] = "\255\254" .. ("line1\r\nneedle utf16\r\n"):gsub(".", "%0\0"),
	["utf16be.txt"] = "\254\255" .. ("line1\nneedle utf16be\n"):gsub(".", "\0%0"),
	[".hidden.txt"] = "needle hidden\n",
	["dir-name/empty.txt"] = "",
	["dir-name/sub/deep.txt"] = "",
	-- gzip -n of "line1\nneedle gzip\n": a "converted" case needing no extra rga adapter tools
	["archive.txt.gz"] = "\31\139\8\0\0\0\0\0\0\3\203\201\204\75\53\228\202\75\77\77\201\73\85\72\175\202\44\224\2\0\246\44\61\194\18\0\0\0",
}

---Write the fixtures to a fresh temp dir, which Neovim deletes on exit.
---@return string dir real, normalized path: macOS's temp dir is behind a symlink, Windows' uses "\\"
local function make_fixtures()
	local dir = vim.fn.tempname()
	for path, data in pairs(FILES) do
		path = dir .. "/" .. path
		vim.fn.mkdir(vim.fs.dirname(path), "p")
		-- libuv, not io.open: io.open can't open non-ASCII paths (e.g. a user dir) on Windows
		local fd = assert(vim.uv.fs_open(path, "w", 438))
		assert(vim.uv.fs_write(fd, data))
		vim.uv.fs_close(fd)
	end
	return vim.fs.normalize(assert(vim.uv.fs_realpath(dir)))
end

local fixtures = make_fixtures()

---Open the picker in the fixtures dir and wait for the search to finish, results or not.
---Closing a picker mid-search trips a snacks race, so tests always wait.
---@return snacks.Picker
local function search(opts)
	local picker = rga.rga(vim.tbl_extend("force", { search = "needle", cwd = fixtures }, opts or {}))
	vim.wait(10000, function()
		return not picker:is_active()
	end, 20)
	return picker
end

---Like `search()`, but fail if there are no results.
---@return snacks.Picker
local function open(opts)
	local picker = search(opts)
	assert(picker:count() > 0, "no results")
	return picker
end

---The first item for `file`. `names`: true for path matches only, false for content matches only.
---@param names boolean?
---@return snacks.picker.Item, integer
local function find(picker, file, names)
	for i, item in ipairs(picker:items()) do
		if item.file == file and (names == nil or names == (item.pos == nil)) then
			return item, i
		end
	end
	error("no match in " .. file)
end

---The files of all items, sorted.
---@return string[]
local function files(picker)
	local ret = vim.tbl_map(function(item)
		return item.file
	end, picker:items())
	table.sort(ret)
	return ret
end

---Select `file` (see `find()` for `names`) and return the preview line under the cursor once it is `want`.
local function preview_line(picker, file, want, names)
	local _, idx = find(picker, file, names)
	picker.list:move(idx, true)
	local line
	vim.wait(5000, function()
		local win = picker.preview.win
		local row = vim.api.nvim_win_get_cursor(win.win)[1]
		line = vim.api.nvim_buf_get_lines(win.buf, row - 1, row, false)[1] or ""
		return line == want
	end, 20)
	return line
end

describe("rga", function()
	local picker

	after_each(function()
		if picker then
			picker:close()
			picker = nil
		end
		rga.setup()
	end)

	it("defines :Rga", function()
		assert.equals(2, vim.fn.exists(":Rga"))
	end)

	it("classifies each match", function()
		picker = open()
		local want = {
			["text.txt"] = "text",
			["crlf.txt"] = "text",
			["ünïcode.txt"] = "text",
			["long.txt"] = "text", -- rga truncates the line
			["utf8bom.txt"] = "text", -- ripgrep and readfile() both strip a UTF-8 BOM
			["utf16le.txt"] = "converted", -- not decoded: binary to the plugin
			["utf16be.txt"] = "converted",
			["archive.txt.gz"] = "converted",
		}
		for file, kind in pairs(want) do
			picker.list:move(select(2, find(picker, file)), true)
			vim.wait(200)
			assert.equals(kind, find(picker, file).rga_kind, file)
		end
	end)

	it("skips hidden files by default", function()
		picker = open()
		assert.has_error(function()
			find(picker, ".hidden.txt")
		end)
	end)

	it("applies setup() options", function()
		rga.setup({ hidden = true })
		picker = open()
		assert.truthy(find(picker, ".hidden.txt"))
	end)

	it("passes args to rga", function()
		-- no search is waited for: the config file doesn't exist, so rga would fail
		picker = rga.rga({ search = "needle", cwd = fixtures, args = { "--rga-config-file=/nonexistent" } })
		vim.wait(2000, function()
			return not picker:is_active()
		end, 20)
		assert.same({ "--rga-config-file=/nonexistent" }, picker.opts.args)
	end)

	it("passes args to rga-preproc for the preview", function()
		local orig, cmds = vim.system, {}
		vim.system = function(cmd, ...)
			if cmd[1] == "rga-preproc" then
				cmds[#cmds + 1] = cmd
			end
			return orig(cmd, ...)
		end
		-- not --rga-no-cache: rga 0.10.10 breaks every adapter with it
		picker = open({ args = { "--rga-accurate", "--rga-adapters=+mail" } })
		local line = preview_line(picker, "archive.txt.gz", "needle gzip")
		vim.system = orig
		assert.equals("needle gzip", line)
		assert.same(
			{ "rga-preproc", "--rga-accurate", "--rga-adapters=+mail", fixtures .. "/archive.txt.gz" },
			cmds[#cmds]
		)
	end)

	it("merges args from setup() and passes them to rga", function()
		rga.setup({ args = { "--rga-accurate" } })
		picker = open()
		assert.same({ "--rga-accurate" }, picker.opts.args)
		picker:close()
		-- without the decompress adapter the gzip is not searched
		picker = open({ args = { "--rga-adapters=-decompress" } })
		assert.has_error(function()
			find(picker, "archive.txt.gz")
		end)
	end)

	it("matches file and directory paths with names", function()
		picker = open({ search = "dir-name", names = true })
		local dir = find(picker, "dir-name")
		assert.is_true(dir.dir)
		assert.equals("text", dir.rga_kind)
		assert.is_nil(find(picker, "dir-name/empty.txt").pos)
		assert.is_true(find(picker, "dir-name/sub").dir)
		assert.truthy(find(picker, "dir-name/sub/deep.txt"))
	end)

	it("keeps the content search's file filters for paths", function()
		-- .hidden.txt is skipped by default
		picker = search({ search = "hidden", names = true })
		assert.equals(0, picker:count())
		picker:close()
		picker = open({ search = "utf16", names = true, glob = "*be.txt" })
		assert.truthy(find(picker, "utf16be.txt", true))
		assert.has_error(function()
			find(picker, "utf16le.txt")
		end)
		picker:close()
		-- rg flags typed after `--` in the search
		picker = open({ search = "utf16 -- -g *le.txt", names = true })
		assert.truthy(find(picker, "utf16le.txt", true))
		assert.has_error(function()
			find(picker, "utf16be.txt")
		end)
	end)

	it("matches paths with the content search's regex and case rules", function()
		picker = open({ search = "utf16(le|be)", names = true })
		assert.truthy(find(picker, "utf16le.txt", true))
		picker:close()
		picker = search({ search = "utf16(le|be)", names = true, regex = false })
		assert.equals(0, picker:count())
		picker:close()
		-- smart case: an uppercase letter makes the search case-sensitive
		picker = search({ search = "UTF16", names = true })
		assert.equals(0, picker:count())
	end)

	it("lists path matches before content matches", function()
		picker = open({ search = "text", names = true })
		local path, content = find(picker, "text.txt", true), find(picker, "text.txt", false)
		assert.truthy(path and content)
		local seen_content = false
		for _, item in ipairs(picker:items()) do
			seen_content = seen_content or item.pos ~= nil
			assert.is_false(seen_content and item.pos == nil, "path match after content match: " .. item.file)
		end
	end)

	it("matches absolute paths under dirs without listing their parents", function()
		-- the root's own path matches too, so listing the root or its parents would show up here
		local root = fixtures .. "/dir-name"
		picker = open({ search = "dir-name", names = true, dirs = { root } })
		assert.same({ root .. "/empty.txt", root .. "/sub", root .. "/sub/deep.txt" }, files(picker))
	end)

	it("searches only contents without names", function()
		-- "dir-name" is only in a path, never in file contents
		picker = search({ search = "dir-name" })
		assert.equals(0, picker:count())
	end)

	it("toggles names with toggle_names", function()
		picker = search({ search = "dir-name" })
		assert.equals(0, picker:count())
		picker:action("toggle_names")
		assert(
			vim.wait(5000, function()
				return not picker:is_active() and pcall(find, picker, "dir-name")
			end, 20),
			"no path match after toggling"
		)
		assert.is_true(picker.opts.names)
		picker:action("toggle_names")
		assert(
			vim.wait(5000, function()
				return not picker:is_active() and picker:count() == 0
			end, 20),
			"path matches after toggling off"
		)
	end)

	it("classifies file path matches by their contents", function()
		picker = open({ search = "utf16le|archive|text\\.txt", names = true })
		local want = { ["utf16le.txt"] = "converted", ["archive.txt.gz"] = "converted", ["text.txt"] = "text" }
		for file, kind in pairs(want) do
			local _, idx = find(picker, file, true)
			picker.list:move(idx, true)
			vim.wait(200)
			assert.equals(kind, find(picker, file, true).rga_kind, file)
		end
	end)

	it("previews file path matches from the top", function()
		picker = open({ search = "archive|text\\.txt", names = true })
		assert.equals("line1", preview_line(picker, "text.txt", "line1", true))
		assert.equals("line1", preview_line(picker, "archive.txt.gz", "line1", true))
	end)

	it("opens text file and directory path matches on confirm", function()
		for _, file in ipairs({ "text.txt", "dir-name" }) do
			picker = open({ search = file:gsub("%.", "\\."), names = true })
			local _, idx = find(picker, file, true)
			picker.list:move(idx, true)
			picker:action("confirm")
			picker = nil
			assert(
				vim.wait(2000, function()
					-- a directory's buffer name ends in "/"
					return vim.fs.normalize(vim.api.nvim_buf_get_name(0)) == fixtures .. "/" .. file
				end, 20),
				"didn't open " .. file
			)
			vim.cmd("bwipeout!")
		end
	end)

	it("opens converted file path matches with vim.ui.open on confirm", function()
		local orig, opened = vim.ui.open, nil
		vim.ui.open = function(path)
			opened = path
		end
		picker = open({ search = "archive", names = true })
		local _, idx = find(picker, "archive.txt.gz", true)
		picker.list:move(idx, true)
		picker:action("confirm")
		picker = nil
		vim.ui.open = orig
		assert.equals(fixtures .. "/archive.txt.gz", opened)
	end)

	it("previews text files at the match", function()
		picker = open()
		assert.equals("needle text", preview_line(picker, "text.txt", "needle text"))
	end)

	it("previews converted files with rga-preproc", function()
		picker = open()
		assert.equals("needle gzip", preview_line(picker, "archive.txt.gz", "needle gzip"))
	end)

	it("kills a converted preview's rga-preproc when the preview moves on", function()
		local orig, proc = vim.system, nil
		vim.system = function(cmd, ...)
			if cmd[1] ~= "rga-preproc" then
				return orig(cmd, ...)
			end
			-- a slow rga-preproc stand-in that works on every OS
			proc = orig({ vim.v.progpath, "--clean", "--headless", "-c", "sleep 10", "-c", "qa!" }, ...)
			return proc
		end
		picker = open()
		picker.list:move(select(2, find(picker, "archive.txt.gz")), true)
		local started = vim.wait(2000, function()
			return proc ~= nil
		end, 20)
		vim.system = orig
		assert(started, "rga-preproc didn't start")
		assert.equals("needle text", preview_line(picker, "text.txt", "needle text"))
		assert(
			vim.wait(2000, function()
				return proc:is_closing()
			end, 20),
			"rga-preproc still running"
		)
	end)

	it("jumps to text matches on confirm", function()
		picker = open()
		local _, idx = find(picker, "text.txt")
		picker.list:move(idx, true)
		picker:action("confirm")
		picker = nil
		assert(vim.wait(2000, function()
			return vim.endswith(vim.api.nvim_buf_get_name(0), "text.txt")
		end, 20))
		assert.same({ 2, 0 }, vim.api.nvim_win_get_cursor(0))
		vim.cmd("bwipeout!")
	end)

	it("opens converted files with vim.ui.open on confirm", function()
		local orig, opened = vim.ui.open, nil
		vim.ui.open = function(path)
			opened = path
		end
		picker = open()
		local _, idx = find(picker, "archive.txt.gz")
		picker.list:move(idx, true)
		picker:action("confirm")
		picker = nil
		vim.ui.open = orig
		assert.equals(fixtures .. "/archive.txt.gz", opened)
	end)
end)
