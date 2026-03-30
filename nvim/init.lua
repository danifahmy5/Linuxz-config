vim.g.mapleader = " "

vim.g.loaded_netrw = 1
vim.g.loaded_netrwPlugin = 1

-- Bootstrap lazy.nvim
local lazypath = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"

if not vim.loop.fs_stat(lazypath) then
  vim.fn.system({
    "git", "clone", "--filter=blob:none",
    "https://github.com/folke/lazy.nvim.git",
    lazypath
  })
end

vim.opt.rtp:prepend(lazypath)

require("lazy").setup({

  -- LSP
  { "neovim/nvim-lspconfig" },

  -- Autocomplete
  { "hrsh7th/nvim-cmp" },
  { "hrsh7th/cmp-nvim-lsp" },

  -- Treesitter
  { "nvim-treesitter/nvim-treesitter", build = ":TSUpdate" },

  -- Telescope
  {
    "nvim-telescope/telescope.nvim",
    dependencies = { "nvim-lua/plenary.nvim" }
  },

  -- File explorer
  { "stevearc/oil.nvim" },

  -- Keymap helper
  { "folke/which-key.nvim" },

  -- True Color
  { "ellisonleao/gruvbox.nvim" },
  { "olimorris/onedarkpro.nvim", priority = 1000 },
})


-- Setup oil
require("oil").setup({
  default_file_explorer = true,
  view_options = {
    show_hidden = true,
  },
})

-- One Dark Pro color schema
require("onedarkpro").setup({
  options = {
    transparency = false,
  }
})

require("telescope").setup({
  defaults = {
    file_ignore_patterns = {
      "node_modules",
      "vendor",
      ".git",
    },
  },
})

require("which-key").setup({
  preset = "modern",
})

-- Setup Intelephense (PHP LSP)
-- Neovim 0.11+: use vim.lsp.config/vim.lsp.enable
-- Backward compatible for older Neovim
if vim.lsp and vim.lsp.config then
  vim.lsp.config("intelephense", {
    root_markers = { "composer.json", ".git" },
  })
  vim.lsp.enable("intelephense")
else
  require("lspconfig").intelephense.setup({
    root_dir = require("lspconfig.util").root_pattern("composer.json", ".git"),
  })
end

-- Keymap
vim.keymap.set("n", "-", "<cmd>Oil<CR>")

vim.keymap.set("n", "<leader><leader>", "<cmd>Telescope find_files<cr>")
vim.keymap.set("n", "<leader>fg", "<cmd>Telescope live_grep<cr>")
vim.keymap.set("n", "<leader>d", ":%d<CR>", { desc = "Delete all content" })
vim.keymap.set("n", "<leader>y", ":%y<CR>", { desc = "Yank all content" })

-- Navigation history (VSCode-like back/forward)
vim.keymap.set("n", "<leader>h", "<C-o>", { desc = "History back" })
vim.keymap.set("n", "<leader>l", "<C-i>", { desc = "History forward" })
vim.keymap.set("n", "<leader>th", "<C-t>", { desc = "Tag stack back" })

vim.keymap.set("n", "<leader>p", function()
  if vim.o.paste then
    vim.o.paste = false
    vim.notify("Paste OFF", vim.log.levels.INFO)
  else
    vim.o.paste = true
    vim.notify("Paste ON", vim.log.levels.WARN)
  end
end)

vim.keymap.set("n", "<leader>e", function()
  local oil = require("oil")
  if vim.bo.filetype == "oil" then
    vim.cmd("bd")
  else
    oil.open()
  end
end)

vim.opt.statusline = "%f %h%m%r %{&paste?'[PASTE]':''} %= %y %p%% %l:%c"
vim.opt.termguicolors = true

-- Line numbers (seperti VS Code gutter)
vim.opt.number = true
vim.opt.relativenumber = false
vim.opt.signcolumn = "yes"
vim.opt.cursorline = true

vim.cmd("colorscheme onedark")

-- Laravel-aware gd (safe version)

local function laravel_goto_definition()
  local line = vim.api.nvim_get_current_line()

  -- Fast path: kalau bukan pattern Laravel yang kita handle,
  -- langsung serahkan ke LSP (biar `gd` lebih responsif)
  if not line:find("view%(")
    and not line:find("Inertia::render%(")
    and not line:find("inertia%(")
    and not line:find("Controller::class")
  then
    vim.lsp.buf.definition()
    return
  end

  local root = vim.fn.getcwd()

  local function file_exists(path)
    return vim.uv.fs_stat(path) ~= nil
  end

  local function open_first(paths)
    for _, p in ipairs(paths) do
      if file_exists(p) then
        vim.cmd.edit(vim.fn.fnameescape(p))
        return true
      end
    end
    return false
  end

  -- 1) Blade view('welcome')
  local view_name = string.match(line, "view%(%s*['\"]([%w%._/-]+)['\"]")
  if view_name then
    if open_first({
      "resources/views/" .. view_name:gsub("%.", "/") .. ".blade.php",
      "resources/views/" .. view_name:gsub("%.", "/") .. ".php",
    }) then
      return
    end
  end

  -- 2) Inertia/Vue page
  --    Inertia::render('Dashboard/Index')
  --    inertia('Dashboard/Index')
  local page = string.match(line, "Inertia::render%(%s*['\"]([%w%._/-]+)['\"]")
    or string.match(line, "inertia%(%s*['\"]([%w%._/-]+)['\"]")

  if page then
    local page_path = page:gsub("%.", "/")
    if open_first({
      "resources/js/Pages/" .. page_path .. ".vue",
      "resources/js/Pages/" .. page_path .. ".tsx",
      "resources/js/Pages/" .. page_path .. ".jsx",
      "resources/js/Pages/" .. page_path .. ".ts",
      "resources/js/Pages/" .. page_path .. ".js",
    }) then
      return
    end
  end

  -- 3) Controller method in routes
  --    [UserController::class, 'index']
  --    [Admin\\UserController::class, 'index']
  local controller, method = string.match(
    line,
    "([%w_\\]+Controller)::class%s*,%s*['\"]([%w_]+)['\"]"
  )

  if controller and method then
    local rel = controller:gsub("\\", "/")
    local candidates = {
      "app/Http/Controllers/" .. rel .. ".php",
      "app/" .. rel .. ".php",
    }

    if open_first(candidates) then
      vim.fn.search("function\\s\\+" .. method .. "\\s*(", "w")
      return
    end

    -- fallback search (lebih aman, tapi dipakai hanya kalau kandidat umum gagal)
    local simple = rel:match("([^/]+)$") or rel
    local found = vim.fs.find(simple .. ".php", {
      path = root,
      upward = false,
      type = "file",
      limit = 20,
    })

    if #found > 0 then
      vim.cmd.edit(vim.fn.fnameescape(found[1]))
      vim.fn.search("function\\s\\+" .. method .. "\\s*(", "w")
      return
    end
  end

  -- fallback LSP
  vim.lsp.buf.definition()
end

vim.keymap.set("n", "gd", laravel_goto_definition, { silent = true })
