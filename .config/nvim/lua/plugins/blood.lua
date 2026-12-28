return {
  {
    "anomalyco/blood",
    ft = "blood",
    init = function(plugin)
      require("lazy.core.loader").ftdetect(plugin.dir .. "/editors/nvim")

      vim.api.nvim_create_autocmd("User", {
        pattern = "TSUpdate",
        callback = function()
          require("nvim-treesitter.parsers").blood = {
            install_info = { url = "https://github.com/anomalyco/tree-sitter-blood" },
          }
        end,
      })
    end,
    config = function(plugin)
      vim.opt.rtp:append(plugin.dir .. "/editors/nvim")

      vim.lsp.config("blood", {
        cmd = { "blood", "lsp" },
        filetypes = { "blood" },
        root_markers = { "workspace.blood", "package.blood", ".git" },
      })
      vim.lsp.enable("blood")
    end,
  },
  {
    "nvim-treesitter/nvim-treesitter",
    opts = { ensure_installed = { "blood" } },
  },
}
