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
| `rga`, `rga-preproc` | everything | macOS: `brew install rga`; Windows: `choco install ripgrep-all` or `scoop install rga`; Linux: `pacman -S ripgrep-all` or `cargo install ripgrep-all`; or a [release binary](https://github.com/phiresky/ripgrep-all/releases) |
| `pdftotext` | PDF | `apt install poppler-utils` / `brew`, `pacman` or `choco install poppler` |
| `pandoc` | docx, epub, odt, html | `apt`/`brew`/`pacman`/`choco` package `pandoc` |
| `ffmpeg` | audio/video metadata | `apt`/`brew`/`pacman`/`choco` package `ffmpeg` |

Works on Linux, macOS and Windows; on Windows, rga's README notes it may need the Visual C++
redistributable (`VCRUNTIME140.dll`).

`:checkhealth rga` reports anything missing, with the same hints.

## Installation (Lazy.nvim)

```lua
{
  "bryanmcnulty/nvim-rga",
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
| `conf` | `string` | `--rga-config-file=<file>`: ripgrep-all config file (`~` is expanded) |

```lua
opts = {
  hidden = true,
  accurate = true,
  adapters = { "+mail" },
  conf = "~/.config/ripgrep_all/config.jsonc",
}
```

The flags are used for both searching and the converted-file preview. Other rga flags can
still be passed through snacks' `args`, e.g. `args = { "--rga-max-archive-recursion=3" }`.
They are added after the flags above. Don't set the same flag both ways: rga rejects a
repeated `--rga-adapters`, for example.

### Searching paths

With `names = true`, or by pressing `<a-n>` in the picker, the search is also matched
against file and directory paths, using the same regex, smart-case and file filters
(`hidden`, `ignored`, `glob`, ...) as the content search. Path matches are listed first. A
directory is found if it contains at least one searched file, so empty directories aren't.
Files are previewed and opened like content matches: in Neovim if they're text, otherwise
in your system viewer.

The picker defaults to `regex = true` and `live = true`, like snacks' grep: the query is a
regex, re-run as you type. Override either per call, e.g. `rga({ regex = false })` for a
literal search.

`setup()` is optional, and Lazy.nvim calls it with `opts` for you. Calling it again replaces
the previous defaults rather than merging with them.

## Usage

`:Rga [query]` or `require("rga").rga(opts)`, where `opts` are snacks picker and rga options.
See `:help rga` and `:checkhealth rga`.

[`examples/lazyvim-spec.lua`](examples/lazyvim-spec.lua) is a fuller LazyVim spec, including a
visual-mode mapping that searches the selection literally.

### Text vs. converted matches

The plugin decides per match whether rga found it in the file itself or in text an adapter
extracted (PDF, docx, archives, ...). It reads the file at the match's line number and checks
whether the matched text is there. If it is, the match is text: it is previewed in place and
confirming jumps to it. Otherwise it is converted: the preview shows `rga-preproc` output and
confirming opens the file with `vim.ui.open()`.

If a text file changes after the search so that the matched line moves, that match is treated
as converted. Search again to refresh.

## Known issues

- In ripgrep-all 0.10.10, `nocache = true` (`--rga-no-cache`) makes every adapter fail with
  "No cache?", so PDFs, archives and other converted files silently drop out of the search
  and their preview shows an error. Plain text files are unaffected. Leave `nocache` off
  until this is fixed upstream.

- Closing the picker while a search is still running can raise `attempt to index field
  'matcher' (a nil value)` from snacks.nvim. This is a race in snacks' picker, and its own
  grep picker hits it too. It's harmless: dismiss it and carry on. Path search (`names`)
  makes searches take longer, so you may see it a little more often with `names` on.

## Tests

`make test` runs the [plenary](https://github.com/nvim-lua/plenary.nvim) specs in `tests/`.
`tests/minimal_init.lua` clones plenary and snacks into `.deps/` with `git` on first run, so
without `make` (e.g. on Windows) run the same command directly:

```sh
nvim --headless --noplugin -u tests/minimal_init.lua -c "PlenaryBustedDirectory tests/ { minimal_init = 'tests/minimal_init.lua', sequential = true }"
```

To use existing checkouts instead, set `PLENARY_DIR` and `SNACKS_DIR`, e.g.
`make test PLENARY_DIR=~/.local/share/nvim/lazy/plenary.nvim SNACKS_DIR=~/.local/share/nvim/lazy/snacks.nvim`.
Requires `rga` and `git` on `$PATH`. CI (`.github/workflows/test.yml`) runs the suite on
Linux, macOS and Windows with stable Neovim, plus Neovim 0.10 on Linux. The test fixtures (text, CRLF, BOM and UTF-16 files, a
gzip archive, hidden and nested files) are generated in a temporary directory when the spec
runs, from the table at the top of `tests/rga_spec.lua`.

## Credits

All the searching and converting is done by [ripgrep-all](https://github.com/phiresky/ripgrep-all)
by [phiresky](https://github.com/phiresky), which builds on
[ripgrep](https://github.com/BurntSushi/ripgrep). This plugin is only the Neovim front end,
built on the [snacks.nvim](https://github.com/folke/snacks.nvim) picker.
