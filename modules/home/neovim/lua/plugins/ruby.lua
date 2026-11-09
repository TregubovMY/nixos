-- Стек Ruby -- см.
-- docs/superpowers/specs/2026-08-12-neovim-ruby-design.md. Импортирует
-- собственный extra lang.ruby из LazyVim как есть (LSP/форматтер ruby_lsp +
-- rubocop, парсер treesitter для ruby, nvim-dap-ruby, neotest-rspec -- всё
-- скачано и сверено с настоящим апстримным файлом перед написанием этого,
-- см. раздел "What was verified before writing this" дизайн-документа), затем
-- переопределяет только два сервера, которые он настраивает, чтобы они
-- обходили Mason (ruby-lsp/rubocop приходят из Nix, см. home.packages в
-- neovim.nix) -- `mason = false` исключает сервер из списка автоустановки
-- mason-lspconfig, не затрагивая то, как его настраивает nvim-lspconfig
-- (по-прежнему разрешает бинарь через $PATH). vim-rails не входит в extra ruby
-- у LazyVim (проверено в апстриме) -- добавлен отдельно, обычная спецификация
-- плагина lazy.nvim.
return {
  { import = "lazyvim.plugins.extras.lang.ruby" },
  {
    "neovim/nvim-lspconfig",
    opts = {
      servers = {
        ruby_lsp = { mason = false },
        rubocop = { mason = false },
      },
    },
  },
  { "tpope/vim-rails" },
}
