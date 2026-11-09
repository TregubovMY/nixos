# direnv + nix-direnv (system-plan.md §5.3: "авто-окружения на проект").
# nix-direnv.enable автоматически подтягивает расширение nix-direnv --
# собственная рекомендуемая home-manager связка, подтверждено через nix eval
# против закреплённого home-manager этого репозитория (см. docs/superpowers/specs/
# дисциплину проверки в стиле 2026-08-11-neovim-base-design.md: проверена
# настоящая опция, а не предположена).
{ ... }:
{
  programs.direnv = {
    enable = true;
    nix-direnv.enable = true;
    enableZshIntegration = true;
  };
}
