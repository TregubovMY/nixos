# Базовый LazyVim, см. docs/superpowers/specs/2026-08-11-neovim-base-design.md.
# Стек Ruby (LSP/rubocop/treesitter/vim-rails/rspec/dap) добавлен поверх,
# см. docs/superpowers/specs/2026-08-12-neovim-ruby-design.md. Вендорный
# стартовый конфиг лежит в ./neovim/ (свежо скачан из LazyVim/starter, а не
# предположен -- см. раздел "What was verified before writing this"
# дизайн-документа), а не подключён вживую -- тот же прецедент «вендорить, а
# не ссылаться вживую», что у modules/nixos/secure-boot-test/. По-настоящему
# нечист во время работы: lua/config/lazy.lua при первом запуске сам
# выполняет bootstrap lazy.nvim через `git clone`, а затем lazy.nvim клонирует
# каждый плагин LazyVim по умолчанию. Не обходится -- это принятая цена
# выбора LazyVim (запрошен) вместо полностью декларативной альтернативы вроде
# nixvim.
{ config, lib, pkgs, osConfig, ... }:
let
  # Каждый файл ./neovim -> симлинк ПРЯМО на файл в checkout (2026-11-13,
  # просьба «конфиги только на чтение»): правка ~/.config/nvim/lua/... на месте
  # меняет файл репозитория, switch не нужен. Раньше было
  # `source = ./neovim; recursive = true` -- файлы вели в /nix/store (только
  # чтение). Пофайлово, а не одной ссылкой на каталог: ~/.config/nvim остаётся
  # обычным каталогом, где nvim/lazy.nvim сами пишут lazy-lock.json и
  # lazyvim.json, и switch не упирается в уже существующий каталог.
  # Новый файл: создать в modules/home/neovim/ и сделать switch (ссылку на
  # файл, созданный прямо в ~/.config/nvim, Nix не заведёт -- он останется вне
  # git). Путь к checkout -- опция repoCheckout (hosts/common.nix, по умолчанию
  # ~/code/nixos, куда его кладёт bin/install-host); если репозиторий лежит в
  # другом месте, а опция не задана, ссылки будут битыми.
  repoDir = "${osConfig.repoCheckout}/modules/home/neovim";
  files = dir:
    lib.concatLists (lib.mapAttrsToList
      (name: type:
        if type == "directory" then map (f: "${name}/${f}") (files (dir + "/${name}"))
        else [ name ])
      (builtins.readDir dir));
in
{
  programs.neovim.enable = true;
  # Задано явно, чтобы убрать предупреждения eval home-manager «значение по
  # умолчанию изменилось» (новое значение по умолчанию -- false, начиная с
  # home.stateVersion 26.05; у нас 24.05, который всё ещё получает прежнее
  # true). false, то есть новое значение по умолчанию: LazyVim и его плагины
  # написаны на Lua, ничто здесь не использует провайдеры remote-plugin Ruby
  # или Python у Neovim (ruby-lsp/rubocop ниже -- отдельные программы, а не
  # провайдеры), а их отказ держит гем neovim и окружение python вне
  # closure. `:checkhealth` просто перечислит провайдеры как отключённые.
  programs.neovim.withRuby = false;
  programs.neovim.withPython3 = false;

  # Набору плагинов LazyVim по умолчанию (не зависящему от языка) нужны эти
  # программы в PATH во время работы -- их не ставит ни lazy.nvim, ни mason,
  # поэтому они объявлены здесь явно: ripgrep (telescope live_grep), fd
  # (telescope find_files), компилятор C (nvim-treesitter компилирует
  # парсеры во время работы), lazygit (привязка <leader>gg по умолчанию в
  # LazyVim вызывает его в оболочке), git (собственная интеграция LazyVim с
  # git -- тоже объявлен здесь, а не просто предполагается наличие через
  # shell.nix, чтобы этот модуль был самодостаточен, если импортировать
  # только его).
  #
  # home.packages, а не programs.neovim.extraPackages: extraPackages оборачивает
  # их в собственную PATH-прослойку neovim, невидимую для подоболочек, которые
  # запускают `:!lazygit` и т.п. из neovim; home.packages кладёт их в
  # настоящий $PATH пользователя, а именно он нужен привязкам LazyVim и
  # treesitter на самом деле.
  #
  # ruby-lsp/rubocop: намеренно Nix, а не Mason -- см.
  # docs/superpowers/specs/2026-08-12-neovim-ruby-design.md, "Decision:
  # Mason vs Nix". lua/plugins/ruby.lua ставит `mason = false` на обе записи
  # серверов, чтобы nvim-lspconfig разрешал их из $PATH, а не
  # mason-lspconfig устанавливал их автоматически.
  home.packages = with pkgs; [ ripgrep fd gcc lazygit git ruby-lsp rubocop ];

  xdg.configFile = lib.listToAttrs (map
    (f: lib.nameValuePair "nvim/${f}" {
      source = config.lib.file.mkOutOfStoreSymlink "${repoDir}/${f}";
    })
    (files ./neovim));

  # Раньше не было задано вовсе -- yazi (modules/home/yazi.nix) откатывается
  # на то, что говорит `$EDITOR`, для своего действия "open" над текстовым
  # файлом; просили вживую 2026-10-19 связать просмотр в yazi и LazyVim этого
  # модуля в один поток «перейти (zoxide) → просмотреть (yazi) → править
  # (этот)». VISUAL тоже -- некоторые инструменты (например `crontab -e`,
  # запасной вариант git, когда core.editor не задан) проверяют его вместо
  # EDITOR или вдобавок к нему.
  home.sessionVariables = {
    EDITOR = "nvim";
    VISUAL = "nvim";
  };
}
