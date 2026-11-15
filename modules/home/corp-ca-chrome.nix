# Доверие к корпоративным CA в Chrome (2026-11-11/12). Chrome на Linux не
# читает /etc/ssl/certs, а берёт пользовательские сертификаты из NSS-базы
# ~/.pki/nssdb, поэтому `security.pki.certificateFiles` (modules/nixos/corp-ca.nix)
# ему не помогает. Политик для установки сертификатов в Chrome на Linux нет,
# отсюда activation с certutil. Откуда сертификаты и как их обновлять --
# modules/nixos/packages/corp-ca.nix; включается и настраивается опцией
# corpCa (локальные настройки).
#
# Перезапись, а не накопление: перед установкой удаляются ВСЕ сертификаты с
# ником <nickPrefix>-*, затем ставится текущий набор. Доверие "C,," = CA для
# TLS-серверов.
{ lib, pkgs, osConfig, ... }:
let
  cfg = osConfig.corpCa;
  certutil = "${pkgs.nss.tools}/bin/certutil";
  prefix = lib.escapeShellArg cfg.nickPrefix;
in
{
  home.activation.corpCaChrome = lib.mkIf cfg.enable (lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    db="$HOME/.pki/nssdb"
    mkdir -p "$db"
    [ -f "$db/cert9.db" ] || ${certutil} -d "sql:$db" -N --empty-password
    # `certutil -L` печатает "<ник>  <флаги доверия>"; флаги -- последнее поле.
    ${certutil} -d "sql:$db" -L | sed -n "s/^\\(${cfg.nickPrefix}-[^ ]*\\) .*/\\1/p" |
      while IFS= read -r nick; do ${certutil} -d "sql:$db" -D -n "$nick"; done
    for c in ${cfg.package}/*.crt; do
      [ "$(basename "$c")" = bundle.crt ] && continue
      ${certutil} -d "sql:$db" -A -t "C,," -n ${prefix}-"$(basename "$c" .crt)" -i "$c"
    done
  '');
}
