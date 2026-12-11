local rga = require("rga")

local fixtures = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h") .. "/fixtures"

---Open the picker in the fixtures dir and wait for the search to finish.
---@return snacks.Picker
local function open(opts)
	local picker = rga.rga(vim.tbl_extend("force", { search = "needle", cwd = fixtures }, opts or {}))
	assert(
		vim.wait(10000, function()
			return picker:count() > 0 and not picker:is_active()
		end, 20),
		"no results"
	)
	return picker
end

---@return snacks.picker.Item
local function find(picker, file)
	for i, item in ipairs(picker:items()) do
		if item.file == file then
			return item, i
		end
	end
	error("no match in " .. file)
end

---Select `file` and return the preview line under the cursor once it contains `want`.
local function preview_line(picker, file, want)
	local _, idx = find(picker, file)
	picker.list:move(idx, true)
	local line
	vim.wait(5000, function()
		local win = picker.preview.win
		local row = vim.api.nvim_win_get_cursor(win.win)[1]
		line = vim.api.nvim_buf_get_lines(win.buf, row - 1, row, false)[1] or ""
		return line:find(want, 1, true) ~= nil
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
			["long.txt"] = "text", -- rga truncates the line
			["utf8bom.txt"] = "decoded",
			["utf16le.txt"] = "decoded",
			["utf16be.txt"] = "decoded",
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

	it("translates Rga.Config into rga arguments", function()
		-- no search is waited for: the config file doesn't exist, so rga would fail
		picker = rga.rga({
			search = "needle",
			cwd = fixtures,
			accurate = true,
			nocache = true,
			adapters = { "+mail", "-pdfpages" },
			config_file = "~/rga.json",
		})
		assert.same({
			"--rga-accurate",
			"--rga-no-cache",
			"--rga-adapters=+mail,-pdfpages",
			"--rga-config-file=" .. vim.fn.expand("~/rga.json"),
		}, picker.opts.rga_args)
	end)

	it("merges Rga.Config from setup() and passes it to rga", function()
		rga.setup({ nocache = true })
		picker = open()
		assert.same({ "--rga-no-cache" }, picker.opts.rga_args)
		picker:close()
		-- without the decompress adapter the gzip is not searched
		picker = open({ adapters = { "-decompress" } })
		assert.has_error(function()
			find(picker, "archive.txt.gz")
		end)
	end)

	it("previews text files at the match", function()
		picker = open()
		assert.equals("needle text", preview_line(picker, "text.txt", "needle text"))
	end)

	it("previews UTF-16 files decoded", function()
		picker = open()
		assert.equals("needle utf16", preview_line(picker, "utf16le.txt", "needle utf16"))
	end)

	it("previews converted files with rga-preproc", function()
		picker = open()
		assert.equals("needle gzip", preview_line(picker, "archive.txt.gz", "needle gzip"))
	end)

	it("jumps to text matches on confirm", function()
		picker = open()
		local _, idx = find(picker, "utf16le.txt")
		picker.list:move(idx, true)
		picker:action("confirm")
		picker = nil
		assert(vim.wait(2000, function()
			return vim.endswith(vim.api.nvim_buf_get_name(0), "utf16le.txt")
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
