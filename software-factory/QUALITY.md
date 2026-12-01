# Verification Engineering и QA

## Разделять четыре уровня

| Стадия | Вопрос | Исполнитель |
|---|---|---|
| Developer testing | Работает ли реализация и её локальные сценарии? | Implementer |
| Deterministic gate | Проходят ли обязательные воспроизводимые проверки? | Скрипт/CI |
| Independent review | Соответствуют ли diff, архитектура и безопасность требованиям? | Fresh-context reviewer |
| Functional QA | Работает ли реальный продукт и интеграция для пользователя? | Агент/QA, при необходимости человек |

Зелёный unit suite не доказывает правильное понимание задачи. До реализации подготовить наблюдаемые критерии приёмки. Для сложной задачи независимый verifier может подготовить сценарии из утверждённой спецификации, не опираясь на реализацию. Для обычной задачи отдельный агент необязателен. Проверка относительно исходных требований и старого поведения обязательна по применимости.

## Единый интерфейс проверок

Использовать существующие `bin/setup`, `bin/check`, CI targets. Если их нет, согласовать общий `bin/check` в Git либо создать локальный `.factory/bin/check` без изменения tracked files. Не подменять проектные скрипты универсальным набором инструментов. Пример только для проекта с уже имеющимися соответствующими зависимостями:

```bash
#!/usr/bin/env bash
set -euo pipefail
bundle exec rubocop
bundle exec rspec
bundle exec brakeman --no-pager
```

Реальные команды определить onboarding. Для Go/React/Android другие toolchains. Различать быстрые проверки разработчика и полный обязательный gate; долгие suite можно запускать по этапам, но финальный accepted diff должен иметь необходимое evidence. Тесты должны быть детерминированы насколько возможно, ошибки информативны и содержат путь/причину/способ правильного исправления. Не скрывать failures, skipped checks, timeouts, flaky tests. Изменения tests/gate/CI не должны обходить проверки: согласование, review, protected CI/branch policies. Повторно проверять итоговый diff после fixes.

## Code review

Передавать reviewer approved spec, constraints, base/head Git refs, diff, tests/QA evidence, а не все рассуждения implementer. Проверять correctness, security, regression, архитектуру, compatibility, maintainability и scope. Не требовать косметических переделок, уже проверяемых линтером. Severity + конкретный file/line + воспроизводимый сценарий/evidence + предлагаемая correction; отметить uncertainty. Координатор проверяет обоснованность blocking findings и исключает повторяющиеся ложные замечания. По умолчанию сильный GPT/Claude для сложного ревью, но не фиксировать универсальное правило превосходства над implementer; наблюдать реальную точность. Бюджет до 3 раундов — стартовая политика, затем эскалация.

Thermonuclear review и Pstack — кандидаты, не обязательные установки; можно заимствовать полезные принципы. Deep Modules: простой интерфейс и достаточная внутренняя связность; избегать shallow wrappers и спекулятивной сложности, но не вводить универсальные 1000 строк, ban 99% comments или запрет useEffect/timers.

## QA plan до реализации

Каждый acceptance criterion связан с наблюдаемым сценарием и способом проверки. Выбирать типы тестов по изменению, а не запускать всё подряд.

| Тип | Когда и как |
|---|---|
| Unit | Изменение локальной логики; RSpec/Vitest/Go test и существующие framework |
| Integration | Реальные test services, PostgreSQL/Redis/Valkey, контейнеры, API dependencies |
| API | Запросы/ответы, HTTP status, schema, auth, invalid inputs, error paths, idempotency |
| Contract | OpenAPI/существующие consumer/provider tests, old/new client versions |
| UI | Playwright CLI, navigation, interaction, layout, console/network failures, screenshots |
| UX | Полный пользовательский сценарий, loading/errors/empty states, accessibility по scope; важные визуальные решения подтверждает человек |
| E2E | Минимальный happy path + критические negative/regression scenarios |
| Security | Auth, OAuth/OIDC/PKCE, tenant boundaries, credential handling, negative cases; Brakeman/Semgrep если уже используются |
| Compatibility | Старые SDK, API consumers, migrations/feature flags, промежуточные версии |
| Performance | При риске регрессии измерить относительно baseline; существующий load tooling |
| Cross-repo | Собрать изменённые компоненты вместе, использовать локальные артефакты и isolated test services |

Playwright CLI — основной browser tool в MVP, не MCP по умолчанию. Проверить install/headless в NixOS и доступ к test services. Для API использовать curl/существующие clients/request specs. Не тестировать production и не отправлять реальные данные. Feature Map/CDP, Bombadil, property-based/mutation/fuzzing и formal verification — отложенные расширения.

## Multi-repo QA

До тестирования зафиксировать refs/версии каждого компонента, dependency overrides, test data, environment, startup order, readiness. Изолировать порты, volumes, databases и container names от других задач. Проверять интеграции с фактически изменёнными версиями, а не случайно подтянутыми старыми registry packages. Не публиковать реальные release ради QA. При невозможности собрать часть системы явно обозначить NOT TESTED и blocker. Не считать зелёный per-repo CI подтверждением совместимости всей системы.

## QA Report (минимальный шаблон)

```markdown
# QA report — TASK-ID

## Scope and versions
- Approved spec/change:
- Repositories and exact refs:
- Test environment:

## Acceptance criteria
| ID | Scenario | Result | Evidence |
|---|---|---|---|
| AC-1 | ... | PASS/FAIL/NOT TESTED | command/log/screenshot |

## Deterministic checks
- Command, repo, exit status, relevant output.

## Functional verification
- API: requests/responses (sanitized), negative cases.
- UI/UX: actions, screenshots, observed behavior.
- E2E/integration: exact component versions and scenario.
- Regression/compatibility/security: as applicable.

## Findings and limitations
- Blocking / non-blocking / not tested; reason and impact.

## Verdict
- READY / BLOCKED / ACCEPTANCE REQUIRED.
```

Evidence paths local and redacted. Do not invent logs/screenshots or mark unexecuted tests passed. Human acceptance of residual limitations explicit; mandatory hard gates cannot silently be waived.

## Human walkthrough

Use Orca visual diff / community Walkthrough plugin if verified and compatible. Fallback: structured Markdown + diff + evidence and optional live browser demo. Show: what changed, why, contract changes, alternatives/trade-offs, test results and limitations, learning opportunities, MR scope/order. Not a second exhaustive file-by-file summary. User can ask follow-ups, edit requirements, request fixes. Commit/push/MR approval must correspond to final reviewed diff, not initial implementation plan.
