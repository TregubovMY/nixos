# Декларативный список десктопных пакетов — system.plan.md §5.4-§5.10, §5.1.1,
# §5.1.2. Лежит здесь (системный environment.systemPackages), а НЕ в
# modules/home/, как в итоге хочет идеальная структура из system-plan.md §3:
# home-manager в этом репозитории ещё не собран (отдельная, более поздняя
# задача по явному порядку приоритетов, 2026-08-10). Это выбор по
# очерёдности, а не постоянное решение — пересмотреть, когда home-manager
# появится.
{ config, lib, pkgs, ... }:
{
  # Выключатель только для RubyMine. download.jetbrains.com отвечает HTTP 451
  # (блокировка по гео/санкциям) без прокси Throne -- замечено вживую во
  # время репетиции mimir-vm-full (README, "Полная репетиция десктопа").
  # Прокси появляется только после первой загрузки (его конфиг VLESS берётся
  # из Bitwarden), поэтому первый `nixos-install` настоящего хоста упал бы
  # именно на этой загрузке. hosts/mimir ставит false на время установки и
  # возвращает обратно, когда Throne настроен; всё остальное остаётся включённым.
  options.desktopApps.rubymine.enable = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = "Install JetBrains RubyMine (needs a proxy from RU networks, see comment).";
  };

  options.desktopApps.orca.enable = lib.mkEnableOption "Orca Desktop on the NixOS host";

  config = {
    environment.systemPackages = with pkgs; lib.optionals config.desktopApps.rubymine.enable [
      # §5.4 IDE / редакторы
      # jetbrains.ruby-mine, а НЕ jetbrains.rubymine (переименован в
      # апстриме, через дефис по образцу rust-rover — старого имени больше
      # нет, даже как алиаса/throw). `nix search` казался пустым для ОБОИХ
      # имён, потому что он не учитывает nixpkgs.config.allowUnfree=true
      # (оно действует только на настоящий экземпляр pkgs, а не на
      # герметичный eval самого голого `nix search`) — не принимайте
      # молчание `nix search` про unfree-пакет за доказательство, что его
      # больше нет; проверяйте через `NIXPKGS_ALLOW_UNFREE=1 nix eval --impure`.
      jetbrains.ruby-mine
    ] ++ lib.optionals config.desktopApps.orca.enable [
      (let
        pname = "orca-ide";
        version = "1.4.284";
        src = fetchurl {
          url = "https://github.com/stablyai/orca/releases/download/v${version}/orca-linux.AppImage";
          hash = "sha256-e0TtbawTKoN4SRVmOP2pJtt0uU6gFL2kaATHsYGDmiA=";
        };
        contents = appimageTools.extract { inherit pname version src; };
      in appimageTools.wrapType2 {
        inherit pname version src;
        extraInstallCommands = ''
          install -Dm444 ${contents}/orca-ide.desktop "$out/share/applications/orca-ide.desktop"
          substituteInPlace "$out/share/applications/orca-ide.desktop" \
            --replace-fail 'Exec=AppRun %U' 'Exec=orca-ide %U'
          cp -r ${contents}/usr/share/icons "$out/share/icons"
        '';
        meta = {
          description = "Desktop workspace for coding agents";
          homepage = "https://www.onorca.dev/";
          license = lib.licenses.mit;
          platforms = [ "x86_64-linux" ];
          mainProgram = pname;
        };
      })
    ] ++ [
      vscode
      # Android Studio — запрошено live 2026-08-19, вне исходной нумерации
      # system-plan.md §5.4. Unfree, тот же allowUnfree-путь, что и
      # RubyMine/Chrome/VSCode/Postman (см. nixpkgs.config.allowUnfree в
      # hosts/mimir/configuration.nix).
      android-studio

      # §5.5 AI-агенты для кода — пакеты уровня хоста для разового
      # интерактивного использования (system-plan.md §5.5); изолированный
      # путь — отдельный flake agent-vm, см. docs/AGENT-VM.md.
      claude-code
      (writeShellScriptBin "ai" (builtins.readFile ../../bin/ai))
      # opencode -- из npm (~/.npm-global, ставит modules/home/mise.nix,
      # opencodeNpm), не из nixpkgs: так же, как Claude Code, и сразу v2
      # (@opencode/cli). Здесь только команда-обёртка в системном PATH.
      (writeShellScriptBin "opencode" ''
        oc="''${NPM_CONFIG_PREFIX:-$HOME/.npm-global}/bin/opencode"
        if [ ! -x "$oc" ]; then
          echo "opencode: нет $oc -- поставьте: make agents-update (или npm install -g --prefix ~/.npm-global @opencode/cli)" >&2
          exit 127
        fi
        exec "$oc" "$@"
      '')
      # GitHub CLI (2026-11-13): `gh auth login` один раз, токен -- в
      # Bitwarden (README, «Секреты»). В VM агентов gh уже был.
      gh
      # CLI GitLab для MR/issues/pipelines корпоративного GitLab (хост -- GITLAB_HOST в локальных настройках; ai-public/local/
      # gitlab.md); PAT
      # только на чтение вводится через `glab auth login` (Bitwarden, README).
      glab
      # Инструменты проектного шаблона (llm-dev-template): OpenSpec CLI, а
      # также lefthook + gitleaks для его pre-commit-хуков -- чтобы
      # человеческие коммиты на хосте проходили те же проверки, что и коммиты
      # агентов. (В песочнице те же три инструмента лежат в её собственном
      # окружении инструментов, те же store-пути.)
      openspec
      lefthook
      gitleaks

      # §6/§7 Секреты — Bitwarden Desktop, не CLI (`bitwarden-cli`): нужен
      # GUI-клиент с собственным SSH-agent (Settings → SSH agent), который
      # отдаёт ssh приватные ключи из разблокированного vault'а напрямую,
      # без passphrase-защищённого файла на диске — см. SSH_AUTH_SOCK в
      # modules/nixos/hyprland.nix. GPL-3.0, allowUnfree не нужен
      # (проверено `nix eval nixpkgs#bitwarden-desktop.meta.license`).
      bitwarden-desktop

      # §5.6 Коммуникация / браузер
      telegram-desktop
      google-chrome

      # §5.7 API / сеть
      postman
      # bruno -- запрошено live 2026-10-19. MIT, не unfree. Берём не
      # nixpkgs#bruno (4.0.0, не понимает opencollection.yml: "The
      # collection is not valid"), а свежий апстрим-релиз из GitHub --
      # см. modules/nixos/packages/bruno.nix.
      (callPackage ./packages/bruno.nix { })

      # §5.1.1 Удалённый стол (обе стороны — сервер и клиент, решено
      # 2026-08-10)
      wayvnc
      remmina

      # §5.10 Медиа
      mpv
      yt-dlp
      pavucontrol
      playerctl

      # §5.9 Виртуализация — пакеты OVMF/spice-vdagent; сами libvirtd/
      # virt-manager включены ниже как службы/программы, а не пакеты здесь
      OVMFFull
      spice-vdagent

      # Заметки / трекинг времени / карточки — запрошено live 2026-08-13
      # (obsidian/awatcher) и 2026-08-19 (anki), вне исходной нумерации
      # system-plan.md §5.x.
      obsidian
      anki
      # awatcher, а НЕ обычный пакет `activitywatch` -- проверено live:
      # aw-watcher-window у activitywatch исторически только для X11, а под
      # Wayland/Hyprland требует отдельный aw-watcher-window-wayland,
      # который сами авторы ActivityWatch называют слабо поддерживаемым
      # (github.com/ActivityWatch/aw-watcher-window-wayland). awatcher
      # (github.com/2e3s/awatcher) — самостоятельный, лучше поддерживаемый
      # трекер с полной поддержкой Hyprland через протокол wlr
      # foreign-toplevel-management (окна) + ext-idle-notify-v1 (AFK), и
      # умеет работать в bundle-режиме (aw-server-rust + сам трекер в одном
      # бинарнике, без отдельной установки activitywatch) -- поэтому
      # только этот пакет, без activitywatch/aw-qt рядом.
      awatcher

      # LocalSend — запрошено live 2026-08-26: безопасный и удобный способ
      # передавать файлы коллегам в локальной (рабочей) сети без
      # облака/почты. AirDrop-подобный: mDNS-обнаружение устройств в LAN,
      # передача по TLS, кроссплатформенный клиент есть и на
      # Windows/macOS/телефоне — так что не требует, чтобы у собеседника
      # тоже был NixOS/Linux.
      #
      # Сама firewall-порт себе не открывает (в отличие от kdeconnect ниже):
      # 53317 TCP+UDP открыт в modules/nixos/remote-access.nix (с 2026-10-20,
      # сначала это сознательно не делалось по просьбе не трогать firewall).
      # Отправка файлов наружу порт не требует.
      localsend

      # Файловый менеджер (Win+E, запрошено 2026-10-06; до этого его не было
      # вовсе, а папки открывались в VS Code). Nautilus: GTK4/libadwaita,
      # следует GTK-теме DMS, а в собственный конфиг Hyprland по умолчанию у
      # DMS уже входит правило окна для него (плавающий org.gnome.Nautilus,
      # DMS core/internal/config/embedded/hyprland.lua) -- связка, которой
      # пользуются его авторы. Заменить его: другой пакет здесь, команда в
      # бинде Win+E (modules/home/hyprland.nix), desktop id ниже.
      nautilus

      # Офисные документы (docx/xlsx/pptx/odt и т.п.) -- запрошено live
      # 2026-10-19: до этого на системе не было ни одного офисного
      # пакета. Раньше был libreoffice-fresh (свежее OOXML-совместимость),
      # но с 2026-08-11 (nixpkgs aliases.nix) апстрим сменил схему версий:
      # fresh/still -- deprecated-алиасы на libreoffice-stable, и их
      # использование даёт evaluation warning. Поэтому просто libreoffice.
      # Словари hunspell -- без них проверка орфографии в LibreOffice
      # пустая; ru + en.
      # XML отдельной программой не открывается намеренно: это текст,
      # его открывают VS Code / neovim.
      libreoffice
      hunspell
      hunspellDicts.ru_RU
      hunspellDicts.en_US
      # PDF -- тоже не было просмотрщика. evince: GTK, в одной
      # теме с Nautilus; открывает и PDF, и DjVu/PS/CBZ.
      evince

      # Архиваторы в GUI (запрошено 2026-10-26: zip не открывался в
      # Nautilus). Сам Nautilus архивы не читает -- нужен отдельный
      # обработчик; file-roller (GNOME Archive Manager) -- парный к нему,
      # GTK4 в той же теме. Внешние бинарники (unzip/zip/7zz/unrar/unar) он
      # берёт из PATH (modules/nixos/base.nix).
      file-roller

      # Базовые десктоп-приложения для типовых форматов файлов (запрошено
      # 2026-12-29: не было просмотрщика картинок, блокнота, читалки книг,
      # калькулятора, превью видео/картинок). Подобраны GTK4/libadwaita в
      # одной теме с Nautilus/Evince/File Roller:
      # - loupe: просмотр изображений (PNG/JPG/WebP/GIF/SVG/AVIF/HEIC/BMP/TIFF);
      # - gnome-text-editor: лёгкий текстовый редактор (TXT/LOG/MD/INI/CONF),
      #   в диалоге открытия/сохранения умеет явно выбирать CP1251/KOI8-R/UTF-8;
      # - foliate: электронные книги (EPUB/FB2/MOBI/AZW3/CBZ/CBR);
      # - gnome-calculator: калькулятор (правило float для org.gnome.Calculator
      #   уже есть в hyprland.lua);
      # - gnome-font-viewer: просмотр шрифтов (TTF/OTF/WOFF);
      # - ffmpegthumbnailer + glycin-loaders: генерация превью видео и
      #   современных форматов картинок в Nautilus (вместе с pathsToLink ниже).
      loupe
      gnome-text-editor
      foliate
      gnome-calculator
      gnome-font-viewer
      ffmpegthumbnailer
      glycin-loaders
    ];

    # §5.1.2 Телефон ↔ ПК (решено 2026-08-10) — модуль сам ставит
    # kdePackages.kdeconnect-kde и открывает нужные порты firewall
    # (TCP/UDP 1714-1764) -- для всех адресов; при
    # remoteAccess.lanOnly remote-access.nix сужает их до LAN; проще, чем
    # делать это вручную в networking.firewall.
    programs.kdeconnect.enable = true;

    # §5.8 Прокси-клиент — Throne (преемник nekoray). НЕ собственная
    # деривация AppImage/бинарника, как первоначально описывал
    # system-plan.md: проверено (2026-08-10), что теперь это обычный пакет
    # nixpkgs, собираемый из исходников, со своим модулем NixOS, который
    # уже решает трудные части (оборачивает ядро на sing-box нужными
    # capabilities через setcap, автоматически настраивает polkit для DNS в
    # режиме TUN, чтобы не требовались повторные запросы пароля).
    # tunMode.enable избавляет от необходимости в полноценном setuid-root.
    programs.throne = {
      enable = true;
      tunMode.enable = true;
    };

    # §5.9 Виртуализация
    virtualisation.libvirtd.enable = true;
    # Windows 11 требует TPM 2.0. Эмулятор даёт каждой VM отдельный TPM,
    # поэтому физический модуль хоста остаётся в распоряжении NixOS.
    virtualisation.libvirtd.qemu.swtpm.enable = true;
    programs.virt-manager.enable = true;
    # В группу libvirtd пользователь НЕ добавляется (hosts/common.nix,
    # комментарий у extraGroups: группа = root без пароля): virt-manager при
    # подключении спрашивает пароль через polkit.

    # Что делает Nautilus настоящим файловым менеджером: GVfs (корзина,
    # монтирование USB/MTP, сетевые ресурсы -- без него эти части
    # интерфейса мертвы) и обработчик папок по умолчанию. Умолчание задано на
    # уровне всей системы (/etc/xdg/mimeapps.list), а не через xdg.mimeApps
    # home-manager: тот владел бы ~/.config/mimeapps.list как ссылкой только
    # для чтения и отказался бы заменять файл, который приложения уже там
    # записали. Пользовательский файл всё равно приоритетнее, если он есть.
    # До этого `xdg-mime query default inode/directory` отвечал code.desktop.
    services.gvfs.enable = true;
    # Без этого NixOS не линкует файлы .thumbnailer (ffmpegthumbnailer, glycin,
    # evince) в /run/current-system/sw/share/thumbnailers, и Nautilus не рисует
    # превью видео и части форматов изображений.
    environment.pathsToLink = [ "share/thumbnailers" ];

    # Шрифты для документов (LibreOffice не показывал текст docx, 2026-10-26).
    # До этого на системе был ТОЛЬКО Nerd Font из modules/nixos/hyprland.nix:
    # ни Liberation (метрически совместим с Times New Roman/Arial/Courier --
    # на них LibreOffice подменяет шрифты из docx), ни кириллического
    # текстового шрифта. Гипотеза, не подтверждена: без них docx мог
    # рендериться пустым. carlito/caladea -- метрические замены Calibri и
    # Cambria (шрифты по умолчанию в современном Word). fonts.packages
    # мерджится со списком из hyprland.nix.
    fonts.packages = with pkgs; [
      liberation_ttf
      dejavu_fonts
      noto-fonts
      carlito
      caladea
    ];
    # Системные ассоциации форматов (/etc/xdg/mimeapps.list; пользовательский
    # ~/.config/mimeapps.list приоритетнее и не затирается). Имена .desktop для
    # LibreOffice в nixpkgs без префикса libreoffice- (writer/calc/impress —
    # проверено по /run/current-system/sw/share/applications/).
    xdg.mime.defaultApplications = {
      "inode/directory" = "org.gnome.Nautilus.desktop";

      # Изображения -> Loupe
      "image/png" = "org.gnome.Loupe.desktop";
      "image/jpeg" = "org.gnome.Loupe.desktop";
      "image/webp" = "org.gnome.Loupe.desktop";
      "image/gif" = "org.gnome.Loupe.desktop";
      "image/bmp" = "org.gnome.Loupe.desktop";
      "image/tiff" = "org.gnome.Loupe.desktop";
      "image/svg+xml" = "org.gnome.Loupe.desktop";
      "image/avif" = "org.gnome.Loupe.desktop";
      "image/heif" = "org.gnome.Loupe.desktop";
      "image/heic" = "org.gnome.Loupe.desktop";
      "image/x-icon" = "org.gnome.Loupe.desktop";

      # Видео и аудио -> mpv
      "video/mp4" = "mpv.desktop";
      "video/x-matroska" = "mpv.desktop";
      "video/webm" = "mpv.desktop";
      "video/x-msvideo" = "mpv.desktop";
      "video/quicktime" = "mpv.desktop";
      "video/mpeg" = "mpv.desktop";
      "video/ogg" = "mpv.desktop";
      "video/x-flv" = "mpv.desktop";
      "video/x-ms-wmv" = "mpv.desktop";
      "audio/mpeg" = "mpv.desktop";
      "audio/flac" = "mpv.desktop";
      "audio/ogg" = "mpv.desktop";
      "audio/wav" = "mpv.desktop";
      "audio/x-wav" = "mpv.desktop";
      "audio/mp4" = "mpv.desktop";
      "audio/aac" = "mpv.desktop";
      "audio/opus" = "mpv.desktop";
      "audio/webm" = "mpv.desktop";
      "audio/x-matroska" = "mpv.desktop";

      # Обычный текст -> GNOME Text Editor (XML/код по-прежнему открываются
      # через VS Code / neovim по выбору пользователя)
      "text/plain" = "org.gnome.TextEditor.desktop";
      "text/markdown" = "org.gnome.TextEditor.desktop";
      "text/x-log" = "org.gnome.TextEditor.desktop";

      # PDF / DjVu / PS -> Evince
      "application/pdf" = "org.gnome.Evince.desktop";
      "image/vnd.djvu" = "org.gnome.Evince.desktop";
      "image/vnd.djvu+multipage" = "org.gnome.Evince.desktop";
      "application/postscript" = "org.gnome.Evince.desktop";

      # Электронные книги и комиксы -> Foliate
      "application/epub+zip" = "com.github.johnfactotum.Foliate.desktop";
      "application/x-fictionbook+xml" = "com.github.johnfactotum.Foliate.desktop";
      "application/x-mobipocket-ebook" = "com.github.johnfactotum.Foliate.desktop";
      "application/vnd.amazon.mobi8-ebook" = "com.github.johnfactotum.Foliate.desktop";
      "application/vnd.comicbook+zip" = "com.github.johnfactotum.Foliate.desktop";
      "application/vnd.comicbook-rar" = "com.github.johnfactotum.Foliate.desktop";

      # Офисные документы -> LibreOffice
      "application/msword" = "writer.desktop";
      "application/vnd.openxmlformats-officedocument.wordprocessingml.document" = "writer.desktop";
      "application/vnd.oasis.opendocument.text" = "writer.desktop";
      "application/rtf" = "writer.desktop";
      "text/rtf" = "writer.desktop";
      "application/vnd.ms-excel" = "calc.desktop";
      "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" = "calc.desktop";
      "application/vnd.oasis.opendocument.spreadsheet" = "calc.desktop";
      "text/csv" = "calc.desktop";
      "application/vnd.ms-powerpoint" = "impress.desktop";
      "application/vnd.openxmlformats-officedocument.presentationml.presentation" = "impress.desktop";
      "application/vnd.oasis.opendocument.presentation" = "impress.desktop";

      # Архивы -> File Roller
      "application/zip" = "org.gnome.FileRoller.desktop";
      "application/x-7z-compressed" = "org.gnome.FileRoller.desktop";
      "application/vnd.rar" = "org.gnome.FileRoller.desktop";
      "application/x-rar" = "org.gnome.FileRoller.desktop";
      "application/x-rar-compressed" = "org.gnome.FileRoller.desktop";
      "application/x-tar" = "org.gnome.FileRoller.desktop";
      "application/gzip" = "org.gnome.FileRoller.desktop";
      "application/x-compressed-tar" = "org.gnome.FileRoller.desktop";
      "application/x-bzip2" = "org.gnome.FileRoller.desktop";
      "application/x-bzip-compressed-tar" = "org.gnome.FileRoller.desktop";
      "application/x-xz" = "org.gnome.FileRoller.desktop";
      "application/x-xz-compressed-tar" = "org.gnome.FileRoller.desktop";
      "application/zstd" = "org.gnome.FileRoller.desktop";
      "application/x-zstd-compressed-tar" = "org.gnome.FileRoller.desktop";

      # Шрифты -> GNOME Font Viewer
      "font/ttf" = "org.gnome.font-viewer.desktop";
      "font/otf" = "org.gnome.font-viewer.desktop";
      "font/woff" = "org.gnome.font-viewer.desktop";
      "font/woff2" = "org.gnome.font-viewer.desktop";
      "application/x-font-ttf" = "org.gnome.font-viewer.desktop";
      "application/x-font-otf" = "org.gnome.font-viewer.desktop";
    };
  };
}
