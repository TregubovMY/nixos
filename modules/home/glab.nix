# glab (GitLab CLI) defaults to gitlab.com and hangs until timeout when the
# host is not set (ai-public/local/gitlab.md). `glab config set -g host`
# would write ~/.config/glab-cli/config.yml -- the same file that holds the
# token after `glab auth login`, so it cannot be a managed file. glab reads
# GITLAB_HOST instead (non-secret), which is why it lives here.
# The token itself: read-only PAT (read_api + read_repository) from
# https://br.rnds.pro/-/user_settings/personal_access_tokens, kept in
# Bitwarden, entered once: `glab auth login --hostname br.rnds.pro`.
{ ... }:
{
  home.sessionVariables.GITLAB_HOST = "br.rnds.pro";
}
