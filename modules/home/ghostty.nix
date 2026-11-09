# Эмулятор терминала Ghostty (system-plan.md §5.3, первоначально kitty --
# заменён по явной просьбе пользователя, обсуждалось вживую: zellij уже
# владеет вкладками/разделениями/мультиплексированием в этом репозитории,
# так что собственные вкладки/разделения/протокол графики kitty перед
# минимальным терминалом здесь ничего не дают; Ghostty выбран за активную
# популярность/быстрый рост и собственные нативные вкладки/разделения,
# прямая замена терминала 1:1, а не объединение нескольких инструментов).
# Минимален намеренно, как и заменяемый им конфиг kitty: здесь не
# выдумывается кастомизация темы/шрифта (та же граница «никаких выдуманных
# предпочтений», что у голых умолчаний zellij.nix и отсутствия starship.toml
# в shell.nix) -- умолчания апстрима -- разумное начало, настоящие
# предпочтения -- живое, интерактивное решение для того, кто реально
# пользуется этим терминалом изо дня в день.
{ lib, pkgs, ... }:
{
  programs.ghostty.enable = true;

  # Ctrl+V вставляет в терминале (просили 2026-10-06; умолчание ghostty --
  # Ctrl+Shift+V, оно тоже продолжает работать). Записывается как управляемый
  # блок в ~/.config/ghostty/config -- НЕ через programs.ghostty.settings:
  # тогда home-manager владел бы файлом как симлинком Nix только для чтения, а
  # `dms setup` (modules/home/hyprland.nix, dmsBootstrap) пишет именно в этот
  # файл (шрифты, отступы, подключение темы), и activation отказалась бы его
  # заменять. DMS даже поставляет эту строку закомментированной
  # (`#keybind = ctrl+v=paste_from_clipboard`); блок идёт последним, чтобы
  # побеждать. Пересобирается во временном файле и подменяется одним `mv`,
  # по той же причине, что и блоки hyprland.lua (правка на месте
  # конкурирует с перезагрузкой конфига приложением).
  #
  # Компромисс: Ctrl+V больше не доходит до программ в терминале -- в Neovim
  # режим visual-block теперь Ctrl+Q (Neovim документирует <C-q> как ту же
  # команду «для терминалов, где CTRL-V означает вставку»). Вступает в силу в
  # новых окнах ghostty, либо перезагрузите конфиг через Ctrl+Shift+,.
  home.activation.ghosttyKeys = lib.hm.dag.entryAfter [ "writeBoundary" "dmsBootstrap" ] ''
    CONF="$HOME/.config/ghostty/config"
    if [ -f "$CONF" ]; then
      TMP="$(mktemp "$CONF.XXXXXX")"
      # (второй sed: убрать завершающие пустые строки, иначе пустая строка, с
      # которой начинается блок, накапливается по одной за каждую activation)
      ${pkgs.gnused}/bin/sed '/# NIXOS-MANAGED KEYS START/,/# NIXOS-MANAGED KEYS END/d' "$CONF" \
        | ${pkgs.gnused}/bin/sed -e :a -e '/^\n*$/{$d;N;ba' -e '}' > "$TMP"
      cat >> "$TMP" <<'GHOSTTY'

# NIXOS-MANAGED KEYS START -- managed by home-manager activation
# (modules/home/ghostty.nix), don't edit between START/END by hand.
keybind = ctrl+v=paste_from_clipboard
keybind = ctrl+key_v=paste_from_clipboard
keybind = ctrl+shift+key_c=copy_to_clipboard
keybind = ctrl+shift+key_v=paste_from_clipboard
keybind = ctrl+shift+key_t=new_tab
keybind = ctrl+shift+key_w=close_surface
keybind = ctrl+shift+key_n=new_window
# Выделение идёт только в primary selection (вставка средней кнопкой), НЕ в
# основной буфер: с copy-on-select=clipboard любой щелчок в терминал (крошечное
# выделение) затирал то, что скопировано в браузере, -- Ctrl+V вставлял "\n"
# (2026-11-02). В основной буфер: выделить и Ctrl+C. Ctrl+C копирует, только
# если есть выделение, иначе уходит в программу как обычный SIGINT (performable:).
copy-on-select = true
scrollback-limit = 100000000
# ssh на хосты без terminfo xterm-ghostty: Backspace/перерисовка ломаются
# (появляются пробелы). ssh-terminfo ставит terminfo на сервер через infocmp/tic
# при первом подключении, ssh-env -- запасной вариант: TERM=xterm-256color
# (+ проброс COLORTERM), если установка не удалась. Нужна shell-интеграция
# ghostty (zsh подхватывается автоматически). Docs: ghostty.org/docs/config/reference#shell-integration-features
shell-integration-features = ssh-env,ssh-terminfo
keybind = performable:ctrl+c=copy_to_clipboard
# NIXOS-MANAGED KEYS END
GHOSTTY
      mv -f "$TMP" "$CONF"
    fi
  '';
}
