# Project Onboarding — Personal Software Factory

Подготовь существующий проект или группу связанных репозиториев к работе с моей Software Factory. Используй HANDOFF, REQUIREMENTS, WORKFLOWS, PROJECT_ONBOARDING, SECURITY и QUALITY. Первый этап — read-only. Не изменяй tracked или untracked files до согласования, не устанавливай зависимости, не выполняй delivery operations.

## Discovery

Определи назначение и домен проекта, связанные репозитории и версии зависимостей, архитектуру/модули/API/SDK contracts, языки и runtime, команды setup/build/test, контейнеры, тестовые данные, внешние сервисы, CI/lint/security checks, Git workflow и существующие instructions/specs. Выясни необходимые credentials и сеть, не читая и не выводя значения секретов. Учитывай корпоративную политику передачи кода внешним моделям.

## Readiness

Оцени воспроизводимость setup, информативность ошибок, architecture boundaries, достаточность тестов, независимый API/UI/E2E QA, worktree isolation, cross-repository verification, compatibility и потенциальные risks. Не предлагай массовый рефакторинг ради AI. Повторяющиеся проблемы решать через API/architecture/checks прежде дополнительной prose, где уместно.

## Local integration

По умолчанию личные инструкции, OpenSpec, checkpoints и QA artifacts находятся **внутри repo и не коммитятся**. Предложи `.factory/project.yaml`, локальные instructions и `.factory/bin/check` при отсутствии согласованного shared скрипта, OpenSpec и task checkpoints. Используй `.git/info/exclude` только для untracked paths, предварительно проверь tracked files и фактический git dir. Не редактируй общий `.gitignore`, AGENTS.md/CLAUDE.md/CI без согласования. Shared Mode — только для отдельно утверждённых командных файлов. Проверь provision local files в новые worktrees и сохранность после cleanup.

## Workflow and QA

Предложи минимальную конфигурацию Quick Fix, Feature и Multi-repo, manifest и dependency graph, primary repo для общей спецификации, per-repo tasks, vertical slices, verification commands, QA plan, permission profile и approval gates. Не добавляй все инструменты из research backlog. Уточни, какие artifacts можно хранить в Git, если это не очевидно. Учти learning opportunities и разрешённую проектную knowledge область.

## Результат

Подготовь onboarding report: карта репозиториев, подтверждённые команды, риски, предполагаемый шаблон и размещение файлов, локальные exclusions, список минимальных изменений, smoke tests и неизвестные вопросы. Отдельно покажи planned diff и границы работы. После согласования создай конфигурацию и проверь read/load instructions, ignored paths, worktree provisioning, setup, checks, локальный API/UI и cross-repo smoke test. Не публикуй ничего в Git без отдельного согласия.
