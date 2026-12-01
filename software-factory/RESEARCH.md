# Исследовательский реестр: ссылки, кандидаты и проверка

## Как пользоваться

Это перенос результатов обсуждений, а не новая независимая верификация всех ссылок. Сведения о версиях, CLI, поддержке провайдеров и цифрах из предыдущих обсуждений могут быть устаревшими или ошибочными. На этапе реализации открывать официальный README/docs/changelog и исходный код, фиксировать дату и commit/version; затем проверять локально. Не использовать этот список как список обязательных установок. Не доверять числу звёзд как показателю безопасности.

## Инструменты в согласованном MVP

| Компонент | Ссылка/ориентир | Что проверить |
|---|---|---|
| Orca | https://orca.dev/ ; https://orca.dev/docs ; https://github.com/stablyai/orca | Remote VM, Runs/Tasks/Dispatches/Gates, per-worker runtime, worktree local artifacts, persistence. Оркестрация может быть экспериментальной |
| Pi | https://github.com/earendil-works/pi ; https://pi.dev/ | CLI/RPC, provider IDs, skills, APPEND_SYSTEM.md, permissions events, session JSONL, native compaction |
| OpenCode | https://opencode.ai/docs/ ; https://opencode.ai/docs/agents/ ; https://github.com/anomalyco/opencode | Permissions/agents, auto classification candidate, global/project instructions, Orca integration |
| Codex | https://github.com/openai/codex ; https://developers.openai.com/codex/ | Native GPT baseline, auth, sandbox/approvals, sessions, skills, structured integration |
| Claude Code | https://code.claude.com/docs/ | Native subscription login, Auto Mode, permissions settings, `/doctor prompt-audit`, `/skill-doctor`, `/fewer-permission-prompts`, actual installed version |
| Vercel Skills | https://github.com/vercel-labs/skills | CLI install/update/frozen behavior, lockfile schema, selected agent targets, private repos, integrity hashes |
| Matt Pocock Skills | https://github.com/mattpocock/skills | grill-me, ask-matt, to-tickets, implement, tdd, code-review, codebase-design, handoff/retro availability and overlap. Names may change |
| OpenSpec | https://github.com/Fission-AI/OpenSpec | Native commands, current/archive structure, local ignored files, multi-repo parent/child spec strategy |
| Playwright CLI | https://github.com/microsoft/playwright-cli | Current package/install instructions, Agent Skills, browser on NixOS, headless screenshots |
| microvm.nix | https://github.com/astro/microvm.nix | Actual current VM may use other hypervisor; shares, persistent storage, network |
| Podman | https://podman.io/ | Rootless socket/network, Compose/Testcontainers, project isolation |
| Bitwarden | https://bitwarden.com/help/cli/ | Password Manager CLI, safe credential retrieval on trusted host; not Secrets Manager |

## Intelligent permission classifier: first-run candidates

Pi candidates from previous research (not installed or audited):

- https://github.com/czottmann/pi-automode
- https://pi.dev/packages/pi-permission-classifier
- https://pi.dev/packages/%40nilskluewer/pi-auto-permission-gate
- https://github.com/GeorgeDong32/pi-permission-modes
- https://pi.dev/packages/auto-permission-system
- https://github.com/earendil-works/pi/blob/main/packages/coding-agent/examples/extensions/permission-gate.ts

