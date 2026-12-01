# План реализации V0.1

Все пункты ниже — план, а не утверждение, что изменения уже внесены. Сначала аудит текущих локальных Nix-репозиториев и VM. Владелец выберет первый multi-repo проект позже. Работать короткими вертикальными срезами: не ждать идеальной инфраструктуры всех будущих расширений, но не обходить security prerequisites.

## Этап 0. Read-only аудит текущего окружения

- [ ] Найти существующие репозитории NixOS/VM; проверить Git status, структуру, flake inputs/modules, версии, документацию и текущие ограничения.
- [ ] Определить фактический hypervisor/MicroVM, storage, guest user, persistent data, shared Nix store/mise cache, SSH, доступы.
- [ ] Изучить Podman, контейнерную сеть, Throne/proxy, firewall/routing/DNS/IPv6; не менять сетевую конфигурацию при аудите.
- [ ] Определить установленный runtime/harness и текущие configs без вывода credential values.
- [ ] Сопоставить с требованиями INF/RT, определить reuse/change/remove, зависимости, риски и вопросы.

**Deliverable:** отчёт с файлами/путями и подтверждёнными фактами, минимальный diff plan следующего этапа, smoke tests, rollback и блокеры. Ничего не менять до согласования. Начать с `prompts/infrastructure-audit.md`.

## Этап 1. Безопасный инфраструктурный фундамент

- [ ] Доработать существующий Nix flake/modules, guest runtime, persistent storage, read-only host shares; не создавать дубли VM.
- [ ] Настроить mise внутри guest и rootless Podman (Compose/Testcontainers по необходимости).
- [ ] Подготовить CLI Git/glab/rg/jq/curl и Playwright CLI + браузер.
- [ ] Реализовать внешний fail-closed boundary, корпоративные allowlists, согласованный upstream; исключить alternate direct egress.
- [ ] Bitwarden Password Manager на доверенной стороне; scoped tokens и отдельные delivery credentials; отсутствие host secrets/production.
- [ ] Протестировать сеть/VM/container, в том числе proxy/TUN failure, reboot, DNS/IPv6/UDP и recovery.

**Gate:** воспроизводимый boot, SSH, локальный тестовый сервис, registry pull, test browser, доступ к разрешённым LLM/GitLab; внешние обходы и host vault недоступны. Security smoke test evidence. До успешного сетевого теста не подключать рабочий аккаунт/секреты или конфиденциальный код к автономной VM.

## Этап 2. Orca и agent runtimes

- [ ] Настроить Orca к VM, проверить SSH/remote server, session restore, worktrees, task/dispatch/gates и worker launch с нужной моделью.
- [ ] Установить/проверить Pi, OpenCode, Codex и Claude Code, pin версии, нативная авторизация и условия провайдеров.
- [ ] Настроить Claude Code Auto Mode, allow/ask/deny; проверить /doctor prompt-audit, /skill-doctor, /fewer-permission-prompts.
- [ ] Изучить код кандидатов intelligent permission gate для Pi/OpenCode. Выбрать минимальный надёжный вариант или явно задокументировать blocker/fallback. Не ставить несколько перекрывающихся классификаторов.
- [ ] Проверить native Codex approvals/sandbox; не путать auto-approval с классификацией.
- [ ] Проверить матрицу permissions в disposable workspace, включая classifier failure, mandatory approval, chained commands и произвольный код.
- [ ] Настроить начальный model/runtime selection; пассивное сравнение Pi/OpenCode и GPT Codex/universal на реальных задачах, не обязательный искусственный benchmark.

**Gate:** обычные действия работают без постоянного ручного подтверждения, hard policies защищены независимо от агента; можно запустить все необходимые runtimes из Orca и продолжить задачу после сбоя. Если интеллектуальная классификация не подтверждена, не выдавать небезопасный bypass за Auto Mode; согласовать временный режим с владельцем.

## Этап 3. Agent Toolkit и Obsidian

- [ ] Подготовить второй системный repo `agent-toolkit` с коротким README, skills lockfile, policies, templates, workflows и research backlog.
- [ ] Проверить Vercel Skills CLI/lockfile и выбранные Matt Pocock Skills; установить только совместимые и недублирующие функции.
- [ ] Подготовить компактные общие instructions и runtime-specific конфигурации, не копировать всё в system prompt.
- [ ] Подготовить engineering vault в Obsidian, подтвердить USER/PREFERENCES/EXPERTISE/LEARNING_GOALS, ограничить mount/sync из VM.
- [ ] Встроить минимальные learning opportunity и knowledge-update предложения в workflow.
- [ ] Установить процесс Prompt Audit / Skill Doctor с review изменений и безопасным fallback в других harness.

