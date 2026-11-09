# Композитор Hyprland + сопутствующий стек пакетов (system-plan.md
# §5.2). programs.hyprland.enable уже по умолчанию выставляет рабочие
# значения для xdg.portal.enable, portalPackage (-> xdg-desktop-portal-hyprland)
# и xwayland.enable -- подтверждено вычислением реальных значений опций
# модуля по умолчанию против закреплённого nixpkgs этого репозитория (см.
# docs/superpowers/specs/2026-08-11-hyprland-design.md, "Research
# findings"), а не предположено из плоского списка пакетов в §5.2. Реальное
# содержимое конфига живёт в modules/home/hyprland.nix, см.
# docs/superpowers/specs/2026-08-12-hyprland-config-design.md и
# docs/REFERENCE.md «Hyprland + DankMaterialShell (DMS)» (файл плана
# tingly-doodling-phoenix.md так и не был закоммичен) про последующий
# переход на DankMaterialShell.
#
# waybar/fuzzel/mako/hyprlock/hypridle/hyprpolkitagent раньше были
# перечислены здесь -- убраны, DankMaterialShell (modules/home/hyprland.nix)
# заменяет их все как одна интегрированная система (подтверждено явным
# утверждением его собственного README «replaces waybar, swaylock,
# swayidle, mako, fuzzel, polkit»). security.pam.services.hyprlock убран по
# той же причине -- собственный экран блокировки DMS сам занимается PAM
# (его модуль NixOS настраивает отдельную службу PAM dankshell-u2f, когда
# включена его опция ключа безопасности, здесь не используется).
{ pkgs, ... }:
{
  programs.hyprland = {
    enable = true;
    # UWSM (Universal Wayland Session Manager) -- greetd запускал голый
    # бинарь `Hyprland` через exec (см. modules/nixos/greetd.nix), который
    # при каждой загрузке печатает "Hyprland was started without
    # start-hyprland. This is strongly discouraged...": настоящее,
    # описанное в документации апстрима предупреждение
    # (github.com/hyprwm/Hyprland/discussions/12661), а не косметический
    # шум от собственного конфига этого репозитория. Первопричина: при таком
    # запуске Hyprland никогда не импортирует своё окружение в окружение
    # активации systemd/D-Bus и сам не запускает graphical-session(-pre).target,
    # так что всё, что зависит от этих целей (порталы, xdg-autostart),
    # полагается на удачу/порядок запуска, а не на настоящую зависимость.
    # withUWSM = true включает собственную интеграцию этого модуля с
    # апстримом (подтверждено прямым чтением nixos/modules/programs/wayland/
    # hyprland.nix в закреплённой ревизии nixpkgs этого репозитория, а не
    # предположено по памяти): он автоматически включает
    # programs.uwsm.enable, что генерирует (среди прочего) запись сессии
    # .desktop "Hyprland (uwsm-managed)" (hyprland-uwsm.desktop,
    # Exec=uwsm start -e -D Hyprland hyprland.desktop) рядом с обычным
    # hyprland.desktop.
    # Поправка, найдено вживую 2026-10-18: более ранняя версия этого
    # комментария предполагала, что одного `start-hyprland` (на что раньше
    # напрямую указывал --cmd у greetd) уже достаточно, чтобы получить плюсы
    # UWSM, раз withUWSM=true. Живые данные показали обратное -- в дереве
    # процессов нет `uwsm`, `xdg-desktop-autostart.target` никогда не
    # загружался, поэтому записи ~/.config/autostart/*.desktop
    # (Bitwarden/Telegram/Throne) молча не запускались. `start-hyprland`
    # оборачивает только сам бинарь композитора; чтобы реально пройти через
    # UWSM (а значит и через `xdg-desktop-autostart.target`,
    # system/boot/systemd/user.nix), нужна именно точка входа
    # `hyprland-uwsm.desktop`. Исправлено в modules/nixos/greetd.nix
    # (dms-greeter + defaultSession = "hyprland-uwsm" теперь разрешаются
    # в эту запись), так что это всё-таки НЕ мёртвый конфиг -- это
    # настоящий, используемый путь запуска. НЕ относится сюда: оговорка с
    # вики про «отключение wayland.windowManager.hyprland.systemd.enable» --
    # этот репозиторий вообще никогда не использовал тот модуль home-manager
    # (см. заголовочный комментарий modules/home/hyprland.nix о причинах),
    # так что отключать нечего.
    withUWSM = true;
  };

  environment.systemPackages = with pkgs; [
    grim
    slurp
    wf-recorder
    # hyprpaper убран (2026-10-06): обои рисует сам DMS, и здесь hyprpaper
    # никто никогда не запускал -- та же история мёртвого груза, что и у
    # cliphist ниже.
    # cliphist убран (2026-09-11): был мёртвым грузом и раньше --
    # проверен настоящий действующий код modules/ с grep (а не
    # планировочные документы до DMS в docs/superpowers/plans|specs, где
    # он всё ещё показан), и здесь никто никогда не запускал демон
    # `wl-paste --watch cliphist store`, необходимый для его наполнения,
    # и не привязывал ни один выбор вида `cliphist list | ... |
    # wl-copy` -- они существовали только в проектных документах до DMS,
    # но никогда не попадали в настоящие бинды modules/home/hyprland.nix.
    # Теперь он и независимо избыточен: закреплённая ревизия DMS этого
    # flake (github:AvengeMedia/DankMaterialShell, 2026-08-11) новее DMS
    # 1.2 "Spicy Miso" (вышла 2026-01-13, по danklinux.com/blog/
    # v1-2-release), в которой появилась «полная интеграция буфера обмена и
    # его истории без зависимостей -- без внешних инструментов, таких как
    # cliphist или wl-clipboard» (собственная БД bbolt в
    # ~/.cache/DankMaterialShell/clipboard/). wl-clipboard пока оставлен,
    # хотя здесь он тоже не используется -- он намного меньше и
    # универсальнее (wl-copy/wl-paste), вероятная будущая зависимость
    # скриптов, вне рамок этой конкретной проверки.
    wl-clipboard
    # qt5ct/qt6ct + kvantum: единственный пункт «qt5/qt6ct + kvantum» в
    # system-plan.md §5.2 на деле — четыре отдельных пакета с неочевидными
    # путями атрибутов: голого qt6ct нет (переименован), голого qt5ct тоже
    # нет (нужен префикс libsForQt5). Подтверждено через nix eval против
    # закреплённого nixpkgs этого репозитория, а не предположено. К DMS
    # не относится (Qt-темизация других Qt-приложений вроде RubyMine),
    # оставлено.
    libsForQt5.qt5ct
    qt6Packages.qt6ct
    libsForQt5.qtstyleplugin-kvantum
    kdePackages.qtstyleplugin-kvantum
    # Сообщено вживую: док/панель задач/лаунчер в DMS вообще не показывали
    # иконки приложений. Первопричина -- этот репозиторий нигде никогда не
    # устанавливал НИКАКУЮ тему иконок (grep по modules/home, modules/nixos:
    # ноль совпадений до этого). DMS разрешает иконки через систему тем
    # иконок Qt6 и, по собственной документации (danklinux.com/docs/dankmaterialshell/
    # icon-theming), читает QS_ICON_THEME, если она задана, что
    # перекрывает всё остальное -- проще, чем ещё и подключать qt6ct.conf/
    # gtk settings.ini только ради указания темы. papirus-icon-theme: собственная
    # документация DMS перечисляет её первой в разделе «Material Design
    # style», что совпадает с собственной эстетикой Material Design у DMS.
    # hicolor-icon-theme: базовая запасная тема freedesktop, чтобы
    # приложения, чей .desktop Icon= не покрыт Papirus, всё же получили
    # *что-то* вместо пустого квадрата.
    papirus-icon-theme
    hicolor-icon-theme
  ];

  # QS_ICON_THEME приоритетнее остальных путей поиска темы иконок DMS
  # (файлы конфигурации gtk3/qt6ct/kde) по собственной документации DMS --
  # одна переменная окружения вместо того, чтобы ещё и вести qt6ct.conf/gtk
  # settings.ini только ради этого. environment.sessionVariables (а не
  # home-manager), потому что DMS/Hyprland подхватывают окружение
  # графической сессии раньше, чем применились бы любые пользовательские
  # переменные сессии home-manager.
  environment.sessionVariables.QS_ICON_THEME = "Papirus-Dark";

  # Исправляет размытый/пикселизованный текст в VS Code (и во всех остальных
  # приложениях на Electron), сообщено вживую 2026-10-18. Первопричина,
  # подтверждённая вживую: без этой переменной Electron не включает свой
  # нативный бэкенд Wayland и откатывается на запуск под XWayland
  # (`hyprctl clients` показал `xwayland: 1` для окна VS Code против
  # `xwayland: 0` для Firefox, который уже рендерится нативно и выглядел
  # нормально) -- а масштаб Hyprland на DP-1 здесь дробный, 1.07 (`hyprctl
  # monitors`), и путь XWayland «целочисленный масштаб, затем увеличение»
  # рисует текст размытым. Стандартное, хорошо документированное
  # исправление NixOS/Electron: эта переменная заставляет собственное
  # автоопределение платформы Ozone у Electron выбирать нативный Wayland
  # (--ozone-platform=wayland), как уже рендерится Firefox, при любом
  # дробном масштабе. environment.sessionVariables (а не home-manager) по
  # той же причине, что и QS_ICON_THEME выше -- подхватывается раньше, чем
  # применились бы любые пользовательские переменные сессии home-manager.
  environment.sessionVariables.NIXOS_OZONE_WL = "1";

  # Bitwarden Desktop как SSH-агент (system-plan.md §6/§7: ключи SSH живут
  # только в Bitwarden, никогда на диске в виде защищённых паролем файлов,
  # никогда в sops-nix/git). Включите Settings → SSH agent в клиенте
  # Bitwarden один раз после входа; разблокировка vault'а затем заменяет
  # запрос парольной фразы по каждому ключу на всю сессию.
  # `~/.bitwarden-ssh-agent.sock` — путь сокета для обычного пакета nixpkgs
  # `bitwarden-desktop` (desktop-apps.nix) -- сборки Flatpak/Snap используют
  # другой путь под ~/.var/app или ~/snap, здесь не применимо. Подтверждено
  # по bitwarden.com/help/ssh-agent (2026-10-07). $HOME раскрывается, потому
  # что environment.sessionVariables подгружается как shell-скрипт
  # (/etc/set-environment), тот же механизм, на который опирается
  # QS_ICON_THEME выше.
  environment.sessionVariables.SSH_AUTH_SOCK = "$HOME/.bitwarden-ssh-agent.sock";

  # Без этого сказанное выше молча перекрывается: подтверждено вживую
  # 2026-10-19, SSH_AUTH_SOCK в настоящей сессии был
  # /run/user/1000/gcr/ssh ("The agent has no identities", что ломало `git
  # push`), а не сокет Bitwarden, хотя /etc/set-environment корректно
  # экспортировал наш. Первопричина -- gcr-ssh-agent.socket, поставляемый
  # пакетом `gcr` (притянут транзитивно через services.gnome.gnome-keyring
  # выше, modules/nixos/greetd.nix), регистрирует собственный SSH-агент и
  # сам задаёт SSH_AUTH_SOCK через systemd --user ПОСЛЕ того, как при входе
  # отработает /etc/set-environment, так что побеждает он. Известный,
  # распространённый конфликт -- тот же юнит, тот же симптом, описан в
  # трекере ошибок/на форуме Arch (bbs.archlinux.org/viewtopic.php?id=293602)
  # с тем же исправлением: замаскировать юнит. Нам нужен только Secret
  # Service у gnome-keyring (пароли/токены для Chrome/VSCode/DankCalendar, см.
  # greetd.nix) -- его посторонний SSH-агент никогда не был нужен, Bitwarden
  # — единственный SSH-агент, который настраивает этот репозиторий
  # (system-plan.md §6/§7).
  systemd.user.services."gcr-ssh-agent".enable = false;
  systemd.user.sockets."gcr-ssh-agent".enable = false;

  # Nerd Font на уровне всей системы через fonts.packages (опция NixOS, а не
  # home-manager -- fontconfig в любом случае общий на всю систему).
  # nixpkgs реструктурировал прежний монолитный атрибут `nerdfonts` (который
  # тянул всю многогигабайтную коллекцию через переопределение `fonts = [...]`)
  # в один пакет на семейство шрифтов в пространстве имён `nerd-fonts` --
  # `nerdfonts` на закреплённом nixpkgs этого репозитория больше вообще не
  # разрешается. JetBrainsMono выбран как единственный разумный вариант по
  # умолчанию: в этом репозитории уже есть starship (значки сегментов
  # приглашения), eza (значки типов файлов) и lazygit (глифы интерфейса) в
  # modules/home/shell.nix/neovim.nix, и все они рисуют глифы из области
  # private-use, которых нет в обычном шрифте -- но ни один из них пока не
  # настроен реально ИСПОЛЬЗОВАТЬ его (та же граница «никаких выдуманных
  # предпочтений», что и в modules/home/ghostty.nix: установка шрифта делает
  # глифы доступными, а выбор его как шрифта kitty/ghostty/starship -- это
  # отдельное живое решение для того, кто пользуется терминалом).
  fonts.packages = [ pkgs.nerd-fonts.jetbrains-mono ];
}
