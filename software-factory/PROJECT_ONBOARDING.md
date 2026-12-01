# Project Onboarding и Local Mode

## Основное решение владельца

Личные файлы находятся **внутри рабочего репозитория, но не коммитятся**. Не переносить по умолчанию OpenSpec и task state во внешний workspace. Это последнее уточнение отменяет прежнее требование обязательного External Mode.

| Mode | Содержимое | Git |
|---|---|---|
| Local (default) | Личные инструкции, OpenSpec, checkpoints, QA, локальные wrappers | Локальные untracked files, исключены из Git |
| Shared (optional) | Только согласованные командные specs, AGENTS.md, bin/check, CI и прочие файлы | Обычные tracked files после approval |

Общие skills и personal profile не копируются целиком в каждый репозиторий. Они доступны из toolkit/engineering vault через согласованные механизмы выбранного harness.

## Минимальный шаблон

```text
repo/
├── .factory/
│   ├── project.yaml
│   ├── instructions.md             # при необходимости, локальные дополнения
│   ├── bin/check                   # если общий bin/check не согласован в Git
│   └── tasks/<task-id>/
│       ├── checkpoint.md
│       ├── qa.md
│       ├── handoff.md
│       └── evidence/
├── openspec/
│   ├── specs/
│   └── changes/
├── AGENTS.md                      # только если отсутствует tracked version
└── CLAUDE.local.md                 # если поддерживается локально
```

Это пример минимального состава, не обязательство создавать каждый файл. Уважать структуру и существующие инструкции проекта. Не писать в tracked AGENTS.md/CLAUDE.md без согласования. Проверить порядок загрузки инструкций каждым harness, конфликтующие правила и локальные overrides; если нет нативного локального механизма, использовать явно передаваемые инструкции (например, documented append prompt/import) вместо изменения tracked files. Не считать все harness автоматически читающими одинаковые файлы.

## Защита от случайного коммита

1. Определить фактический git dir через `git rev-parse --git-path info/exclude` (не предполагать `.git/` директорией в linked worktree).
2. Проверить `git ls-files` для каждого предлагаемого локального файла. Ignore не влияет на уже tracked-файлы. Если есть tracked OpenSpec/AGENTS.md, не пытаться скрывать изменения; использовать совместимое локальное дополнение или согласовать Shared Mode.
3. Добавить точные локальные patterns в `info/exclude`, не менять общий `.gitignore` без согласия. Сохранить существующие строки и сделать idempotent изменения.

```gitignore
/.factory/
/openspec/
/AGENTS.md
/CLAUDE.local.md
```

Это пример только для **untracked** артефактов. Не добавлять игнорирование существующих командных файлов по привычке. Проверить `git check-ignore -v` и `git status --ignored`; при commit проверять `git diff --cached --name-only` и сам diff. Не использовать `git add -f`, `git add -A` без проверки scope. Исключения не являются security boundary и не заменяют отсутствие секретов в артефактах.

### Worktrees

Linked worktrees не содержат автоматически локальные ignored files основного checkout. Проверить фактическое размещение `info/exclude` (обычно common git dir) и поведение выбранной версии Git/Orca. При создании нового worktree явно provision нужные локальные файлы из утверждённого шаблона/primary task workspace. Не копировать всё `.factory` и raw history в каждого worker; только scoped instructions/spec/checkpoint, необходимые для работы. Использовать безопасные ссылки/копии по согласованному дизайну, проверить path resolution внутри VM и write ownership. Избегать одновременной записи одного checkpoint разными агентами. После завершения task сохранить итоговые артефакты в выбранном primary repo до удаления worktree; не терять незакоммиченные local specs при cleanup. Backups — только в разрешённую область.

## Project manifest

Предлагаемый человекочитаемый формат; не отдельный DSL и не готовая конфигурация Orca.

```yaml
name: example-platform
integration_mode: local
primary_repo: gateway
repositories:
  gateway:
    path: /path/to/gateway
    role: backend
  integration:
    path: /path/to/integration
    role: integration-service
relations:
  - from: gateway
    to: integration
    contract: API
    verification: integration-suite
setup:
  gateway: existing-project-setup-command
verification:
  gateway: .factory/bin/check
  integration: existing-project-test-command
qa:
  api: true
  ui: conditional
  cross_repo: true
delivery:
  provider: gitlab
  approval_required: [commit, push, mr]
  merge_release_automation: false
knowledge:
  project_note: Projects/Example
```

Не хранить реальные tokens, passwords или секретные URL query strings. Пути проверить на машине; для multi-machine portability использовать относительные пути или mapping. Указать внешние сервисы, тестовые данные, портовые зависимости, container names и порядок проверок в связанной документации.

## Порядок onboarding

1. **Discover** read-only: карта репозиториев и связей, команды, архитектура, runtime, тесты, CI, инструкции, доступы без чтения secret values.
2. **Interview**: уточнить неизвестное, действительные бизнес-контракты, git scope, допустимость отправки кода внешним LLM. Не повторять известные вопросы.
3. **Assess**: Codebase Readiness Audit (reproducible setup, diagnostics, architecture boundaries, checks, test coverage, existing debt, worktree isolation).
4. **Propose**: минимальный шаблон, Local Mode, актуальные specs, проверяемые задачи; Shared files только с согласия. Показать план и diff.
5. **Approve & initialize**: создать локальные артефакты, применить info/exclude, выбрать skills, настроить контекст/QA, не менять код проекта без согласия.
6. **Smoke test**: запустить согласованный setup/check, проверить ignored/untracked файлы, worktree provisioning, чтение инструкций каждым harness, тестовую сеть и зависимости.
7. **Register**: добавить ссылки в локальный индекс проектов; указать primary repo, related repos, next action, blockers, versions. Не дублировать всё содержимое.

## OpenSpec и Doc Rot

Использовать нативную структуру OpenSpec внутри repo. Актуальные `specs/` — текущее поведение, `changes/` — активные изменения, archive — исторические. Не загружать архив в каждый prompt, не удалять историю автоматически. Проверить текущую версию команд init/change/apply/archive, способы установки и custom config. Локальный OpenSpec сохраняет private specs без Git, но требует backup и аккуратного lifecycle. Если проект уже использует shared OpenSpec, не ломать его; личные execution artifacts оставлять в `.factory/`.

## Критерий готовности

Агент может из Orca начать task в выбранной группе репозиториев, получить локальные инструкции и specs, выполнить безопасный setup, создать worktree с необходимым контекстом, запустить checks и cross-repo QA. В Git status/staged diff отсутствуют личные файлы. Существующие tracked инструкции и CI не изменены без согласования. После закрытия worktree состояние задачи не теряется.
