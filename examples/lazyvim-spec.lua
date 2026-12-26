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
    -- Any snacks grep picker option, or `names`. These apply to every rga search;
    -- options passed to `require("rga").rga({...})` override them per call.
    opts = {
      -- hidden = true, -- search hidden files
      -- ignored = true, -- search files ignored by .gitignore
      -- dirs = { "~/Documents" }, -- search these instead of the cwd
      -- args = { "--rga-accurate", "--rga-adapters=+mail" }, -- rga flags (also used by the preview)
      -- names = true, -- also match file and directory paths (toggle: <a-n>)
    },
  },
}
