# opencode config for the corporate LiteLLM gateway (litellm.api.rnds.pro).
# Source: ai-public/LOCAL.md step 5 (the repo of the company's AI-access
# instructions); only the provider block is taken, models: glm-5.2 only
# (asked 2026-11-09), add new ones from `/models` / the gateway's /v1/models.
#
# The token is NOT in this file and not in the Nix store: opencode reads it
# at start from a plain file via its `{file:...}` substitution (docs
# "Config -> File references"), so no wrapper script and no env variable is
# needed. The file is filled by hand from Bitwarden (README, «Секреты»):
#   mkdir -p -m 700 ~/.config/agent-secrets
#   (paste the token) > ~/.config/agent-secrets/litellm-token ; chmod 600 it
# Why this directory: it is the ONE secrets directory agent-vm mounts
# read-only into the VM at the same path (agent-vm.nix, secretsDir), so the
# same opencode.json works on the host and in the VM. Keep host-only secrets
# elsewhere. One token for both for now (asked 2026-11-09).
#
# Header name: the gateway wants `x-litellm-api-key`, not the usual
# Authorization: Bearer (ai-public/LOCAL.md, "Если что-то не работает").
{ ... }:
{
  xdg.configFile."opencode/opencode.json".text = builtins.toJSON {
    "$schema" = "https://opencode.ai/config.json";
    provider.litellm = {
      npm = "@ai-sdk/openai-compatible";
      name = "litellm";
      options = {
        baseURL = "https://litellm.api.rnds.pro";
        headers."x-litellm-api-key" = "{file:~/.config/agent-secrets/litellm-token}";
      };
      models."glm-5.2".name = "glm-5.2";
    };
    model = "litellm/glm-5.2";
  };
}
