# nvim-rga

A live-grep [snacks.nvim](https://github.com/folke/snacks.nvim) picker for
[ripgrep-all](https://github.com/phiresky/ripgrep-all): search PDFs, docx/epub, HTML,
archives, sqlite and media metadata alongside your text files.

Text matches behave like the normal grep picker. For files rga converts, the preview shows
the converted text and confirming opens the file in your system viewer.

## Requirements

- Neovim >= 0.10
- `rga` and `rga-preproc` on your `$PATH`
- snacks.nvim with the picker enabled

## Installation (lazy.nvim)

```lua
{
  "<user>/nvim-rga",
  dependencies = { "folke/snacks.nvim" },
  cmd = "Rga",
  keys = {
    { "<leader>sA", function() require("rga").rga() end, desc = "Search with ripgrep-all" },
  },
  opts = {}, -- snacks picker options, e.g. { hidden = true, args = { "--rga-adapters=+mail" } }
}
```

## Usage

`:Rga [query]` or `require("rga").rga(opts)`, where `opts` are snacks picker options.
See `:help rga` and `:checkhealth rga`.
