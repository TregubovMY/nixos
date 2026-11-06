# Logging for investigating incidents after the fact ("something asked for
# my password / an SSH key a minute ago -- who and why?"). Added 2026-11-06
# after two such cases in one day: the gnome-keyring password prompt
# (the daemon had crashed 16 h earlier, only visible in coredumpctl) and a
# Bitwarden SSH-agent approval dialog nobody could attribute to a program.
# How to use it: docs/DAILY-WORKFLOW.md, "Разбор инцидентов".
{ pkgs, ... }:
let
  # Bitwarden's agent only reports process_name ("ssh") and the host key
  # fingerprint, never the program that started ssh (git? an IDE? kandev?).
  # ssh evaluates `Match exec` for EVERY invocation, so a command there is
  # a cheap, dependency-free hook that sees the real process tree at the
  # moment ssh starts. It always exits 1 = "no match", so it can never
  # change how ssh behaves. Rejected alternatives: auditd execve rules
  # (every exec of the whole system, including Nix builds and the agent VM
  # tooling: thousands of lines an hour, and path-based filters do not work
  # with /nix/store hashes) and wrapping pkgs.openssh (rebuilds ssh and
  # still misses absolute-path callers).
  sshAudit = pkgs.writeShellScript "ssh-audit-log" ''
    # $PPID is the ssh process itself (ssh runs this through a shell).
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
  # Keep the journal long enough to look back over days, not hours.
  # It is already persistent (/var/log/journal) and was 2.1G at the time of
  # writing; the explicit cap only makes the limit visible and stable.
  # (services.journald.extraConfig is a removed option in this nixpkgs --
  # the assertion text points to settings.Journal.)
  services.journald.settings.Journal = {
    Storage = "persistent";
    SystemMaxUse = "4G";
    MaxRetentionSec = "2month";
  };

  # Every ssh start -> one line in the journal: `journalctl -t ssh-audit`.
  # The trailing `Match all` ends the Match block so nothing appended to
  # ssh_config after this file's text is accidentally scoped to it.
  programs.ssh.extraConfig = ''
    Match exec "${sshAudit} %h"
    Match all
  '';

  # Bitwarden Desktop writes its own log to ~/.config/Bitwarden/app.log
  # (electron-log: ONE rotated file of ~1 MB, so a day or two of history).
  # Its SSH agent already logs at info level: client process name, host
  # key fingerprint, "Requesting sign approval", timeouts (checked live
  # 2026-11-06). Forward only those lines and errors/warnings into the
  # journal: durable, searchable together with everything else
  # (`journalctl -t bitwarden`). Only ssh_agent lines + error/warn are
  # forwarded on purpose -- the rest of app.log is sync chatter, and the
  # CLAUDE.md rule "never log secrets" is easier to keep with a whitelist.
  # No higher log level was set: info already contains everything above,
  # and a RUST_LOG=debug override for the napi module is undocumented.
  systemd.user.services.bitwarden-log-to-journal = {
    description = "Copy Bitwarden SSH-agent and error log lines to the journal";
    wantedBy = [ "default.target" ];
    serviceConfig = {
      Restart = "always";
      RestartSec = 5;
    };
    script = ''
      # -n 0: only new lines (history stays in app.log); -F: survives
      # rotation and a not-yet-existing file before Bitwarden's first run.
      ${pkgs.coreutils}/bin/tail -n 0 -F "$HOME/.config/Bitwarden/app.log" 2>/dev/null \
        | ${pkgs.gnugrep}/bin/grep --line-buffered -E 'ssh_agent|\[(error|warn)\]' \
        | ${pkgs.systemd}/bin/systemd-cat -t bitwarden
    '';
  };
}
