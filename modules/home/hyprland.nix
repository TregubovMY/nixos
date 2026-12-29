# Настоящий конфиг рабочего стола Hyprland -- теперь на основе DankMaterialShell
# (DMS), десктоп-шелла на Quickshell, по явной просьбе пользователя после
# того, как вручную стилизованные итерации waybar/mako/hyprlock неоднократно
# отмечались как "выглядит плохо/пусто". DMS заменяет waybar, mako, hyprlock,
# hypridle, fuzzel и агента polkit как одну интегрированную систему
# (подтверждено собственным README DankMaterialShell: "It replaces waybar,
# swaylock, swayidle, mako, fuzzel, polkit, and everything else you'd
# normally stitch together") -- см. docs/REFERENCE.md «Hyprland + DankMaterialShell (DMS)»
# (файл плана tingly-doodling-phoenix.md так и не был закоммичен)
# для более полного обсуждения (почему не end-4/dots-hyprland напрямую: тот
# репозиторий -- установщик, специфичный для Arch/AUR, с конфигами для
# приложений, которыми мы не пользуемся, не переносимый на NixOS; DMS
# поставляет настоящие nixosModules/homeModules в distro/nix/, скачанные и
# прочитанные целиком перед подключением).
#
# ВАЖНО — намеренно НЕ используется собственный модуль home-manager
# wayland.windowManager.hyprland вообще, даже ради одной только обвязки
# systemd.enable для целей сессии. Проверено вживую: тот модуль
# забирает xdg.configFile."hypr/hyprland.conf"/".lua" как управляемый
# home-manager файл (только для чтения, симлинк в store Nix) в момент
# `enable = true`, НЕЗАВИСИМО от того, заполнены ли settings/extraConfig --
# его собственный блок `config` задаёт xdg.configFile безусловно под
# `mkIf cfg.enable`. Собственному CLI `dms setup` у DMS (интерактивный,
# запускается один раз после первого входа) нужно САМОМУ ЗАПИСЫВАТЬ
# ~/.config/hypr/hyprland.lua и ~/.config/hypr/dms/*.lua (colors/outputs/
# layout/cursor/binds/binds-user/windowrules) и дальше оставлять их под
# управлением DMS (подтверждено собственным docs/Hyprland_Lua_Migration.md
# у DMS, скачанным и прочитанным целиком) -- симлинк под управлением Nix
# там просто заблокировал бы это. Поэтому этот репозиторий вообще не
# управляет ~/.config/hypr/ через Nix/home-manager, он целиком принадлежит
# DMS. Та же категория «по-настоящему нечисто, принято», что и bootstrap
# lazy.nvim у LazyVim в modules/home/neovim.nix, но на шаг дальше (нет даже
# вендорной в Nix отправной точки -- DMS создаёт весь каталог с нуля через
# `dms setup`).
#
# Поправка, найдено вживую: сам `dms setup` спрашивает "Use systemd for
# session management?" и по умолчанию рекомендует Yes -- когда ответ Yes
# (как здесь), развёрнутый им конфиг ожидает существования настоящего
# пользовательского юнита systemd `dms.service` и запускает DMS через него,
# а не простым exec-once. Первоначально programs.dank-material-shell.systemd.enable
# оставляли выключенным в предположении, что DMS запустится сам напрямую, без
# systemd -- это было неверно для пути под управлением systemd, который `dms
# setup` на деле предлагает и которым пользовались в этой сессии. Симптомом
# была настоящая пустая сессия Hyprland (голый курсор, DMS так и не появился),
# потому что сгенерированный конфиг Hyprland пытался запустить несуществующий
# юнит systemd. Включено ниже для соответствия.
#
# Вторая поправка, найдено вживую после того, как исправление выше всё равно
# дало пустую сессию при СЛЕДУЮЩЕЙ загрузке: включения собственной службы
# systemd у programs.dank-material-shell самого по себе недостаточно.
# Сгенерированный `dms setup` файл ~/.config/hypr/hyprland.lua при запуске
# выполняет `systemctl --user start hyprland-session.target` (подтверждено
# grep'ом по реально развёрнутому файлу) -- именно ту цель, которую раньше
# создавал собственный systemd.enable у wayland.windowManager.hyprland (когда
# этот модуль ещё использовался, до описанного выше конфликта xdg.configFile).
# Удаление того модуля убрало и определение цели, но собственный
# сгенерированный конфиг DMS по-прежнему предполагает, что она существует --
# `systemctl --user start` для цели без файла юнита просто молча
# проваливается, поэтому dms.service (WantedBy = graphical-session.target, по
# умолчанию) так и не подтягивается. Исправление: воссоздать ЗДЕСЬ ТОЛЬКО сам
# юнит цели (а не весь конфликтующий модуль) -- BindsTo
# graphical-session.target, той же формы, что собственный модуль
# wayland.windowManager.hyprland использовал внутри, чтобы строке exec-once у
# DMS было что настоящее запускать.
# Всё ещё нужно под UWSM (проверено 2026-11-02): сгенерированный DMS
# ~/.config/hypr/hyprland.lua по-прежнему выполняет `systemctl --user start
# hyprland-session.target`; когда UWSM уже владеет graphical-session.target,
# BindsTo ничего не делает, юнит просто должен существовать.
{ config, lib, pkgs, localInput, ... }:
{
  # сам quickshell приходит из собственного модуля programs.quickshell у
  # home-manager (подтверждено наличие в закреплённой ревизии home-manager
  # этого репозитория) -- home.nix у programs.dank-material-shell сам
  # автоматически ставит programs.quickshell.enable = true, поэтому отдельно
  # здесь он не включается.
  programs.dank-material-shell = {
    enable = true;
    systemd.enable = true;
  };

  # Самовосстановление после известного, всё ещё не исправленного класса
  # падений в апстриме (сообщено вживую 2026-10-18, подтверждено
  # github.com/AvengeMedia/DankMaterialShell/issues/1468 и
  # github.com/hyprwm/Hyprland/issues/8847, а также всё ещё открытыми
  # сообщениями о "FALLBACK pseudo-monitor on resume" в трекере omarchy):
  # поверхность блокировки Quickshell у DMS может упасть, когда Hyprland
  # пересоздаёт свой временный вывод FALLBACK во время разрушения/повторной
  # инициализации мониторов вокруг suspend/resume, а собственный протокол
  # блокировки Hyprland тогда намеренно отказывается молча снимать блокировку,
  # когда её клиент умирает (настоящая функция безопасности, а не баг) --
  # показывая встроенный запасной экран "Oopsie daisy... lockscreen app died",
  # пока кто-то не выполнит `hyprctl eval 'hl.clear_crashed_lockscreen()'` с
  # другого TTY. У dms.service уже есть Restart=on-failure (умолчание его
  # собственного модуля home-manager), так что сам DMS нормально поднимается
  # снова; сам собой не восстанавливается отдельное состояние Hyprland на
  # уровне композитора «заблокировано, клиент умер», поэтому чёрный экран
  # остаётся даже после перезапуска DMS.
  #
  # dmsLockCrashRecovery запускается при каждом сбое dms.service (OnFailure=,
  # ниже) и действует ТОЛЬКО если LockedHint у loginctl говорит, что сессия в
  # тот момент действительно должна была быть заблокирована -- обычный
  # сбой/перезапуск dms.service в разблокированном состоянии (например, во
  # время `nixos-rebuild switch`) не трогается, ничто здесь не включает
  # блокировку, которой ещё не было. Когда он действует: ждёт, пока
  # собственный Restart=on-failure у dms.service поднимет свежий экземпляр, а
  # затем выдаёт совершенно новый `dms ipc call lock lock`.
  #
  # Изменено 2026-11-02 (находка ревью H3): раньше он СНАЧАЛА выполнял
  # `hl.clear_crashed_lockscreen()`, что СНИМАЕТ блокировку; если DMS потом
  # так и не возвращался (цикл падений до лимита запуска -- именно тот класс
  # hotplug мониторов/resume, ради которого это существует) или новый вызов
  # блокировки не удавался, рабочий стол оставался открытым и
  # разблокированным. Теперь блокировку Hyprland мы никогда не снимаем:
  # misc.allow_session_lock_restore (блок INPUT ниже) позволяет НОВОМУ клиенту
  # блокировки перехватить блокировку умершего, так что худший случай --
  # встроенный экран "lockscreen app died" -- отказ в закрытом состоянии.
  # Также исправлено: поиск сессии брал первую сессию seat0 ЛЮБОГО
  # пользователя (могла быть сессия greeter'а); теперь фильтруется по нашему uid.
  systemd.user.services.dms.Unit.OnFailure = [ "dms-lock-crash-recovery.service" ];

  systemd.user.services.dms-lock-crash-recovery = {
    Unit.Description = "Restore a working DMS lock screen after dms.service crashed while locked";
    Service = {
      Type = "oneshot";
      ExecStart = toString (pkgs.writeShellApplication {
        name = "dms-lock-crash-recovery";
        runtimeInputs = [ pkgs.systemd pkgs.hyprland config.programs.dank-material-shell.package ];
        text = ''
          sid="$(loginctl list-sessions --no-legend | awk -v uid="$(id -u)" '$2 == uid && $4 == "seat0" { print $1; exit }')"
          [ -n "$sid" ] || exit 0
          locked="$(loginctl show-session "$sid" -p LockedHint --value 2>/dev/null || echo no)"
          [ "$locked" = "yes" ] || exit 0

          for _ in $(seq 1 50); do
            systemctl --user is-active --quiet dms.service && break
            sleep 0.2
          done
          systemctl --user is-active --quiet dms.service || exit 0

          # Hyprland держит сессию заблокированной (отказ в закрытом состоянии)
          # и при misc.allow_session_lock_restore (блок INPUT ниже) принимает
          # нового клиента блокировки: этот просто снова перехватывает блокировку.
          dms ipc call lock lock >/dev/null 2>&1 || true
        '';
      }) + "/bin/dms-lock-crash-recovery";
    };
  };

  systemd.user.targets.hyprland-session = {
    Unit = {
      Description = "Hyprland compositor session";
      BindsTo = [ "graphical-session.target" ];
      Wants = [ "graphical-session-pre.target" ];
      After = [ "graphical-session-pre.target" ];
    };
  };

  # Просили вживую: настоящая тема курсора вместо запасной GTK по умолчанию
  # ("уродски"), и (2026-10-06) применять её автоматически, а не через DMS
  # Settings → Cursor. Две половины:
  # - home.pointerCursor только с dotIcons (его значение по умолчанию): пишет
  #   ~/.icons/default/index.theme, наследующий Bibata, запасной вариант
  #   XCursor, который читают все тулкиты и приложения XWayland, плюс
  #   XCURSOR_* в переменных сессии. gtk.enable остаётся ВЫКЛЮЧЕННЫМ
  #   намеренно: он сделал бы ~/.config/gtk-3.0/settings.ini симлинком Nix
  #   только для чтения, а DMS сам пишет этот файл
  #   (quickshell/Services/IconThemeService.qml). Части hyprcursor/sway/x11
  #   требуют модулей, которыми этот репозиторий не пользуется.
  # - Собственный курсор Hyprland: блок NIXOS-MANAGED CURSOR, дописываемый в
  #   hyprland.lua ниже, повторяющий то, что настройки курсора DMS записали бы
  #   в dms/cursor.lua (hl.env + `hyprctl setcursor`, DMS
  #   quickshell/Services/HyprlandService.qml). Дописывается после
  #   собственных include'ов DMS, поэтому побеждает тему, выбранную в DMS
  #   Settings.
  # Bibata поставляет темы XCursor (без формата hyprcursor); Hyprland
  # откатывается на XCursor, когда HYPRCURSOR_THEME -- не тема hyprcursor.
  home.pointerCursor = {
    # Явно: home-manager объявил устаревшим включение настройки курсора лишь
    # заданием home.pointerCursor (предупреждение eval, замеченное в VM).
    enable = true;
    package = pkgs.bibata-cursors;
    name = "Bibata-Modern-Classic";
    size = 24;
    gtk.enable = false;
  };

  # Тёмный режим GTK и иконки (сообщено 2026-10-21): диалог выбора файла у
  # браузеров/VS Code (xdg-desktop-portal-gtk, GTK3) был белым, а Nautilus
  # показывал квадраты "missing icon" для Trash/Starred. Причины, найденные на
  # машине: icon-theme в gsettings был "Adwaita", но темы иконок Adwaita не
  # установлено (только Papirus + hicolor), а GTK3 не следует
  # color-scheme=prefer-dark, который задаёт DMS (следуют только
  # libadwaita/GTK4) -- ему нужен gtk-application-prefer-dark-theme в
  # settings.ini, которого не было. gtk.enable остаётся выключенным (см.
  # pointerCursor выше: DMS пишет settings.ini), поэтому два ключа вливаются
  # в обычный файл.
  dconf.settings."org/gnome/desktop/interface".icon-theme = "Papirus-Dark";
  home.activation.gtkDarkIcons = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    for dir in gtk-3.0 gtk-4.0; do
      f="$HOME/.config/$dir/settings.ini"
      mkdir -p "$HOME/.config/$dir"
      [ -f "$f" ] || printf '[Settings]\n' > "$f"
      grep -q '^\[Settings\]' "$f" || sed -i '1i [Settings]' "$f"
      ${pkgs.gnused}/bin/sed -i \
        -e '/^gtk-application-prefer-dark-theme=/d' \
        -e '/^gtk-icon-theme-name=/d' "$f"
      ${pkgs.gnused}/bin/sed -i '/^\[Settings\]/a gtk-application-prefer-dark-theme=1\ngtk-icon-theme-name=Papirus-Dark' "$f"
    done
  '';

  # Переменные окружения сессии для сессии под управлением UWSM
  # (programs.hyprland.withUWSM = true, modules/nixos/hyprland.nix).
  # Найдено вживую 2026-10-19 при разборе "курсор -- собственный курсор
  # Hyprland по умолчанию сразу после свежего входа, хуки автозапуска не
  # сработали": этот репозиторий задавал их двумя разными способами --
  # environment.sessionVariables (слой NixOS/etc-set-environment) и
  # hl.env(...) внутри hyprland.lua (ниже, теперь убрано из блока курсора) --
  # и по собственной вики-странице Hyprland про UWSM НИ ОДИН из них не
  # является правильным слоем для сессии withUWSM: "Environment variables
  # shouldn't go in the Hyprland config file"; переменные темизации/XCursor/
  # тулкитов принадлежат ~/.config/uwsm/env, подключаемому самим UWSM раньше,
  # чем Hyprland вообще запустится. Собственный раздел вики про NixOS даёт
  # точное исправление: направить xdg.configFile."uwsm/env".source на
  # сгенерированный home-manager hm-session-vars.sh
  # (home.sessionVariablesPackage) вместо того, чтобы писать его вручную --
  # подтверждено по собственному исходнику home-manager
  # (modules/home-environment.nix), что эта опция/путь настоящие, а не
  # угаданные. XCURSOR_*/HYPRCURSOR_* здесь совпадают с home.pointerCursor
  # выше; QS_ICON_THEME/NIXOS_OZONE_WL/SSH_AUTH_SOCK дублируют (не заменяют --
  # безвредно в любом случае) одноимённые environment.sessionVariables уровня
  # NixOS в modules/nixos/hyprland.nix, теперь дополнительно достижимые через
  # слой, который UWSM действительно читает.
  home.sessionVariables = {
    XCURSOR_THEME = config.home.pointerCursor.name;
    XCURSOR_SIZE = toString config.home.pointerCursor.size;
    HYPRCURSOR_THEME = config.home.pointerCursor.name;
    HYPRCURSOR_SIZE = toString config.home.pointerCursor.size;
    QS_ICON_THEME = "Papirus-Dark";
    NIXOS_OZONE_WL = "1";
    SSH_AUTH_SOCK = "$HOME/.bitwarden-ssh-agent.sock";
  };
  xdg.configFile."uwsm/env".source =
    "${config.home.sessionVariablesPackage}/etc/profile.d/hm-session-vars.sh";
  # grimblast (hyprwm/contrib, упакован в nixpkgs) -- собственная цель IPC для
  # скриншотов у DMS (`dms ipc call niri screenshot*`) по собственной
  # документации IPC DMS работает только в niri и под Hyprland не работает.
  # grimblast -- рекомендуемый вики Hyprland инструмент для этого вместо него
  # (страница Screenshots & Recording), так что собственная деривация не нужна,
  # достаточно подключить бинды ниже так же, как и остальной скрипт activation
  # этого файла.
  #
  # Горячая клавиша перевода (system-plan.md §5.11) -- теперь Dialect, см.
  # translate-selection ниже; история версии с Crow Translate:
  # crow-translate: регрессия, найденная вживую при переписывании README
  # (2026-08-18) -- функция перевода по горячей клавише из system-plan.md
  # §5.11 (в корне репозитория `hypr/quick-translate.lua`,
  # `require("quick-translate")`) была написана под доDMS'овский, вручную
  # управляемый ~/.config/hypr/hyprland.lua и молча перестала где-либо
  # подключаться, как только переход на DMS в 099ef17 сделал весь тот каталог
  # принадлежащим DMS -- сам пакет к тому же никогда не входил в настоящий
  # список пакетов desktop-apps.nix, а лишь предполагался там в исходном
  # плане. Подключено заново ниже через уже существующий шаблон скрипта
  # activation этого файла, а не через прежний подход require() файла
  # репозитория (тому подходу нужен был репозиторий, выкачанный по известному
  # пути на целевой машине, и ручной шаг с симлинком -- скрипт activation уже
  # решает «доставить Lua в файлы DMS» проще, так что влить это в него --
  # меньше механизмов, а не больше). `hypr/quick-translate.lua` удалён как
  # мёртвый: на него больше ничто не ссылается.
  # (glib/gdbus был перечислен здесь для прежнего бинда D-Bus у Crow Translate;
  # убран 2026-11-02 -- translate-selection использует Dialect, gdbus не нужен.)
  # swappy: редактор аннотаций для скриншотов (стрелки/текст/размытие/фигуры),
  # подключён через собственное действие `edit` у grimblast + GRIMBLAST_EDITOR
  # ниже, а не через отдельный самодельный конвейер `grim -g "$(slurp)" |
  # swappy -f -` -- grimblast (уже установлен ради copysave-биндов выше) уже
  # реализует именно этот шаблон внутри и ему нужно лишь сказать, какой
  # редактор запускать (по умолчанию gimp, подтверждено прямым чтением скрипта
  # grimblast из hyprwm/contrib: `edit()` вызывает `$GRIMBLAST_EDITOR "$file"`
  # для захваченной области).
  # screenrec: запись экрана, просили вживую (2026-10-06) рядом с биндами
  # скриншотов. wf-recorder -- рекомендуемый вики Hyprland рекордер для
  # композиторов в стиле wlroots (страница "Screenshots & Recording") и уже
  # был установлен (modules/nixos/hyprland.nix), но не привязан ни к чему.
  # Один скрипт-переключатель вместо графического приложения: одна и та же
  # клавиша запускает и останавливает (SIGINT заставляет wf-recorder
  # завершить файл), уведомления идут через демон уведомлений DMS. Без звука
  # намеренно (немые скринкасты для тикетов/баг-репортов); при необходимости
  # добавьте `--audio` в строку wf-recorder.
  # Сервис перевода у Dialect: Google (его веб-эндпоинт,
  # translate.google.com batchexecute). Проверено из VM, 2026-10-06: этот
  # эндпоинт отвечает; провайдер Yandex в Dialect 2.6.1 падает с "Failed
  # parsing HTML from yandex.com" (Yandex поменял страницу, скрапер
  # устарел); у экземпляра Lingva по умолчанию 500. (translate.googleapis.com,
  # которым пользовался Crow, отвечает 429 -- другой эндпоинт.) Задаётся через
  # dconf (ключ из gschema Dialect: /app/drey/Dialect/translators/active),
  # применяется заново при каждой activation.
  dconf.settings."app/drey/Dialect/translators".active = "google";

  # Куда попадают скриншоты и записи экрана: ~/Pictures/Screenshots
  # (просили 2026-11-05: они оказывались в $HOME).
  # Причина: ~/.config/user-dirs.dirs не было вообще. grimblast читает
  # XDG_SCREENSHOTS_DIR, затем XDG_PICTURES_DIR из этого файла (проверено в его
  # скрипте: DEFAULT_TARGET_DIR=${XDG_SCREENSHOTS_DIR:-${XDG_PICTURES_DIR:-$HOME}}),
  # и когда не задано ни то, ни другое, он откатывается на $HOME. У swappy тот
  # же откат для кнопки "save".
  # Записано как обычный файл, а не через xdg.userDirs.enable: та опция ещё и
  # закрепляет Desktop/Documents/Downloads/Music/... за значениями HM по
  # умолчанию для stateVersion 24.05 и конфликтовала бы с xdg-user-dirs на
  # машине, где они названы иначе. Заданы только два нужных нам каталога.
  # XDG_SCREENSHOTS_DIR не входит в спецификацию xdg-user-dirs, но grimblast
  # (единственный читатель здесь) его учитывает, и это держит сам ~/Pictures
  # чистым.
  # (Ревью 2026-11-13) Раньше это был файл home-manager (ссылка в store только
  # для чтения, в ней лишь эти две строки): на машине, где xdg-user-dirs уже
  # создал свой user-dirs.dirs, активация падала на «would be clobbered», а
  # остальные каталоги (DOWNLOAD/DOCUMENTS/...) оставались неопределёнными.
  # Теперь activation дописывает/правит только две наши строки в обычном
  # файле, остальное содержимое не трогает.
  home.activation.userDirs = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    f="$HOME/.config/user-dirs.dirs"
    # Осталась ссылка в store от прежней схемы -- заменить обычным файлом.
    if [ -L "$f" ]; then rm -f "$f"; fi
    mkdir -p "$HOME/.config" "$HOME/Pictures/Screenshots"
    touch "$f"
    for kv in 'XDG_PICTURES_DIR="$HOME/Pictures"' 'XDG_SCREENSHOTS_DIR="$HOME/Pictures/Screenshots"'; do
      k="''${kv%%=*}"
      if grep -q "^$k=" "$f"; then
        ${pkgs.gnused}/bin/sed -i "s|^$k=.*|$kv|" "$f"
      else
        printf '%s\n' "$kv" >> "$f"
      fi
    done
  '';
  # swappy читает собственный конфиг и без save_dir сохраняет в $HOME.
  # Bitwarden не появлялся в трее, хотя «Enable tray icon» включён
  # (2026-11-13): его XDG-автозапуск (UWSM превращает его в юнит
  # app-bitwarden@autostart.service) стартовал в 11:45:18, а
  # StatusNotifierWatcher -- служба трея внутри quickshell DMS -- в 11:45:19.
  # Electron регистрирует значок один раз при старте и не повторяет попытку,
  # так что значок терялся. Drop-in к сгенерированному юниту: перед стартом
  # ждать появления org.kde.StatusNotifierWatcher на шине (до 30 с; не
  # дождались -- всё равно запуск, как раньше). Сам .desktop пишет Bitwarden
  # («Start automatically on login»), его не трогаем.
  xdg.configFile."systemd/user/app-bitwarden@autostart.service.d/wait-tray.conf".text = ''
    [Service]
    ExecStartPre=${pkgs.bash}/bin/bash -c 'for _ in $(seq 30); do ${pkgs.systemd}/bin/busctl --user status org.kde.StatusNotifierWatcher >/dev/null 2>&1 && exit 0; sleep 1; done; exit 0'
  '';

  xdg.configFile."swappy/config".text = ''
    [Default]
    save_dir=${config.home.homeDirectory}/Pictures/Screenshots
  '';

  home.packages = [
    pkgs.bibata-cursors
    pkgs.grimblast
    pkgs.dialect
    pkgs.swappy
    # translate-selection: открывает окно Dialect с выделенным текстом, уже
    # вставленным и переведённым (просили 2026-10-06: "окно переводчика с
    # вставленным текстом", а не уведомление). Dialect (GNOME, есть в nixpkgs)
    # принимает --text/--dest в командной строке и передаёт их уже запущенному
    # окну. Текст берётся из primary selection (откат на буфер обмена) через
    # wl-paste, а не через собственный --selection у Dialect, который читает
    # выделение через GTK и на Wayland ничего не получает, пока сам Dialect
    # не в фокусе. Кириллица -> английский, иначе -> русский.
    # Заменил Crow Translate 4.x: у него пропал API D-Bus, а окно он
    # открывает только пустым; его режим CLI тоже печатал предупреждения Qt в
    # результат (замечено вживую в VM).
    (pkgs.writeShellApplication {
      name = "translate-selection";
      runtimeInputs = with pkgs; [ wl-clipboard dialect gnugrep ];
      text = ''
        text="$(wl-paste --primary --no-newline 2>/dev/null || true)"
        [ -n "$text" ] || text="$(wl-paste --no-newline 2>/dev/null || true)"
        [ -n "$text" ] || exec dialect
        if printf '%s' "$text" | grep -q '[А-Яа-яЁё]'; then dest=en; else dest=ru; fi
        exec dialect --text "$text" --dest "$dest"
      '';
    })
    (pkgs.writeShellApplication {
      name = "screenrec";
      runtimeInputs = with pkgs; [ wf-recorder slurp libnotify procps coreutils ];
      text = ''
        # Та же папка, что у скриншотов (просили 2026-11-05; раньше было
        # ~/Videos/Recordings). Фиксированный путь, а не переменная XDG: ничто
        # не экспортирует XDG_SCREENSHOTS_DIR в сессию Hyprland.
        dir="$HOME/Pictures/Screenshots"
        mkdir -p "$dir"
        if pgrep -x wf-recorder >/dev/null; then
          pkill -INT -x wf-recorder
          notify-send -a "Запись экрана" "Запись сохранена" "$dir"
          exit 0
        fi
        args=()
        if [ "''${1:-area}" = area ]; then
          geom="$(slurp)" || exit 0   # Esc в slurp = отмена, а не ошибка
          args=(-g "$geom")
        fi
        file="$dir/rec-$(date +%F_%H-%M-%S).mp4"
        notify-send -a "Запись экрана" "Идёт запись" "Нажмите то же сочетание, чтобы остановить"
        exec wf-recorder "''${args[@]}" -f "$file"
      '';
    })
  ];

  # Просили вживую: раскладка ru+en с CapsLock как переключателем (настоящая
  # опция xkb, проверена по собственному base.xml.in у xkeyboard-config, а не
  # угадана) + бинды, работающие в обеих раскладках, плюс бинд для
  # собственной встроенной шпаргалки по биндам у DMS (`dms ipc call hypr
  # toggleBinds` -- отдельное приложение не нужно, см. docs/IPC.md), всё это
  # применяется автоматически при каждом `nixos-rebuild switch`, а не вручную.
  #
  # По-прежнему нельзя избежать того, что ~/.config/hypr/ принадлежит DMS (см.
  # собственный заголовочный комментарий этого файла о том, почему
  # wayland.windowManager.hyprland вообще не используется) -- поэтому это
  # скрипт home.activation, а не xdg.configFile: он ДОПИСЫВАЕТ в настоящие
  # файлы, которые `dms setup` уже развернул. Запускается только когда
  # hyprland.lua/dms/binds-user.lua действительно существуют -- сам `dms
  # setup` по-прежнему нужно один раз выполнить вручную первым (та же
  # категория разового bootstrap, что `sbctl create-keys`/первая установка
  # плагинов lazy.nvim в других местах этого репозитория), это лишь убирает
  # каждый шаг *после* него.
  #
  # Поправка, найдено вживую при разборе сообщения "CapsLock ничего не
  # делает": простая защита «если маркера нет, дописать» идемпотентна против
  # ДУБЛИРОВАНИЯ, но не против ОБНОВЛЕНИЙ -- как только блок был дописан один
  # раз (например со старым значением grp:caps_switch), маркер присутствует
  # навсегда, поэтому последующая правка этого файла Nix молча перестала бы
  # доходить до развёрнутого файла при следующих запусках `nixos-rebuild
  # switch`, сводя на нет весь смысл управления этим из Nix. Исправлено
  # использованием сентинелов BEGIN/END и безусловным удалением любого ранее
  # дописанного блока перед дописыванием текущего -- сходится при каждой
  # activation, как любая другая настройка под управлением Nix, а не только
  # при первой записи.
  # Разовый `dms setup`, выполняемый через activation, а не вручную. Без него
  # первый вход попадал в автогенерируемый конфиг Hyprland, у которого SUPER+Q
  # запускает kitty (не установлен; установлен ghostty), так что открыть
  # терминал и выполнить `dms setup` без обходного пути через TTY было нельзя
  # (найдено вживую при репетиции в VM mimir, 2026-10-06).
  #
  # У `dms setup` нет неинтерактивных флагов, но он читает каждый ответ
  # простым чтением строки из stdin в таком порядке (DMS core/cmd/dms/
  # commands_setup.go в ревизии, закреплённой во flake.nix, 7974887):
  #   compositor 2 = Hyprland, terminal 1 = Ghostty, systemd 1 = Yes
  #   (чего ожидает записываемый им hyprland.lua, см. примечание «Поправка» в
  #   заголовке этого файла), "Proceed?" y.
  # ПЕРЕПРОВЕРЯТЬ ПОРЯДОК при обновлении input dank-material-shell.
  # Его шаг развёртывания пишет только файлы под ~/.config (проверено: нет exec
  # в core/internal/config), так что здесь это безопасно без сессии Wayland;
  # существующий автогенерированный hyprland.lua DMS сам сохраняет в резервную
  # копию. Конфиг ghostty, который он пишет, не конфликтует с home-manager,
  # который владеет ~/.config/ghostty/config только когда задан
  # programs.ghostty.settings (он не задан, modules/home/ghostty.nix). Запрос о
  # группе `input` пропускается, потому что max уже в ней
  # (hosts/mimir/configuration.nix).
  # Маркер -- ~/.config/hypr/dms/, который создаёт только `dms setup` -- так что
  # он выполняется ровно один раз и никогда поверх настройки, сделанной вручную.
  # Сбой лишь предупреждает: сломанная activation заблокировала бы весь
  # nixos-rebuild.
  # Настройки DMS, сделанные в его интерфейсе, -> новая машина (просьба
  # 2026-11-13: «настроил через интерфейс, чтобы не делать это второй раз»).
  # Почему не `programs.dank-material-shell.settings`: эта опция делает
  # ~/.config/DankMaterialShell/settings.json симлинком в store только для
  # чтения, и интерфейс DMS больше не может сохранить ни одной настройки --
  # именно на этом интеграция «через конфиг» и не получалась. Здесь файл
  # остаётся обычным, доступным на запись: activation лишь КЛАДЁТ заготовку,
  # когда файла ещё нет (свежая установка), и никогда не перезаписывает
  # существующий.
  # - ./dms/settings.json -- снимок настроек интерфейса (панель, виджеты,
  #   таймауты, скругления). Обновить снимок после правок в интерфейсе:
  #   `make dms-save`, затем коммит.
  # - session.json (обои, ночной режим, координаты погоды) -- личное и про
  #   конкретную машину, поэтому берётся из ЛОКАЛЬНЫХ настроек
  #   (~/.config/nixos-local/dms-session.json, если он там есть); `make
  #   dms-save` обновляет и его, без истории поиска лаунчера.
  # Раскладку мониторов (hypr/dms/outputs.lua) не переносим: она своя у
  # каждой машины.
  home.activation.dmsSeed = lib.hm.dag.entryBefore [ "dmsBootstrap" ] ''
    seed() { # <заготовка> <куда>
      if [ ! -e "$2" ]; then
        mkdir -p "$(dirname "$2")"
        install -m644 "$1" "$2"
      fi
    }
    seed ${./dms/settings.json} "$HOME/.config/DankMaterialShell/settings.json"
    ${lib.optionalString (builtins.pathExists (localInput + "/dms-session.json")) ''
      seed ${localInput + "/dms-session.json"} "$HOME/.local/state/DankMaterialShell/session.json"
    ''}
  '';

  home.activation.dmsBootstrap = lib.hm.dag.entryAfter [ "writeBoundary" "dmsSeed" ] ''
    if [ ! -d "$HOME/.config/hypr/dms" ]; then
      echo "dms setup: first run, deploying DMS Hyprland/Ghostty config"
      if ! printf '2\n1\n1\ny\n' | ${config.programs.dank-material-shell.package}/bin/dms setup \
           || [ ! -d "$HOME/.config/hypr/dms" ]; then
        echo "WARNING: automatic 'dms setup' failed; run it by hand (docs/INSTALL.md)" >&2
      fi
    fi
  '';

  # Несколько обоев, чтобы выбор в DMS (Settings → Wallpaper, который
  # просматривает папку) не был пуст на свежей установке: nixos-artwork из
  # nixpkgs, так что ничего не скачивается с произвольных сайтов, а лицензии
  # известны. Симлинки в store только для чтения здесь допустимы -- DMS их
  # только читает; кладите свои файлы рядом с ними в ~/Pictures/Wallpapers.
  home.file = lib.listToAttrs (map (name: {
    name = "Pictures/Wallpapers/nixos-${name}.png";
    value.source = pkgs.nixos-artwork.wallpapers.${name}.gnomeFilePath;
  }) [ "catppuccin-mocha" "catppuccin-macchiato" "nineish-dark-gray" "moonscape" "waterfall" "dracula" ])
  # Собственная «интеграция с браузером» у Bitwarden Desktop при каждом запуске
  # пишет манифест native-messaging + сокет прокси в каталог NativeMessagingHosts
  # каждого браузера (его собственный код -- прежний переключатель opt-in убран в
  # апстриме, теперь это безусловно, подтверждено вживую в его app.log:
  # "Migrator RemoveBrowserIntegrationEnabled"). Он молча ничего не делает, если
  # этого каталога ещё нет -- найдено вживую 2026-10-19 на этом свежем хосте:
  # ни ~/.config/google-chrome, ни ~/.mozilla не существовали (Chrome/Firefox
  # на деле ни разу не запускали), поэтому манифест так и не был записан, нигде
  # никакой ошибки, и расширение браузера просто никогда не находило
  # десктопное приложение. Эти каталоги ничего не стоит создать заранее --
  # Chrome/Firefox не возражают, что они уже существуют при первом настоящем
  # запуске, те же соображения, что и у обоев выше (каркас только для чтения, а
  # не состояние, которым этот репозиторий владеет дальше).
  // {
    ".config/google-chrome/NativeMessagingHosts/.keep".text = "";
    ".mozilla/native-messaging-hosts/.keep".text = "";
  };

  # Значения DMS при первом запуске, для которых у него нет опции в Nix,
  # записываются в его собственный файл состояния
  # (~/.local/state/DankMaterialShell/session.json, DMS
  # quickshell/Common/SessionData.qml), только там, где значение всё ещё
  # заводское у DMS -- всё, что позже изменено в DMS Settings, не трогается:
  # - погода: Ростов-на-Дону вместо "New York, NY" у DMS (просили
  #   2026-10-06). Имя + координаты вместе заставляют DMS пропустить геокодинг
  #   (WeatherService.qml) и обращаться к open-meteo напрямую.
  # - обои: catppuccin-mocha из набора выше, когда ничего не задано.
  # DMS держит session.json в памяти и переписывает его при собственных
  # изменениях, поэтому он один раз перезапускается, когда здесь что-то
  # действительно изменилось.
  home.activation.dmsDefaults = lib.hm.dag.entryAfter [ "linkGeneration" "dmsBootstrap" ] ''
    STATE="$HOME/.local/state/DankMaterialShell/session.json"
    mkdir -p "$(dirname "$STATE")"
    [ -s "$STATE" ] || echo '{}' > "$STATE"
    NEW="$(${pkgs.jq}/bin/jq \
      --arg wall "$HOME/Pictures/Wallpapers/nixos-catppuccin-mocha.png" '
        (if ((.weatherLocation // "New York, NY") == "New York, NY") then
           .weatherLocation = "Ростов-на-Дону" | .weatherCoordinates = "47.2357,39.7015"
         else . end)
        | (if ((.wallpaperPath // "") == "") then .wallpaperPath = $wall else . end)
      ' "$STATE")" || NEW=""
    if [ -n "$NEW" ] && [ "$NEW" != "$(cat "$STATE")" ]; then
      printf '%s\n' "$NEW" > "$STATE"
      echo "dms defaults: weather/wallpaper set in $STATE"
      ${pkgs.systemd}/bin/systemctl --user try-restart dms.service 2>/dev/null || true
    fi
  '';

  # Файлы пересобираются рядом с оригиналом и подменяются одним атомарным
  # `mv`, после чего любому запущенному Hyprland сообщается о перезагрузке.
  # Правка на месте (sed -i, затем дописывание) была гоночной: Hyprland следит
  # за своим конфигом и однажды перезагрузился между двумя записями, то есть
  # без блока INPUT, и пропустил второе изменение -- переключение
  # раскладки/CapsLock молча сбрасывалось к умолчаниям до следующей
  # перезагрузки (найдено вживую в VM, 2026-10-06).
  home.activation.dmsHyprlandExtras = lib.hm.dag.entryAfter [ "dmsBootstrap" ] ''
    HYPR_CONF="$HOME/.config/hypr/hyprland.lua"
    if [ -f "$HYPR_CONF" ]; then
      TMP="$(mktemp "$HYPR_CONF.XXXXXX")"
      ${pkgs.gnused}/bin/sed \
        -e '/-- NIXOS-MANAGED INPUT BLOCK START/,/-- NIXOS-MANAGED INPUT BLOCK END/d' \
        -e '/-- NIXOS-MANAGED AUTOSTART BLOCK START/,/-- NIXOS-MANAGED AUTOSTART BLOCK END/d' \
        -e '/-- NIXOS-MANAGED CURSOR BLOCK START/,/-- NIXOS-MANAGED CURSOR BLOCK END/d' \
        -e '/-- NIXOS-MANAGED WINDOWRULES START/,/-- NIXOS-MANAGED WINDOWRULES END/d' \
        "$HYPR_CONF" | ${pkgs.gnused}/bin/sed -e :a -e '/^\n*$/{$d;N;ba' -e '}' > "$TMP"
      cat >> "$TMP" <<'HYPRLUA'

-- NIXOS-MANAGED INPUT BLOCK START -- managed by home-manager activation
-- (modules/home/hyprland.nix), не правится вручную; пересинхронизируется при
-- каждом `nixos-rebuild switch`, не правьте между START/END руками.
-- kb_options "grp:caps_toggle": одно нажатие CapsLock постоянно переключает
-- ru/en (проверено по rules/base.xml.in у xkeyboard-config --
-- "grp:caps_switch", использованный здесь первоначально, задокументирован как
-- "CapsLock (while pressed)", то есть УДЕРЖАНИЕ, а не переключатель, что
-- ровно и есть симптом "не переключает", о котором сообщали вживую; при
-- отпускании возвращается базовая раскладка). Компромисс, принятый вживую:
-- у caps_toggle нет зарезервированной запасной комбинации для настоящего
-- Caps Lock -- в xkb нет опции, сочетающей постоянный переключатель по
-- нажатию с запасной комбинацией настоящего capslock (проверен весь список
-- опций), так что обычный CapsLock больше вообще не работает как обычный
-- capslock.
--
-- resolve_binds_by_sym: ИСПРАВЛЕНО 2026-10-07, предыдущее значение здесь
-- (true) было перепутано и именно поэтому SUPER+T (и каждый другой бинд по
-- букве) переставал срабатывать, когда была активна раскладка ru -- сообщено
-- вживую. Что опция делает на самом деле (вики Hyprland, страница "Keyboard
-- layouts"; сверено с собственным значением по умолчанию false у Hyprland):
--   false (по умолчанию): буква бинда ("T" и т.п.) разрешается в keycode
--     ОДИН раз, по ПЕРВОЙ kb_layout (здесь "us"), и дальше сопоставляется по
--     этому keycode -- то есть бинд привязан к физической позиции клавиши
--     независимо от того, какая раскладка сейчас активна. Именно это нужно
--     для "SUPER+T всегда открывает терминал, даже на ru".
--   true: бинд сопоставляется сравнением СИМВОЛА, который *текущая активная*
--     раскладка выдаёт на нажатой клавише, с буквой бинда. У латинской "T"
--     нет кириллической клавиши, которая её выдаёт, поэтому под ru бинд
--     становится недостижим -- ровно сообщённый симптом.
-- Предположение старого комментария ("сопоставляет по символу, поэтому
-- продолжает работать") было прямо противоположным истине; grp:caps_toggle
-- (само переключение раскладки в xkb) к этой опции не относится и
-- исправлением не затрагивается.
hl.config({
  general = {
    -- DMS в сгенерированном dms/layout.lua явно ставит resize_on_border = false,
    -- из-за чего размер окон нельзя менять перетаскиванием границы мышкой
    -- (запрошено 2026-12-29). Наш блок грузится ПОСЛЕ require("dms.layout"),
    -- поэтому перекрывает это значение: включает ресайз за границы/зазоры и
    -- расширяет зону захвата вокруг тонкой 2px-рамки.
    resize_on_border = true,
    extend_border_grab_area = 15,
    hover_icon_on_border = true,
  },
  input = {
    kb_layout = "us,ru",
    kb_options = "grp:caps_toggle",
    resolve_binds_by_sym = false,
    -- follow_mouse: DMS поставляет 0 (core/internal/config/embedded/hyprland.lua).
    -- При 0 фокус указателя остаётся привязан к окну в фокусе клавиатуры,
    -- поэтому колесо мыши прокручивало окно В ФОКУСЕ, даже когда курсор над
    -- другим (сообщено 2026-10-20). 2 отвязывает фокус указателя от фокуса
    -- клавиатуры: колесо идёт в окно под курсором, а набор по-прежнему идёт в
    -- окно, по которому вы кликнули последним (без перехвата фокуса при
    -- наведении, поэтому 1 не выбрано). Не проверено вживую.
    follow_mouse = 2,
    -- Не перекидывать фокус при переходе между тайловыми и плавающими окнами:
    -- лечит цикл перехвата фокуса/курсора в XWayland-попапах и диалогах
    -- JetBrains (RubyMine, запрошено 2026-12-29).
    float_switch_override_focus = 0,
  },
  cursor = {
    -- Не телепортировать курсор обратно в окно при смене фокуса (в т.ч. между
    -- главным окном RubyMine и его дочерними диалогами/попапами).
    no_warps = true,
  },
  -- Блокировка с отказом в закрытом состоянии (см. dms-lock-crash-recovery в
  -- этом файле): перезапущенный DMS может перехватить блокировку упавшего
  -- клиента блокировки, вместо того чтобы композитор требовал ручного
  -- clear_crashed_lockscreen().
  misc = {
    allow_session_lock_restore = true,
    -- Клик по уведомлению или по значку в трее -> переключиться на окно, даже
    -- если оно на другом рабочем столе (просьба 2026-11-13). По умолчанию
    -- (false) Hyprland на запрос активации от приложения (xdg-activation) лишь
    -- помечает окно «срочным» -- подсветка рабочего стола в панели, а
    -- переходить приходилось руками. Вики Hyprland, Variables -> Misc.
    focus_on_activate = true,
  },
})
-- NIXOS-MANAGED INPUT BLOCK END

-- NIXOS-MANAGED AUTOSTART BLOCK START -- managed by home-manager activation
-- (modules/home/hyprland.nix), не правится вручную; пересинхронизируется при
-- каждом `nixos-rebuild switch`, не правьте между START/END руками.
-- Клипбордный агент SPICE для сессии, только там, где работает его системный
-- демон (репетиция в VM; services.spice-vdagentd в hosts/mimir завязан на
-- обнаружение QEMU/KVM facter'ом). Запускается здесь, потому что эта сессия
-- Hyprland не выполняет XDG autostart -- единственное, что иначе запустило бы
-- его (найдено вживую в VM, 2026-10-06). На ноутбуке сокета нет, и это ничего
-- не делает.
-- (Раньше: автозапуск Crow Translate ради его горячей клавиши D-Bus. У Crow 4.x
-- нет API D-Bus, а его бинарь -- `crow`; бинд перевода ниже теперь вызывает
-- CLI по требованию, поэтому ничего не нужно держать в фоне.)
-- Порталы после выхода/входа (найдено вживую в VM, 2026-10-06): пользовательский
-- менеджер systemd переживает сессию Hyprland, поэтому при выходе порталы
-- перезапускаются без композитора, упираются в лимит запуска systemd и
-- остаются "failed" в следующей сессии (демонстрация экрана, диалоги файлов и
-- порталы скриншотов тогда не работают до перезагрузки). Сбросить это и
-- запустить их заново; sleep даёт собственному хуку запуска DMS сначала
-- протолкнуть окружение сессии (dbus-update-activation-environment).
hl.on("hyprland.start", function()
  hl.exec_cmd("sh -c '[ -S /run/spice-vdagentd/spice-vdagent-sock ] && exec spice-vdagent'")
  hl.exec_cmd("sh -c 'sleep 2; systemctl --user reset-failed xdg-desktop-portal.service xdg-desktop-portal-hyprland.service xdg-desktop-portal-gtk.service; systemctl --user restart xdg-desktop-portal.service'")
end)
-- (Убрано 2026-11-02: хук hl.on("hyprland.shutdown"), который вручную
-- останавливал hyprland-session.target + graphical-session.target. Он был
-- написан, когда Hyprland запускался через простой start-hyprland (2026-10-06);
-- теперь сессия идёт под UWSM (greetd.nix; проверено вживую:
-- wayland-wm@hyprland.desktop.service, graphical-session.target BoundBy
-- wayland-session@hyprland.desktop.target), и UWSM сам останавливает
-- graphical-session.target, когда композитор завершается. Если серия
-- coredump'ов quickshell/порталов при выходе вернётся, это то самое место:
-- git show коммита, который это убрал.)
-- NIXOS-MANAGED AUTOSTART BLOCK END

-- NIXOS-MANAGED CURSOR BLOCK START -- managed by home-manager activation
-- (modules/home/hyprland.nix, см. там home.pointerCursor); не правьте
-- между START/END руками. DMS Settings → Cursor записывает ту же пару
-- hl.env + setcursor в dms/cursor.lua -- но по собственной вики-странице
-- Hyprland про UWSM ("Notes": "Environment variables shouldn't go in the
-- Hyprland config file", переменные темизации/XCursor принадлежат
-- ~/.config/uwsm/env), hl.env для XCURSOR_*/HYPRCURSOR_* был неверным слоем
-- для сессии withUWSM = true -- вместо этого перенесено ниже в
-- home.sessionVariables + xdg.configFile."uwsm/env", найдено вживую
-- 2026-10-19 при разборе "курсор -- собственный курсор Hyprland по умолчанию
-- сразу после свежего входа" (у собственного cursor.lua у DMS точно такая же
-- проблема, это не свойство только этого конфига). Здесь остаётся только
-- настоящее действие во время работы -- setcursor для уже запущенного
-- собственного указателя Hyprland; это не переменная окружения.
hl.on("hyprland.start", function()
  hl.exec_cmd("hyprctl setcursor ${config.home.pointerCursor.name} ${toString config.home.pointerCursor.size}")
end)
-- NIXOS-MANAGED CURSOR BLOCK END

-- NIXOS-MANAGED WINDOWRULES START -- managed by home-manager activation
-- (modules/home/hyprland.nix); не правьте между START/END руками.
-- «Картинка в картинке» (2026-11-13: «открывается отдельным окном, а не
-- поверх»): правило из шаблона DMS выше делает его только float и только
-- для заголовка на английском у Firefox. pin -- окно на всех рабочих столах
-- поверх остальных; заголовок -- варианты Firefox (en/ru) и Chromium.
-- Правила складываются, так что float из шаблона не мешает. Проверено:
-- hyprctl reload без configerrors.
hl.window_rule({
	match = { title = "^(Picture-in-Picture|Picture in picture|Картинка в картинке)$" },
	float = true,
	pin = true,
})
-- JetBrains (RubyMine и др.) под XWayland порождают служебные окна-попапы
-- (подсказки, выпадающие списки, drag-and-drop) с заголовком `win0`/`win1`…
-- или пустым классом/заголовком. Без no_initial_focus Hyprland передаёт им
-- фокус и ломает захват курсора/фокуса (запрошено 2026-12-29; стандартный
-- рецепт из вики Hyprland для Lua/XWayland).
hl.window_rule({
	match = { class = "^jetbrains-.*$", title = "^win.*$", xwayland = true },
	float = true,
	no_initial_focus = true,
})
hl.window_rule({
	match = { class = "^$", title = "^$", xwayland = true, float = true, fullscreen = false, pin = false },
	no_initial_focus = true,
})
-- NIXOS-MANAGED WINDOWRULES END
HYPRLUA
      mv -f "$TMP" "$HYPR_CONF"
    fi

    BINDS_USER="$HOME/.config/hypr/dms/binds-user.lua"
    if [ -f "$BINDS_USER" ]; then
      TMP="$(mktemp "$BINDS_USER.XXXXXX")"
      ${pkgs.gnused}/bin/sed '/-- NIXOS-MANAGED BINDS START/,/-- NIXOS-MANAGED BINDS END/d' "$BINDS_USER" \
        | ${pkgs.gnused}/bin/sed -e :a -e '/^\n*$/{$d;N;ba' -e '}' > "$TMP"
      cat >> "$TMP" <<'HYPRLUA'

-- NIXOS-MANAGED BINDS START -- managed by home-manager activation
-- (modules/home/hyprland.nix), не правится вручную; пересинхронизируется при
-- каждом `nixos-rebuild switch`, не правьте между START/END руками.
-- Показывает собственное встроенное модальное окно-шпаргалку по биндам у DMS.
hl.bind("SUPER + slash", hl.dsp.exec_cmd("dms ipc call hypr toggleBinds"))
-- Скриншоты через grimblast (собственный IPC скриншотов у DMS работает только
-- в niri, см. комментарий выше записи home.packages этого скрипта activation)
-- -- "copysave" копирует в буфер обмена И пишет файл за один раз, схема,
-- рекомендованная на собственной вики-странице Hyprland Screenshots &
-- Recording: голый Print = выбор области, Shift+Print = весь экран,
-- Super+Print = только окно в фокусе.
hl.bind("Print", hl.dsp.exec_cmd("grimblast copysave area"))
hl.bind("SHIFT + Print", hl.dsp.exec_cmd("grimblast copysave screen"))
hl.bind("SUPER + Print", hl.dsp.exec_cmd("grimblast copysave active"))
-- Аннотация: открывает захват области в swappy (стрелки/текст/размытие/фигуры)
-- вместо прямого сохранения, через собственное действие `edit` у grimblast --
-- GRIMBLAST_EDITOR задаётся прямо в строке команды, а не экспортируется
-- глобально, так что влияет только на этот один бинд и не затрагивает
-- copysave-бинды выше (которые `edit` вообще не вызывают) ни в ту, ни в другую
-- сторону.
hl.bind("SUPER + SHIFT + Print", hl.dsp.exec_cmd("GRIMBLAST_EDITOR=swappy grimblast edit area"))
-- Запись экрана (screenrec, см. home.packages): нажать один раз, чтобы
-- начать, те же клавиши снова -- остановить; файлы в ~/Pictures/Screenshots (рядом со скриншотами). Область / весь
-- экран. SUPER+R сам по себе -- togglesplit у DMS, эти комбинации свободны.
hl.bind("SUPER + SHIFT + R", hl.dsp.exec_cmd("screenrec area"))
hl.bind("SUPER + CTRL + R", hl.dsp.exec_cmd("screenrec screen"))
-- Клавиша Win как в Windows (просили 2026-10-06):
-- - одиночное нажатие Win открывает лаунчер приложений/поиск DMS, как меню
--   «Пуск». Одинокий модификатор можно привязать только как bind на
--   *отпускание* (`bindr = SUPER, SUPER_L, ...` в hyprlang, `release = true`
--   здесь); синтаксис проверен на запущенном Hyprland 0.56.1 (зарегистрирован
--   как bindr, клавиша SUPER_L). SUPER+Space (по умолчанию у DMS) остаётся как
--   запасной вариант на случай, если нажатие срабатывает ещё и после других
--   комбинаций с Win на вашей клавиатуре.
-- - Win+E открывает файловый менеджер (Nautilus, desktop-apps.nix).
hl.bind("SUPER + SUPER_L", hl.dsp.exec_cmd("dms ipc call spotlight toggle"), { release = true })
hl.bind("SUPER + E", hl.dsp.exec_cmd("nautilus"))
-- Одна блокировка (упрощено 2026-11-02: отдельная комбинация «блокировка +
-- выключение мониторов» и механизм живых обоев/видео блокировки убраны по
-- просьбе). Win+L -- обычная блокировка DMS. Собственный заводской binds.lua у
-- DMS тоже поставляет "SUPER + ALT + L" для той же простой `lock` -- не тронуто,
-- то же поведение.
hl.bind("SUPER + L", hl.dsp.exec_cmd("dms ipc call lock lock"))

-- 2026-10-21: этот переключатель переехал с Win+Tab на Win+` (grave). У DMS уже
-- есть SUPER+TAB на его обзор (все окна, `dms ipc call hypr toggleOverview`,
-- dms/binds.lua), и этот файл тоже привязывал SUPER+Tab (hyprctl binds показал
-- оба, modmask 64): одно нажатие открывало обзор И входило в submap ниже, обзор
-- забирал клавиатуру, а Tab уходил не туда -- «кривое» поведение. Win+Tab
-- теперь только обзор DMS (окно или рабочее пространство выбираются
-- мышью/стрелками; перебора по Tab там нет), Win+` (grave, клавиша над Tab) --
-- быстрый слепой переключатель; Alt+Tab не тронут (им пользуется браузер).
--
-- Переключатель окон. Добавлен заново по просьбе пользователя после круга
-- туда-обратно (был однажды убран как "работает странно"; см. историю git,
-- коммит e8a3b7c, про исходную историю двух неудачных стартов: у заводского
-- "SUPER + TAB" у DMS баг в регистре символов, из-за которого он молча ничего
-- не делает, а собственный диспетчер cyclenext у Hyprland циклится только в
-- пределах текущего рабочего пространства, запрос на межпространственный
-- вариант апстрим закрыл как "not planned"). Та версия вручную реализовывала
-- переключение между рабочими пространствами, но переносила НАСТОЯЩИЙ фокус
-- клавиатуры на окно-кандидат при каждом отдельном нажатии Tab -- сообщено
-- вживую 2026-10-19 как "оно перехватывает фокус на них, так что я иногда
-- печатаю в консоли": при удержании Super и повторных нажатиях Tab любое
-- лишнее нажатие клавиши (или просто на один шаг больше) уже попадало в то
-- окно, на котором цикл случайно оказывался в тот момент, а не в безопасный
-- предпросмотр.
--
-- Также найдено вживую в том же сообщении, отдельно: submap, в котором это
-- живёт (wiki.hypr.land/configuring/core/binds/submaps/), был
-- ПО-НАСТОЯЩЕМУ застрявшим активным (`hl.get_current_submap()` возвращал
-- "windowswitch"), и Escape не вывел пользователя -- исправлено для той сессии
-- ручной отправкой `hl.dsp.submap("reset")`, но лежащую в основе
-- ненадёжность (нестабильность бинда выхода из submap в апстриме -- родственный,
-- но не тот же самый случай задокументирован на github.com/hyprwm/
-- Hyprland/discussions/14733) этот конфиг не может полностью исключить в
-- дальнейшем.
--
-- Что решило оба сообщения, по состоянию на 2026-11-02:
-- 1. (Заменено 2026-10-21, см. "Instant switching" ниже: фокус СНОВА
--    переносится на каждом шаге -- само окно служит предпросмотром -- а Escape
--    возвращает в окно, с которого вы начали. Версия от 2026-10-19 двигала
--    только индекс и фокусировала один раз при отпускании.)
-- 2. Одноразовый таймер (`hl.timer`, подтверждено вживую в другом месте этой
--    сессии, что срабатывает за миллисекунды), запускаемый в момент входа в
--    submap, принудительно выходит из него через 8 с, если что-то пошло не
--    так, и ни Escape, ни отпускание Super сами не вывели -- гарантирует,
--    что это не оставит сессию застрявшей, как это было вживую, независимо
--    от того, будет ли когда-нибудь полностью найдена первопричина
--    ненадёжности апстрима выше.
local altTabWindows = {}
local altTabIndex = 1
local altTabOrigin = nil

-- Мгновенное переключение (2026-10-21): тост со списком окон убран (запуск
-- `dms ipc` на каждом шаге вызывал лаги). Теперь фокус переносится на каждом
-- шаге, внутри процесса, так что обратной связью служит само окно; Escape
-- возвращает в окно, с которого вы начали. Список -- снимок, сделанный при
-- нажатии Win+grave, в порядке недавнего использования, так что повторные
-- шаги идут по нему по порядку.
local function altTabFocus(w)
  if w then
    hl.dispatch(hl.dsp.focus({ window = "address:" .. w.address }))
  end
end

local function altTabStep(delta)
  if #altTabWindows == 0 then
    return
  end
  altTabIndex = ((altTabIndex - 1 + delta) % #altTabWindows) + 1
  altTabFocus(altTabWindows[altTabIndex])
end

hl.bind("SUPER + grave", function()
  altTabWindows = hl.get_windows()
  table.sort(altTabWindows, function(a, b)
    return a.focus_history_id < b.focus_history_id
  end)
  altTabIndex = 1
  altTabOrigin = altTabWindows[1]
  altTabStep(1)
  hl.dispatch(hl.dsp.submap("windowswitch"))
  hl.timer(function()
    if hl.get_current_submap() == "windowswitch" then
      hl.dispatch(hl.dsp.submap("reset"))
    end
  end, { timeout = 8000, type = "oneshot" })
end)
hl.define_submap("windowswitch", function()
  -- Super удерживается всё время, поэтому каждая клавиша перечислена и с SUPER
  -- (Hyprland сопоставляет модификаторы точно). Внутри submap и ` , и Tab
  -- шагают по окнам; Shift -- назад.
  for _, k in ipairs({ "grave", "Tab" }) do
    hl.bind(k, function() altTabStep(1) end, { repeating = true })
    hl.bind("SUPER + " .. k, function() altTabStep(1) end, { repeating = true })
    hl.bind("SHIFT + " .. k, function() altTabStep(-1) end, { repeating = true })
    hl.bind("SUPER + SHIFT + " .. k, function() altTabStep(-1) end, { repeating = true })
  end
  hl.bind("SUPER + SUPER_L", function()
    hl.dispatch(hl.dsp.submap("reset"))
  end, { release = true })
  -- Отмена: без вызова подтверждения, ничто не получает фокус -- просто
  -- обратно к тому, что уже было в фокусе до нажатия Win+Tab. Собственное
  -- явное предупреждение вики: всегда оставляйте аварийный выход из submap на
  -- случай, если бинд на отпускание выше почему-то не сработает (таймер на 8 с
  -- выше -- второй, подстраховочный запасной вариант по той же причине).
  hl.bind("Escape", function()
    altTabFocus(altTabOrigin)
    hl.dispatch(hl.dsp.submap("reset"))
  end)
end)
-- Перевести текущее выделение (system-plan.md §5.11): SUPER+ALT+T запускает
-- translate-selection (home.packages) -- выделенный текст -> окно Dialect
-- (ru<->en выбирается скриптом). SUPER+T занят биндом терминала у DMS (засеян в
-- dms/binds-user.lua командой `dms setup`), SUPER+ALT+T там свободен.
hl.bind("SUPER + ALT + T", hl.dsp.exec_cmd("translate-selection"))
-- NIXOS-MANAGED BINDS END
HYPRLUA
      mv -f "$TMP" "$BINDS_USER"
    fi

    # Явная перезагрузка каждого запущенного Hyprland этого пользователя,
    # после того как оба файла на месте (при загрузке ничего не делает, когда
    # ещё никакой не запущен).
    for inst in "''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"/hypr/*/; do
      [ -S "$inst.socket.sock" ] || continue
      HYPRLAND_INSTANCE_SIGNATURE="$(basename "$inst")" \
        ${pkgs.hyprland}/bin/hyprctl reload >/dev/null 2>&1 || true
    done
  '';
}
