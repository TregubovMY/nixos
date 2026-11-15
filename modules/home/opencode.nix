# ~/.config/opencode/opencode.json -- «живой» симлинк на opencode.json в
# каталоге локальных настроек (а не на его копию в /nix/store): почему и
# откуда файл -- modules/nixos/opencode.nix. Ссылка заводится, только когда
# файл в локальных настройках есть, поэтому битой она не бывает (ревью
# 2026-11-13: раньше вела в зашитый ~/code/nixos).
{ config, lib, osConfig, ... }:
{
  xdg.configFile."opencode/opencode.json" = lib.mkIf (osConfig.opencode.configFile != null) {
    source = config.lib.file.mkOutOfStoreSymlink "${osConfig.localConfig.dir}/opencode.json";
  };
}
