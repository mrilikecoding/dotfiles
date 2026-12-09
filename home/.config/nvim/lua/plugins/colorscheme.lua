-- Follows `termtheme` (~/.zsh/termtheme.zsh): reads ~/.config/ghostty/theme-current
-- at startup and watches it, so running nvim sessions switch too.
local theme_file = vim.fn.expand("~/.config/ghostty/theme-current")

local function apply_theme()
  local ok, lines = pcall(vim.fn.readfile, theme_file)
  local dark = ok and lines[1] ~= nil and lines[1]:lower():find("dark") ~= nil
  vim.o.background = dark and "dark" or "light"
  vim.cmd("colorscheme " .. (dark and "base16-atelier-dune" or "base16-atelier-dune-light"))
end

local function watch_theme()
  local handle = vim.uv.new_fs_event()
  if not handle then
    return
  end
  handle:start(theme_file, {}, function(err)
    handle:stop()
    handle:close()
    if err then
      return
    end
    vim.schedule(function()
      apply_theme()
      watch_theme()
    end)
  end)
end

return {
  {
    "RRethy/base16-nvim",
    config = function()
      apply_theme()
      if vim.fn.filereadable(theme_file) == 1 then
        watch_theme()
      end
    end,
  },
  -- Enable live preview when browsing colorschemes
  {
    "nvim-telescope/telescope.nvim",
    opts = {
      pickers = {
        colorscheme = {
          enable_preview = true,
        },
      },
    },
  },
  -- Colorful window separation
  {
    "nvim-zh/colorful-winsep.nvim",
    config = true,
    event = { "WinLeave" },
  },
}