**Gate:** skills воспроизводимо устанавливаются из согласованной версии; проектные/личные инструкции загружаются без конфликтов; агент читает только разрешённую часть vault и предлагает обновление без самовольной записи в основной профиль.

## Этап 4. Onboarding multi-repo проекта (Local Mode)

- [ ] Согласовать минимальный template и manifest; подготовить skill по `prompts/project-onboarding.md`.
- [ ] После выбора реальных репозиториев — read-only discovery, dependency graph, codebase readiness, setup/CI/QA commands.
- [ ] Разместить `.factory/` и OpenSpec внутри repo, исключить untracked files локально, не менять tracked instructions без согласования.
- [ ] Проверить provision в linked worktrees, локальные check wrappers, backup и восстановление незакоммиченных artifacts.
- [ ] Подтвердить OpenSpec commands и local lifecycle; общий change и per-repo tasks, refs, contracts.
- [ ] Поднять тестовые окружения и проверить cross-repo integration с изменёнными версиями; изоляция портов, DB, volumes.

**Gate:** реальная группа репозиториев подключается без обязательного коммита личной конфигурации; корректный context в каждом harness/worktree, проверки и test environment воспроизводимы.

## Этап 5. Первый сквозной workflow

- [ ] Quick Fix, Feature и Multi-repo в переносимых skills/Markdown; Orca orchestration, если поддерживается.
- [ ] Intake, risk classification, Grill Me по необходимости, OpenSpec и acceptance criteria, plan+QA plan, human approval.
- [ ] Tracer Bullets и repo dependency graph, динамические исполнители, scoped task contracts, escalation, learning choices.
- [ ] Checkpoints и handoffs, восстановление из OpenSpec/GitLab/Git, retry budgets.
- [ ] Реализация → deterministic gate → independent review → functional QA (API, UI/UX, E2E, integration, regression по применимости) → cross-repo QA → walkthrough.
- [ ] Human approval финального diff; controlled commit/push/MR, CI status; никаких автоматических merge/release/deploy.
- [ ] Проверить, что mandatory checks/approval нельзя обойти простым редактированием status file или решением classifier.

**Gate:** выполнена настоящая multi-repo задача, есть QA evidence и согласованные MRs; состояние восстанавливается после закрытия/restart сессии. Если Orca не покрывает обязательную оркестрацию, описать gap и предложить минимальное решение; не подключать Sandcastle автоматически.

## Этап 6. Experience-driven improvement

- [ ] Минимальный Task Scorecard и retrospective после существенных задач.
- [ ] Пассивно сравнивать runtime по сопоставимым категориям/риску, учитывать эскалации, human time и реальные costs/quotas (если доступны).
- [ ] Собирать повторяющиеся проблемы, предлагать улучшения codebase/checks/policies/skills/harness; не менять global policies без approval.
- [ ] Обновления Obsidian и learning backlog с подтверждением владельца.
- [ ] Периодический review после ~5–10 задач; audit инструкций, удаление неиспользуемого только после проверки.

**Gate:** наблюдения из реальных задач превращаются в проверяемые предложения, а не в автоматическое наращивание промптов. Не утверждать статистическое превосходство по несопоставимым задачам.

## Итоговая проверка V0.1

Один реальный multi-repo feature проходит путь: подключение проекта → intake → согласование OpenSpec/плана → автономная реализация без ручной проверки каждого Bash → deterministic checks → independent review → API/UI/integration QA по scope → human walkthrough → согласованный commit/push/MR и CI → retrospective/learning updates. Работу можно восстановить по артефактам после restart. Проверки сетевой изоляции и полномочий имеют отдельное evidence. Непроверенные mandatory steps остаются blocker, а не скрываются в статусе complete.

## Порядок приоритизации

Инфраструктурная безопасность — обязательная предпосылка. После её проверки как можно раньше собрать работающий вертикальный срез (один task, минимальный toolkit, один проверенный runtime, две связанные codebases). Остальные согласованные runtime, skills и функции расширять итеративно в рамках V0.1. Не путать временный slice с сокращением согласованного MVP. Первый конкретный проект ещё не выбран. См. BACKLOG.md для того, что намеренно не входит в V0.1.
