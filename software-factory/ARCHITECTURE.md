# Архитектура Personal Software Factory

## Слои и границы

```mermaid
flowchart TD
  U[Developer] <--> W[Orca workspace]
  U <--> K[Obsidian engineering vault]
  W <--> F[Portable workflows and coordinator]
  F --> R[Pi / OpenCode / Codex / Claude Code]
  R --> P[Project worktrees and local artifacts]
  P --> Q[Checks / review / functional QA]
  Q --> G[Human delivery approval]
  G --> M[GitLab MR / CI]
  Q --> I[Retrospective and scorecards]
  I --> K
  I --> T[Agent toolkit proposals]
  V[NixOS MicroVM / Podman / network boundary] --- R
  V --- P
```

### Ответственность

| Слой | Задачи | Не должен владеть единолично |
|---|---|---|
| Orca | UI, SSH/remote runtime, терминалы, worktrees, сессии, делегирование, walkthrough | Единственной копией спецификаций, знаний и политик |
| Software Factory | Intake, план, выбор workflow, граф зависимостей, согласования, переходы и восстановление | Реализацией каждого harness, сетевой безопасности |
| Coding harness | Model API, native auth, tool calls, compaction, permission mechanisms | Бизнес-процессом целиком |
| Agent Toolkit | Общие skills, policies, шаблоны, profiles, research | Секретами, исходниками проектов |
| Рабочие проекты | Код, тесты, существующий CI, локальные specs/checkpoints | Глобальным профилем владельца |
| Obsidian | Отобранные профессиональные знания, опыт и предложения обучения | Raw sessions, credentials, полным состоянием workflow |
| Infrastructure | VM, runtime, сеть, доступы, изоляция | Принятием продуктовых решений |

## Организация файлов

Логический пример; реальные пути определяются аудитом, не создавать дубли существующих репозиториев:

```text
workspace/
├── agent-environment/              # Git: существующий Nix setup или его выделенный модуль
├── agent-toolkit/                  # Git: личные/командные workflows без секретов
│   ├── skills/
│   ├── workflows/
│   ├── policies/
│   ├── templates/project/
│   ├── harnesses/
│   ├── models/                     # только подтверждённые настройки при необходимости
│   └── research/
├── factory-data/                   # локальные агрегаты, индекс проектов, metrics, backup
├── engineering-vault/              # Obsidian: отдельная разрешённая область
└── repositories/
    ├── service-a/
    │   ├── .factory/               # local untracked
    │   ├── openspec/                # local untracked либо уже shared
    │   ├── AGENTS.md               # local, если нет tracked версии
    │   └── CLAUDE.local.md          # если поддерживается выбранной версией
    └── service-b/
```

Имена `agent-environment` и `agent-toolkit` логические, согласованы два системных репозитория, но не требуется мигрировать существующие репозитории ради имени. Не заводить отдельный сервис или БД для `factory-data` на старте. Индекс указывает на проектные артефакты, а не дублирует их содержимое. Backups хранить только в разрешённой среде. Не синхронизировать корпоративные данные в личное облако по умолчанию.

## Инфраструктурный дизайн

- Сохранить существующую NixOS VM/MicroVM и проверить hypervisor, rootfs, storage, UEFI/boot, virtiofs/shares, nix store. Общее декларативное окружение в flake/module; не устанавливать параллельную VM без необходимости.
- Личный профиль может переиспользовать хостовый `/nix/store` read-only, если это безопасно и уже работает. Проверить, какие host paths доступны агенту. Portable self-contained образ для коллег — backlog; не делать обязательным хост NixOS для будущего portable профиля.
- mise управляет языковыми runtime внутри guest. Не предполагать, что host binaries гарантированно совместимы; аудит текущего shared cache, ABI и зависимостей. nix-ld/FHS — только если реально нужно.
- Rootless Podman и Compose/Testcontainers совместимость по проектам; собственный socket внутри guest, не хостовый Docker/Podman socket. Ограничения сети контейнеров наследуют внешний boundary.
- SSH/remote Orca server или поддерживаемая схема подключения — выбрать после проверки документации и установленной версии. UI на хосте, исполняемые агенты внутри guest. Не открывать API daemon в публичную сеть.
- Playwright CLI + браузер в guest, headless прежде GUI, screenshots в local QA artifacts; доступ к dev/test приложению, не production.
- Bitwarden Password Manager на доверенной стороне; scoped GitLab Project/Group access token или доступный эквивалент и read_registry deploy token. Конкретный механизм выдачи определить после аудита; не выдавать BW_SESSION или весь vault агенту.
- Сеть: гостю не предоставляется альтернативный прямой default egress. Внешний gateway/host boundary с default-deny, корпоративный GitLab/registry по согласованному allowlist, внешний LLM-трафик только через разрешённый upstream. Throne может быть upstream, но один TUN не доказывает fail-closed. Подробнее SECURITY.md.

## Runtime и модельная маршрутизация

Не строить собственный универсальный API. Использовать нативные CLI, встроенные Orca интеграции и компактный инструментальный skill при необходимости. Проверить, что per-worker запуск с конкретной моделью доступен, иначе использовать отдельные профили запуска или ручной выбор как временное решение.

| Потребность | Стартовый кандидат | Условие |
|---|---|---|
| Координатор, архитектура, сложные решения | GPT через Pi/OpenCode или Codex, Claude Code | Сильная модель, реальная доступность и квоты |
| Ограниченная реализация / тесты | GLM через выбранный универсальный harness | Чёткий контракт, хорошие checks, разрешённый провайдер |
| Критические изменения и независимое ревью | GPT / Claude Code | Выбор по результатам реальных задач, не фиксированная иерархия брендов |
| Исследование | Подходящий runtime | Read-only профиль по возможности |
| QA | Runtime с требуемыми инструментами/vision | Playwright, API clients, тестовые сервисы |

Не привязывать workflows к именам поколений моделей. Текущие интересующие модели из обсуждения: GPT-6.2 Astra/Sol, GLM-5.3/5.4 и Claude по подписке; версии, API identifiers, наличие, условия использования проверить локально. Gemini отложен. Для GPT сохранять официальный Codex как референс/резерв. Никаких неофициальных прокси для обхода подписочных ограничений.

Пример **концептуальной**, не исполняемой конфигурации выбора runtime:

```yaml
runtime_preferences:
  coordinator: [gpt-native, gpt-universal, claude-native]
  implementation: [glm-universal, gpt-universal, gpt-native]
  independent_review: [claude-native, gpt-native]
  prefer_fresh_review_context: true
  prefer_different_model_when_useful: true
```

## Принцип заменяемости

Общие workflow skills описывают задачу и инварианты. Способ запуска worktree, worker, dispatch или gate может отличаться между Orca/T3/Herdr. Не писать adapter SDK только ради потенциальной замены. Критически важное состояние фиксировать в OpenSpec/GitLab/checkpoints: согласованный scope, критерии, Git refs, тесты, решения, approvals, next action. Потеря внутренней сессии UI допустима, потеря возможности продолжить задачу — нет.

## Agent-friendly codebase

Переносить повторяющиеся проблемы на наиболее надёжный подходящий уровень: понятные API/архитектурные границы → статические проверки → runtime/acceptance tests → guidance. Не навязывать массовый рефакторинг; исправлять локально при доказанной пользе. Deep Modules (простые API, скрытая сложность), информативные ошибки линтеров, воспроизводимые setup/check и реальные контракты особенно полезны. Все изменения обязательных проверок и границ безопасности должны быть видимыми и согласованными.
