# Первое настоящее содержимое modules/home/* (dotfiles home-manager, а не
# просто инфраструктура) -- zsh + starship + eza + конфиг/алиасы git. См.
# docs/superpowers/specs/2026-08-11-shell-zellij-design.md, "Research
# findings" про подробности опций home-manager, подтверждённые здесь
# (автогенерируемые алиасы ls у eza, неустаревшая опция `settings` у git,
# автоматическая интеграция starship с zsh).
{ ... }:
{
  programs.zsh = {
    enable = true;
    autosuggestion.enable = true;
    syntaxHighlighting.enable = true;
    historySubstringSearch = {
      enable = true;
      # Вверх/Вниз ищут в истории по уже набранному. По умолчанию
      # home-manager привязывает только "^[[A"/"^[[B" (обычный режим
      # курсора), но zsh переводит терминал в режим курсора приложения
      # (terminfo smkx), пока работает редактор строки, и тогда Ghostty шлёт
      # "^[OA"/"^[OB" -- привязка молча никогда не срабатывала ("поиск по
      # командам сломался", 2026-10-20). Привязаны обе формы. Не проверено
      # вживую: написано в песочнице без сессии хоста; если Вверх всё равно
      # просто листает историю, запустите `cat -v` и нажмите Вверх, чтобы
      # увидеть, какую последовательность шлёт ваш терминал.
      searchUpKey = [ "^[[A" "^[OA" ];
      searchDownKey = [ "^[[B" "^[OB" ];
    };
    # Ctrl+Влево/Вправо = переход по словам. Ghostty шлёт xterm-подобные
    # "\e[1;5D"/"\e[1;5C"; в emacs-раскладке zsh для них нет привязки,
    # поэтому «хвост» набирался буквально (";5C", сообщено вживую).
    # forward-word также входит в ZSH_AUTOSUGGEST_PARTIAL_ACCEPT_WIDGETS по
    # умолчанию у zsh-autosuggestions, поэтому Ctrl+Вправо принимает серую
    # подсказку по одному слову -- именно то поведение, которое просили.
    # "\e[5C"/"\e[5D" покрывают терминалы, опускающие "1;".
    initContent = ''
      # В терминалах JetBrains Podman должен работать как клиент хостового
      # сокета. IDE в отдельном user namespace (например Android Studio под
      # bwrap) может видеть общий /run/user, но не читать окружение живого
      # pause-процесса. Локальный Podman тогда удаляет его PID-файл
      # (https://github.com/podman-container-tools/podman/issues/29986).
      # `docker` у нас указывает на Podman, который выбирает удалённый режим
      # по CONTAINER_HOST. Экспорт нужен и дочерним процессам вроде bin/dev.
      if [[ $TERMINAL_EMULATOR == JetBrains-* && -n $XDG_RUNTIME_DIR &&
            -z ''${CONTAINER_HOST:-} && -z ''${CONTAINER_CONNECTION:-} ]]; then
        export CONTAINER_HOST="unix://$XDG_RUNTIME_DIR/podman/podman.sock"
      fi

      # Ctrl+Влево/Вправо и Ctrl+Backspace перескакивали/удаляли целый путь
      # за раз, а не останавливались на каждом "/" (сообщено вживую
      # 2026-10-19) -- проблема не в bindkey: $WORDCHARS по умолчанию у zsh
      # ("*?_-.[]~=/&;!#$%^(){}<>") включает сам "/", поэтому
      # forward-word/backward-word/kill-word считают весь путь одним
      # словом. Вырезание только "/" (а не жёсткое задание остального
      # значения по умолчанию, на случай если zsh поменяет его в апстриме)
      # делает каждый сегмент пути отдельным словом для всех четырёх
      # виджетов ниже, не затрагивая ничего другого в WORDCHARS (точки в
      # именах файлов и т.п.).
      WORDCHARS=''${WORDCHARS//\//}

      bindkey '^[[1;5C' forward-word
      bindkey '^[[1;5D' backward-word
      bindkey '^[[5C' forward-word
      bindkey '^[[5D' backward-word
      # Ctrl+Backspace / Ctrl+Delete = удалить слово назад / вперёд (были
      # не привязаны, сообщено 2026-10-06). Ghostty шлёт ^H для Ctrl+Backspace
      # (обычный Backspace -- \x7f, так что ^H свободен) или \e[27;5;127~ с
      # modifyOtherKeys, и \e[3;5~ для Ctrl+Delete (ghostty
      # src/input/function_keys.zig).
      bindkey '^H' backward-kill-word
      bindkey '^[[27;5;127~' backward-kill-word
      bindkey '^[[3;5~' kill-word

      # Дополнение по куску имени (2026-11-13): `git checkout 1313<Tab>` ->
      # feature/SENTINEL-1313. По умолчанию zsh ищет только по НАЧАЛУ имени и
      # с учётом регистра. matcher-list пробуется слева направо, следующий --
      # только если предыдущий ничего не нашёл, так что обычное дополнение
      # по началу не меняется:
      #   "" (пустой)              -- точное совпадение начала (как было);
      #   m:{a-zA-Z}={A-Za-z}       -- без учёта регистра (sentinel -> SENTINEL);
      #   r:|[._/-]=* r:|=*         -- по частям через разделители (f/S-13);
      #   l:|=* r:|=*               -- подстрока в любом месте (1313).
      # Проверено в zpty: `git checkout 1313` + Tab переключает на ветку.
      # Справка: zshcompsys, "Completion Matching Control".
      zstyle ':completion:*' matcher-list "" 'm:{a-zA-Z}={A-Za-z}' 'r:|[._/-]=* r:|=*' 'l:|=* r:|=*'

    '';
    shellAliases = {
      # Предпочесть системный Claude Code старым npm-шимам mise.
      claude = "/run/current-system/sw/bin/claude";
      # ai (bin/ai): claude на хосте; `aiv` то же самое в VM агентов
      # (agent-vm, папка должна быть в agentVm.mounts). Сессии общие.
      # (sclaude/ais/aih и дополнение agent-sandbox ушли вместе с
      # песочницей в ветку `agent-sandbox`, 2026-11-02.)
      aiv = "ai --vm";
      # То же для opencode (корпоративный GLM через LiteLLM, 2026-11-13):
      # `aio` -- на хосте, `aiov` -- в VM агентов.
      aio = "ai --opencode";
      aiov = "ai --opencode --vm";
      ".." = "cd ..";
      "..." = "cd ../..";
      gs = "git status";
      gc = "git commit";
      gp = "git push";
      gl = "git pull";
      gd = "git diff";
    };
  };

  # Привязки клавиш fzf для zsh: Ctrl+R = нечёткий поиск по всей истории
  # команд (набрать несколько букв любой части команды, Enter вставляет её),
  # Ctrl+T = выбрать файл, Alt+C = перейти в каталог. fzf уже был установлен
  # (base.nix, его использует `zi` у zoxide); это только добавляет интеграцию с zsh.
  # Работает только в английской раскладке: Ctrl+кириллица доходит до терминала
  # без управляющего кода (см. docs/DAILY-WORKFLOW.md, "Русская раскладка").
  programs.fzf = {
    enable = true;
    enableZshIntegration = true;
  };

  programs.eza = {
    enable = true;
    enableZshIntegration = true; # автоматически генерирует алиасы
      # ls/ll/la/lt/lla -- подтверждено чтением исходника собственного
      # модуля eza.nix у home-manager в закреплённой ревизии этого
      # репозитория, а не предположено.
    git = true; # добавляет --git в генерируемый алиас `eza` -- показывает
      # маркеры статуса git (изменён/не отслеживается и т.д.) прямо в листингах
  };

  programs.starship.enable = true; # интеграция с zsh включается сама, как
    # только programs.zsh.enable = true (подтверждено через eval, см.
    # дизайн-документ) -- пресет приглашения по умолчанию, собственного
    # содержимого starship.toml пока нет.

  programs.git = {
    enable = true;
    # programs.git.aliases/extraConfig в закреплённом home-manager этого
    # репозитория устарели (подтверждено настоящим предупреждением eval) --
    # актуальная, неустаревшая форма -- этот единый attrset `settings`.
    settings = {
      alias = {
        co = "checkout";
        br = "branch";
        st = "status";
      };
      init.defaultBranch = "main";
      pull.rebase = true;
      # Ходить на GitHub по SSH, даже если remote/зависимость (go mod,
      # bundler, npm git-deps) записан как https://. `git config --global`
      # здесь не работает: ~/.config/git/config -- симлинк в nix store
      # (home-manager), поэтому значение хранится декларативно. То же правило
      # для корпоративного GitLab -- в локальных настройках
      # (local.example/default.nix).
      # (2026-11-11) Аутентификация у нас только через
      # SSH-агент Bitwarden, https-логина/токена на машине нет. Remote с
      # https://github.com/... (clone по ссылке с сайта) иначе просит
      # Username/Password и на push отвечает "Repository not found" --
      # GitHub так маскирует отказ в доступе к приватному репозиторию.
      url."git@github.com:".insteadOf = "https://github.com/";
      # Идентичность (user.name/user.email, включая отдельную для папки
      # работодателя через includeIf) здесь НЕ задаётся: она в локальных
      # настройках (local.example/default.nix), в git её нет. Выбор ключа SSH
      # тоже не управляется Nix -- ~/.ssh/config лежит в Bitwarden (README,
      # «Секреты»).
    };
  };
}