OpenCode candidate: `opencode-auto-approval-plugin` (previously surfaced at https://www.opendock.net/plugins/opencode-auto-approval-plugin/ ; find canonical repo and inspect source rather than trusting directory listing). OpenCode built-in `allow/ask/deny` is not itself proof of LLM classifier.

Selection checklist: maintained versions, license, author/repo identity, install scripts, event coverage beyond Bash, command context, mandatory ask and deny precedence, fail-closed errors, provider authentication/privacy, cost/latency, test coverage, logs/redaction, uninstall/rollback. Test in disposable workspace before enabling. No secrets sent to classifier except permitted data. Select only one classifier per harness unless concrete reason otherwise.

## Orca extensions — optional first-run evaluation

- Walkthrough: https://orca.dev/plugins/felipemayerdev/orca-walkthrough — candidate for human review artifacts, schema/compatibility verify.
- Orchestra: https://orca.dev/plugins/joneszeng/orca-orchestra
- Merge & Review: https://orca.dev/plugins/computerhof/orca-merge-review
- Coordinator Board: https://orca.dev/plugins/jdflament/orca-coordinator

Do not install all. Built-in orchestration first. A Markdown walkthrough is an acceptable fallback. Verify native tools such as `orca status --json`, `orca skills get orchestration --full`, installation of `orca-cli` skill via Vercel Skills against current docs before running.

## Ideas to borrow, not necessarily install

| Source | Useful idea | Status |
|---|---|---|
| https://github.com/cursor/plugins/tree/main/pstack | reflect, correct, automate-me, architecture, handoff/work logs; turn repeated mistakes into better code/tests/constraints | Selective review; full package deferred |
| https://github.com/cursor/plugins/tree/main/thermos | Deep quality/security review, combine justified findings | Candidate; avoid duplicate reviewer skills |
| https://github.com/zazencodes/zazencodes-season-3/tree/main/src/software-factory-claude-code-v2 | Deterministic check gate before LLM review; CLI-owned job state; routing | Reference architecture, not approved runtime |
| https://github.com/arttus/software-factory | Possible portable derivative | Unverified candidate |
| https://github.com/mattpocock/sandcastle | Worktree/container engine and DAG, possible Podman support/templates/Pi | Deferred unless Orca gap; verify rootless, custom GitLab tracker, amount of TypeScript, writable parent Git mounts |
| https://github.com/google-research/harness2 | Harness optimization through propose/probe/compose, baseline vs candidates | Deferred research lab; OpenCode/Codex executor claims verify; do not use with production tokens, sandbox/network defaults need checking |
| https://github.com/microsoft/apm | More comprehensive package/dependency management | Alternative to Vercel Skills if team packaging needs it |
| https://github.com/NVIDIA/OpenShell | External sandbox/credential injection | Deferred broker; full Bitwarden/GitLab/OCI chain not validated |
| https://github.com/pingdotgg/t3code | Structured multi-harness UI, handoff/delegation | Deferred, Orca selected |
| https://github.com/herdrdev/herdr | Agent-aware terminal runtime | Deferred minimalist alternative |
| https://github.com/google-gemini/gemini-cli | Gemini native harness reference | Deferred; verify current Google Antigravity tooling if needed |
| https://github.com/antithesishq/bombadil | Property-based UI exploration | Deferred advanced QA |
| https://github.com/mbj/mutant | Ruby mutation testing | Deferred |
| https://github.com/rantly-rb/rantly | Ruby property-based testing | Deferred |
| https://github.com/schemathesis/schemathesis | OpenAPI generative API testing | Deferred |
| https://docs.pact.io/ | Contract tests | Use existing project support; new adoption as needed |

Other prior candidates (names only, discover exact canonical repositories before considering): CASS cross-harness session search, `pi-session-memory`, `pi-obsidian-memory`, pi-self-learning, `pi-openai-codex-compat`, `pi-glm-tweaks`, `pi-model-system-prompt`, `pi-profile-switch`, repetition/tool guard extensions. All untested; no requirement to install. Pi compatibility plugin may reproduce native Codex features, so compare to simply using Codex before adopting. No expanded memory/model-specific plugin stack in V0.1.

## Primary reading and videos from previous discussion

- Anthropic agent design: https://claude.com/resources/articles/building-agents-when-to-fold-subagents-into-your-main-agent-loop — single-agent-first, delegation when context/tools genuinely benefit. Not a blanket ban on subagents.
- Anthropic prompting guide: https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/claude-prompting-best-practices — check current version-specific advice.
- OpenAI Cookbook: https://github.com/openai/openai-cookbook and https://developers.openai.com/api/docs/guides/model-optimization — current model guidance, not wholesale copying prompts.
- Z.ai documentation: https://docs.z.ai/ — verified model IDs, provider/effort/tool calling.
- Lauren Tan, *All Code Is Slop (Except Mine)*: https://www.youtube.com/watch?v=O_zcc6Xl12g ; https://ai.engineer/talks/O_zcc6Xl12g-all-code-is-slop-except-mine — architecture and inverse pyramid of trust, case-specific verification. Claims about number of PRs/reverts and bans are not universal results.
- ZazenCodes, *Build a Better Software Factory with Claude Code*: https://www.youtube.com/watch?v=RiaTyJ2POVo — deterministic gate and job state (verify link and source implementation).
- Matt Pocock, *Full Walkthrough: Workflow for AI Coding*: https://www.youtube.com/results?search_query=Matt+Pocock+Full+Walkthrough+Workflow+for+AI+Coding — vertical slices, deep modules, context handoff, TDD.
- AI LABS, *Anthropic Says You Don't Need Agents Anymore*: https://www.youtube.com/results?search_query=AI+LABS+Anthropic+Says+You+Don%27t+Need+Agents+Anymore — permission auditing and context isolation; secondary source, not official Anthropic research itself.
- Original user-provided video: https://www.youtube.com/watch?v=rVfUQXTSOA8 — transcript discussed seven potentially outdated practices and minimalist workflow.

NotebookLM synthesis was useful for ideas, but included overly categorical recommendations, potentially incorrect product names/paths and unverified numeric claims. No need to rewatch all videos before MVP. Do not copy its suggested 100k cutoff, 99% comment ban, 70% savings, 0% security risk, blanket weak reviewer ban, mandatory Grill Me or delete-all-specs policy. Verify primary sources for quantitative claims; actual local results matter more than benchmark marketing.

## Open investigations mapped to implementation

| Question | Stage | Evidence needed |
|---|---|---|
| Existing Nix/VM layout and shares | 0 | Local file paths, current config, installed versions |
| Throne and fail-closed network | 1 | Actual topology, failure/reboot tests |
| Scoped credentials, approval enforcement | 1–2 | GitLab ACL, phase-specific credentials, negative tests |
| Intelligent Auto Mode Pi/OpenCode | 2 | Source audit, permission matrix, failure modes |
| Orca remote multi-repo gates and model selection | 2/5 | Real task, recovery, verified execution state |
| OpenSpec local ignored mode/worktrees | 4 | Smoke test, local artifact lifecycle, no staged leaks |
| Obsidian read-only/approved sync | 3 | Limited share, no unrelated personal/corporate data |
| Session/metrics extraction for all harness | 6 | Native logs/exports, missing fields explicitly null |
| Actual model/harness advantage | 6 | Observational scorecards; no artificial reruns requirement |

The prior discussion cited external benchmark studies and corporate GLM experiences. Their exact findings and provenance are not necessary for MVP and not independently verified in this handoff. Do not use prior scores or economic claims to select production runtime without verification.
