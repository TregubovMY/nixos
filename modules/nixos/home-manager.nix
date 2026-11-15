# Включает home-manager как инфраструктуру, встроенную в модули NixOS (а не
# отдельный `home-manager switch`) — соответствует таблице архитектуры в
# system-plan.md §2 («привязка к NixOS-модулям»). Требует, чтобы
# home-manager.nixosModules.home-manager был импортирован рядом с этим
# модулем на уровне flake (тот же шаблон, что уже использует
# disko.nixosModules.disko) — этот файл лишь задаёт опции, которые
# предоставляет тот модуль, сам он его не импортирует. Блока
# home-manager.users.<имя> здесь нет: он зависит от хоста (настоящее имя
# пользователя), та же граница, что уже есть у users.users.* в этом
# репозитории — см. docs/superpowers/specs/2026-08-11-home-manager-design.md.
{ localInput, ... }:
{
  # Повторно использует уже вычисленные pkgs самого хоста вместо второго
  # импорта nixpkgs -- дешевле, и nixpkgs.config.allowUnfree (задаётся на
  # уровне хоста, например для хостов, импортирующих desktop-apps.nix)
  # остаётся видимым и для собственных пакетов home-manager.
  home-manager.useGlobalPkgs = true;
  # Устанавливает home.packages в /etc/profiles/per-user/<имя> (современный
  # путь, встроенный в модули NixOS) вместо устаревшего ~/.nix-profile.
  home-manager.useUserPackages = true;
  # Каталог локальных настроек (flake.nix, inputs.local) -- и модулям
  # home-manager: оттуда берётся необязательный dms-session.json
  # (modules/home/hyprland.nix, dmsSeed).
  home-manager.extraSpecialArgs = { inherit localInput; };
}
