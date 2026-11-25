# Не давать клиентам pipewire (quickshell/DMS и др.) RT-потоки через rtkit.
#
# Найдено 2026-11-24 после обновления nixpkgs 2026-11-13 (pipewire 1.6.9 ->
# 1.6.11, Qt 6.11 -> 6.12, Hyprland 0.56 -> 0.57): dms.service падал десятки
# раз с "UI exited: signal: killed" / status=137, без OOM и coredump. Каждый раз
# за ≤0.5 с до смерти rtkit-daemon писал "made thread ... of process <quickshell>
# RT". Причина (проверена опытом, PIPEWIRE_DEBUG=mod.rt:5):
#
#   mod.rt: clamping rt.time.soft from 18446744073709551615 to 0 because of RTKit
#   mod.rt: set_rlimit() rt.time.soft:0 rt.time.hard:0
#
# то есть libpipewire-module-rt в клиенте ставит RLIMIT_RTTIME = 0, хотя сам
# rtkit отдаёт RTTimeUSecMax = 200000 (busctl get-property ... RTTimeUSecMax).
# Лимит 0 ядро проверяет на первом же тике: любой RT-поток, не заснувший сразу,
# убивается вместе с процессом (SIGKILL, без записи в журнал). Воспроизводится
# на чистой базовой client.conf, без наших drop-in. Клиенты без RT-потоков
# (wireplumber с лимитом 0/0) живы; quickshell создаёт RT-поток на звук
# уведомления и умирает. Серверы pipewire/pipewire-pulse лимит не получают.
#
# Что НЕ работает (пробовалось, не повторять): rt.time.soft/hard = -1 в
# libpipewire-module-rt -- это и есть значение по умолчанию ("бесконечность"),
# его и урезает до 0 код rtkit-ветки; второй drop-in с этим модулем лишь
# грузит модуль повторно поверх уже выставленного нулевого лимита (который
# нельзя поднять обратно без root).
#
# Обход: отключить модуль rt у клиентов (условие module.rt = !false в
# client.conf). Лимит тогда не трогается (проверено: pw-mon rttime
# 0/0 -> unlimited). Цена -- клиентские аудио-потоки без RT-приоритета; для
# уведомлений и обычного воспроизведения незаметно, RT-планирование серверов
# pipewire/pipewire-pulse (pipewire.conf, а не client.conf) не затронуто.
# Опция services.pipewire.extraConfig.client превращается в drop-in
# /etc/pipewire/client.conf.d. Убрать модуль, когда апстрим исправит
# clamping (смотреть pipewire после 1.6.11).
{ ... }:
{
  services.pipewire.extraConfig.client."99-no-rt" = {
    "context.properties" = {
      "module.rt" = false;
    };
  };
}
