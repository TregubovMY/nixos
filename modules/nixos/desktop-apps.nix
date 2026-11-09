# Declarative desktop package list — system.plan.md §5.4-§5.10, §5.1.1,
# §5.1.2. Placed here (system-level environment.systemPackages), NOT
# under modules/home/ as system-plan.md §3's aspirational structure
# eventually wants: home-manager isn't built in this repo yet (separate,
# later task per explicit priority order, 2026-08-10). This is a
# sequencing choice, not a permanent one — revisit once home-manager
# exists.
{ config, lib, pkgs, ... }:
{
  # Off-switch for RubyMine only. download.jetbrains.com answers HTTP 451
  # (geo/sanctions block) without the Throne proxy -- seen live during the
  # mimir-vm-full rehearsal (README, "Полная репетиция десктопа"). The
  # proxy only exists after the first boot (its VLESS config comes from
  # Bitwarden), so the first `nixos-install` of the real host would fail
  # on this one fetch. hosts/mimir sets it to false for the install and
  # flips it back once Throne is configured; everything else stays on.
  options.desktopApps.rubymine.enable = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = "Install JetBrains RubyMine (needs a proxy from RU networks, see comment).";
  };

  config = {
    environment.systemPackages = with pkgs; lib.optionals config.desktopApps.rubymine.enable [
      # §5.4 IDE / редакторы
      # jetbrains.ruby-mine, NOT jetbrains.rubymine (renamed upstream,
      # hyphenated to match rust-rover's convention — the old name doesn't
      # exist anymore, not even as an alias/throw). `nix search` looked
      # empty for BOTH names because it doesn't honor
      # nixpkgs.config.allowUnfree=true (only applies to a real pkgs
      # instance, not bare `nix search`'s own hermetic eval) — don't take
      # `nix search`'s silence on an unfree package as evidence it's gone;
      # verify with `NIXPKGS_ALLOW_UNFREE=1 nix eval --impure` instead.
      jetbrains.ruby-mine
    ] ++ [
      vscode
      # Android Studio — запрошено live 2026-08-19, вне исходной нумерации
      # system-plan.md §5.4. Unfree, тот же allowUnfree-путь, что и
      # RubyMine/Chrome/VSCode/Postman (см. nixpkgs.config.allowUnfree в
      # hosts/mimir/configuration.nix).
      android-studio

      # §5.5 AI coding agents — host-level packages for one-off interactive
      # use (system-plan.md §5.5); the isolated path is the agent VM,
      # modules/nixos/agent-vm.nix and docs/AGENT-VM.md.
      # claude-code behind the account-switching wrapper: `claude` and
      # `claude-use` (modules/nixos/packages/claude-accounts.nix, bin/claude-use).
      # Replaces the bare claude-code on purpose -- every launcher must pick
      # the account the same way.
      (callPackage ./packages/claude-accounts.nix { })
      opencode
      # GitLab CLI for br.rnds.pro MRs/issues/pipelines (ai-public/local/
      # gitlab.md); host is set by GITLAB_HOST in modules/home/glab.nix, the
      # read-only PAT goes in with `glab auth login` (Bitwarden, README).
      glab
      # Project-template tooling (llm-dev-template): OpenSpec CLI, and
      # lefthook + gitleaks for its pre-commit hooks -- so human commits on
      # the host pass the same guards as agent commits. (The sandbox has
      # the same three tools in its own tool env, same store paths.)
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

      # §5.9 Виртуализация — OVMF/spice-vdagent packages; libvirtd/
      # virt-manager themselves are enabled as services/programs below, not
      # packages here
      OVMFFull
      spice-vdagent

      # Заметки / трекинг времени / карточки — запрошено live 2026-08-13
      # (obsidian/awatcher) и 2026-08-19 (anki), вне исходной нумерации
      # system-plan.md §5.x.
      obsidian
      anki
      # awatcher, NOT the plain `activitywatch` package -- проверено live:
      # activitywatch's own aw-watcher-window исторически X11-only, а под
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

      # File manager (Win+E, asked for 2026-10-06; there was none at all,
      # and folders opened in VS Code). Nautilus: GTK4/libadwaita, follows
      # DMS's GTK theme, and DMS's own default Hyprland config already ships
      # a window rule for it (floating org.gnome.Nautilus, DMS
      # core/internal/config/embedded/hyprland.lua) -- the pairing its
      # authors use. Swapping it is: another package here, the command in
      # the Win+E bind (modules/home/hyprland.nix), the desktop id below.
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
      # GTK4 в той же теме. Внешние бинарники (unzip/zip/7z) он берёт из
      # PATH: unzip и zip лежат в modules/nixos/base.nix.
      file-roller
    ];

    # §5.1.2 Телефон ↔ ПК (решено 2026-08-10) — module auto-provides
    # kdePackages.kdeconnect-kde and opens the needed firewall ports
    # (TCP/UDP 1714-1764) itself -- to every address; with
    # remoteAccess.lanOnly, remote-access.nix narrows them to the LAN; simpler than doing it by hand in
    # networking.firewall.
    programs.kdeconnect.enable = true;

    # §5.8 Прокси-клиент — Throne (nekoray's successor). NOT a custom
    # AppImage/binary derivation as system-plan.md originally described:
    # verified (2026-08-10) it's now a plain nixpkgs package built from
    # source, with its own NixOS module that already solves the hard parts
    # (wraps the sing-box-backed core with the right capabilities via
    # setcap, auto-configures polkit for TUN-mode DNS so it doesn't need
    # repeated password prompts). tunMode.enable avoids needing full
    # setuid-root.
    programs.throne = {
      enable = true;
      tunMode.enable = true;
    };

    # §5.9 Виртуализация
    virtualisation.libvirtd.enable = true;
    programs.virt-manager.enable = true;
    # No libvirtd group membership here: users are host-specific, so
    # hosts/mimir/configuration.nix adds its user to "libvirtd".

    # What makes Nautilus a real file manager: GVfs (trash, USB/MTP mounts,
    # network shares -- without it those parts of the UI are dead), and the
    # default handler for folders. The default is system-wide
    # (/etc/xdg/mimeapps.list), not home-manager's xdg.mimeApps: that would
    # own ~/.config/mimeapps.list as a read-only link and refuse to replace
    # a file apps already wrote there. A user-level file still wins if it
    # exists. Before this, `xdg-mime query default inode/directory` said
    # code.desktop.
    services.gvfs.enable = true;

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
    xdg.mime.defaultApplications = {
      "inode/directory" = "org.gnome.Nautilus.desktop";
      # Без явного дефолта zip мог уходить в случайное приложение
      # (или ни в какое) -- те же причины system-wide, что выше.
      "application/zip" = "org.gnome.FileRoller.desktop";
      "application/x-7z-compressed" = "org.gnome.FileRoller.desktop";
      "application/x-tar" = "org.gnome.FileRoller.desktop";
      "application/gzip" = "org.gnome.FileRoller.desktop";
      "application/x-xz-compressed-tar" = "org.gnome.FileRoller.desktop";
    };
  };
}
