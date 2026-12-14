return {
  {
    "bryanmcnulty/nvim-rga",
    -- dir = "~/Data/nvim-rga", -- use a local checkout while developing
    dependencies = { "folke/snacks.nvim" },
    cmd = "Rga",
    keys = {
      {
        "<leader>sA",
        function()
          require("rga").rga()
        end,
        desc = "Search with ripgrep-all",
      },
      {
        "<leader>sA",
        function()
          -- Search the visual selection literally, like snacks' grep_word
          require("rga").rga({
            search = function(picker)
              return picker:word()
            end,
            regex = false,
            live = false,
          })
        end,
        mode = "x",
        desc = "Search selection with ripgrep-all",
      },
    },
    -- Any snacks picker / grep option, or rga option. These apply to every rga search;
    -- options passed to `require("rga").rga({...})` override them per call.
    opts = {
      -- hidden = true, -- search hidden files
      -- ignored = true, -- search files ignored by .gitignore
      -- dirs = { "~/Documents" }, -- search these instead of the cwd
      -- accurate = true, -- --rga-accurate: match by mime type (slower)
      -- nocache = true, -- --rga-no-cache: don't cache extracted text
      -- adapters = { "+mail" }, -- --rga-adapters: add/remove/reorder adapters
      -- conf = "~/.config/ripgrep_all/config.jsonc", -- --rga-config-file
      -- names = true, -- also match file and directory paths (toggle: <a-n>)
      -- args = { "--rga-max-archive-recursion=3" }, -- any other rga arguments
    },
  },
}
