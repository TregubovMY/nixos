# Защита quickshell (DMS) от тихого SIGKILL из-за RLIMIT_RTTIME.
#
# Найдено 2026-11-24 после обновления nixpkgs 2026-11-13 (Qt 6.11.2 -> 6.12.0,
# pipewire 1.6.9 -> 1.6.11, Hyprland 0.56 -> 0.57): dms.service падал 6 раз за
# сутки с "UI exited: signal: killed" / status=137, без OOM и без coredump. Во
# всех 6 случаях rtkit-daemon выдавал realtime-приоритет потоку убитого процесса
# quickshell за 0-0.5 с до смерти ("Successfully made thread ... RT"). rtkit
# принимает клиента, только если тот выставил RLIMIT_RTTIME <= 200 мс
# (rtkit-daemon --rttime-usec-max); RT-поток, не засыпающий дольше лимита,
# убивается ядром целиком, молча. Причина, по которой поток quickshell
# (звуки уведомлений DMS, Qt Multimedia/pipewire) не засыпает, не выяснена --
# корреляция по времени полная, но прямого доказательства нет.
#
# Обход: снять лимит у клиентской библиотеки pipewire (-1 = без лимита).
# Тогда rtkit откажет в RT (лимит не выставлен), поток работает с обычным
# приоритетом и убить его некому; цена -- звук может изредка запинаться под
# нагрузкой. Опция services.pipewire.extraConfig.client превращается в
# drop-in /etc/pipewire/client.conf.d (client-rt удалена из nixpkgs).
# Если после обновлений пакетов падения прекратятся сами -- модуль можно убрать.
{ ... }:
{
  services.pipewire.extraConfig.client."99-no-rttime" = {
    "context.modules" = [
      {
        name = "libpipewire-module-rt";
        args = {
          "rt.time.soft" = -1;
          "rt.time.hard" = -1;
        };
        flags = [ "ifexists" "nofail" ];
      }
    ];
  };
}
