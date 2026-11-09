# Журналирование для разбора инцидентов постфактум («что-то запросило мой
# пароль / ключ SSH минуту назад -- кто и зачем?»). Добавлено 2026-11-06
# после двух таких случаев за один день: запрос пароля gnome-keyring
# (демон упал 16 ч назад, виден только в coredumpctl) и диалог одобрения
# SSH-агента Bitwarden, который никто не смог отнести к программе.
# Как пользоваться: docs/DAILY-WORKFLOW.md, "Разбор инцидентов".
{ pkgs, ... }:
let
  # Агент Bitwarden сообщает только process_name ("ssh") и отпечаток ключа
  # хоста, но никогда не программу, запустившую ssh (git? IDE? kandev?).
  # ssh вычисляет `Match exec` при КАЖДОМ запуске, поэтому команда там --
  # дешёвый хук без зависимостей, видящий настоящее дерево процессов в
  # момент старта ssh. Он всегда завершается с кодом 1 = «нет
  # совпадения», так что никогда не может изменить поведение ssh.
  # Отвергнутые альтернативы: правила execve у auditd (каждый exec во всей
  # системе, включая сборки Nix и инструменты VM агентов: тысячи строк в
  # час, а фильтры по пути не работают с хэшами /nix/store) и оборачивание
  # pkgs.openssh (пересобирает ssh и всё равно пропускает вызывающих по
  # абсолютному пути).
  sshAudit = pkgs.writeShellScript "ssh-audit-log" ''
    # $PPID -- сам процесс ssh (ssh запускает это через оболочку).
    pid=$PPID
    chain=""
    depth=0
    while [ "$pid" -gt 1 ] && [ "$depth" -lt 8 ]; do
      comm=$(cat /proc/$pid/comm 2>/dev/null) || break
      chain="$chain <- $pid:$comm"
      pid=$(${pkgs.gnused}/bin/sed -n 's/^PPid:[[:space:]]*//p' /proc/$pid/status 2>/dev/null)
      [ -n "$pid" ] || break
      depth=$((depth + 1))
    done
    args=$(tr '\0' ' ' < /proc/$PPID/cmdline 2>/dev/null)
    ${pkgs.util-linux}/bin/logger -t ssh-audit -p auth.info \
      "host=$1 cwd=$(readlink /proc/$PPID/cwd 2>/dev/null) chain=''${chain# <- } args=[$args]"
    exit 1
  '';
in
{
  # Держать журнал достаточно долго, чтобы заглянуть назад на дни, а не часы.
  # Он уже постоянный (/var/log/journal) и на момент написания занимал
  # 2.1G; явный лимит лишь делает ограничение видимым и стабильным.
  # (services.journald.extraConfig -- удалённая опция в этом nixpkgs --
  # текст assertion указывает на settings.Journal.)
  services.journald.settings.Journal = {
    Storage = "persistent";
    SystemMaxUse = "4G";
    MaxRetentionSec = "2month";
  };

  # Каждый запуск ssh -> одна строка в журнале: `journalctl -t ssh-audit`.
  # Завершающий `Match all` закрывает блок Match, чтобы ничто, дописанное в
  # ssh_config после текста этого файла, случайно не оказалось в его области.
  programs.ssh.extraConfig = ''
    Match exec "${sshAudit} %h"
    Match all
  '';

  # Bitwarden Desktop пишет собственный лог в ~/.config/Bitwarden/app.log
  # (electron-log: ОДИН ротируемый файл ~1 МБ, то есть день-два истории).
  # Его SSH-агент уже логирует на уровне info: имя клиентского процесса,
  # отпечаток ключа хоста, "Requesting sign approval", таймауты (проверено
  # вживую 2026-11-06). В журнал пересылаются только эти строки и
  # ошибки/предупреждения: долговечно, ищется вместе со всем остальным
  # (`journalctl -t bitwarden`). Пересылаются только строки ssh_agent +
  # error/warn намеренно -- остальное в app.log это болтовня синхронизации,
  # а правило CLAUDE.md «никогда не логировать секреты» проще соблюдать с
  # белым списком. Более высокий уровень логирования не задавался: info уже
  # содержит всё перечисленное выше, а переопределение RUST_LOG=debug для
  # модуля napi не документировано.
  systemd.user.services.bitwarden-log-to-journal = {
    description = "Copy Bitwarden SSH-agent and error log lines to the journal";
    wantedBy = [ "default.target" ];
    serviceConfig = {
      Restart = "always";
      RestartSec = 5;
    };
    script = ''
      # -n 0: только новые строки (история остаётся в app.log); -F: переживает
      # ротацию и ещё не существующий файл до первого запуска Bitwarden.
      ${pkgs.coreutils}/bin/tail -n 0 -F "$HOME/.config/Bitwarden/app.log" 2>/dev/null \
        | ${pkgs.gnugrep}/bin/grep --line-buffered -E 'ssh_agent|\[(error|warn)\]' \
        | ${pkgs.systemd}/bin/systemd-cat -t bitwarden
    '';
  };
}
