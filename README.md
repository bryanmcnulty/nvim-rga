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
- Optional: `pdftotext` (poppler), `pandoc`, `ffmpeg` for PDF, Office/HTML and media files

| Tool | Used for | Install |
| --- | --- | --- |
| `rga`, `rga-preproc` | everything | `brew install rga` / `pacman -S ripgrep-all` / `cargo install ripgrep-all`, or a [release binary](https://github.com/phiresky/ripgrep-all/releases) |
| `pdftotext` | PDF | `apt install poppler-utils` / `brew install poppler` / `pacman -S poppler` |
| `pandoc` | docx, epub, odt, html | `apt`/`brew`/`pacman` package `pandoc` |
| `ffmpeg` | audio/video metadata | `apt`/`brew`/`pacman` package `ffmpeg` |

`:checkhealth rga` reports anything missing, with the same hints.

## Installation (Lazy.nvim)

```lua
{
  "<user>/nvim-rga",
  dependencies = { "folke/snacks.nvim" },
  cmd = "Rga",
  keys = {
    { "<leader>sA", function() require("rga").rga() end, desc = "Search with ripgrep-all" },
  },
  opts = {}, -- snacks picker options and rga options, see below
}
```

## Configuration

`opts` (and the options passed to `require("rga").rga(opts)`) accept any snacks grep picker
option, plus these rga options:

| Option | Type | rga flag |
| --- | --- | --- |
| `accurate` | `boolean` | `--rga-accurate`: match files by mime type instead of extension (slower) |
| `nocache` | `boolean` | `--rga-no-cache`: don't cache extracted text |
| `adapters` | `string[]` | `--rga-adapters=a,b`: which adapters to use, in priority order. `{ "+mail" }` adds one, `{ "-pdf" }` removes one |
| `config_file` | `string` | `--rga-config-file=<file>`: ripgrep-all config file (`~` is expanded) |

```lua
opts = {
  hidden = true,
  accurate = true,
  adapters = { "+mail" },
  config_file = "~/.config/ripgrep_all/config.jsonc",
}
```

The flags are used for both searching and the converted-file preview. Other rga flags can
still be passed through snacks' `args`, e.g. `args = { "--rga-max-archive-recursion=3" }`.

## Usage

`:Rga [query]` or `require("rga").rga(opts)`, where `opts` are snacks picker and rga options.
See `:help rga` and `:checkhealth rga`.

## Tests

`make test` runs the [plenary](https://github.com/nvim-lua/plenary.nvim) specs in `tests/`,
cloning plenary and snacks into `.deps/` on first run. To use existing checkouts instead:
`make test PLENARY_DIR=~/.local/share/nvim/lazy/plenary.nvim SNACKS_DIR=~/.local/share/nvim/lazy/snacks.nvim`.
Requires `rga` on `$PATH`.
