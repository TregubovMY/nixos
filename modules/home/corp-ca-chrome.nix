# Доверие к CA RNDSOFT в Chrome (2026-11-11/12). Chrome на Linux не читает
# /etc/ssl/certs, а берёт пользовательские сертификаты из NSS-базы
# ~/.pki/nssdb, поэтому `security.pki.certificateFiles` (modules/nixos/corp-ca.nix)
# ему не помогает. Политик для установки сертификатов в Chrome на Linux нет,
# отсюда activation с certutil. Откуда сертификаты и как их обновлять --
# modules/nixos/packages/rndsoft-ca.nix.
#
# Перезапись, а не накопление: перед установкой удаляются ВСЕ сертификаты с
# ником rndsoft-* (и старый ник "RNDSOFT WWW CA" из первой версии модуля),
# затем ставится текущий набор. Доверие "C,," = CA для TLS-серверов.
{ lib, pkgs, ... }:
let
  rndsoftCa = pkgs.callPackage ../nixos/packages/rndsoft-ca.nix { };
  certutil = "${pkgs.nss.tools}/bin/certutil";
in
{
  home.activation.corpCaChrome = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    db="$HOME/.pki/nssdb"
    mkdir -p "$db"
    [ -f "$db/cert9.db" ] || ${certutil} -d "sql:$db" -N --empty-password
    # `certutil -L` печатает "<ник>  <флаги доверия>"; флаги -- последнее поле.
    ${certutil} -d "sql:$db" -L | sed -n 's/^\(rndsoft-[^ ]*\|RNDSOFT WWW CA\) .*/\1/p' |
      while IFS= read -r nick; do ${certutil} -d "sql:$db" -D -n "$nick"; done
    for c in ${rndsoftCa}/*-ca.crt; do
      ${certutil} -d "sql:$db" -A -t "C,," -n "rndsoft-$(basename "$c" .crt)" -i "$c"
    done
  '';
}
