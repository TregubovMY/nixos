# Workflow Engineering

## Общий подход

Workflows — переносимые skills/Markdown и минимальные артефакты. Сначала использовать Orca Runs/Tasks/Dispatches/Gates, где фактически доступны, без написания полноценного движка. Координатор выбирает workflow и режим выполнения, человек согласует существенные требования и план. Один исполнитель по умолчанию; отдельные агенты для независимого исследования, разгрузки контекста, независимых параллельных задач, конфликтующих инструментов или свежего ревью/QA. Не передавать каждую последовательную микрозадачу новому агенту.

## Intake / Execution Contract

Перед началом существенной реализации сформировать краткий контракт. Он может быть частью OpenSpec, а не новым обязательным файлом:

```yaml
id: ISSUE-123
workflow: multi-repo
risk: medium
learning_mode: collaborative
scope: [service-a, service-b]
non_goals: []
acceptance_criteria: [reference-to-approved-spec]
repository_graph: []
verification: [per-repo checks, integration, API]
review: independent
human_gates: [plan, material-scope-change, delivery]
retry_budget: {implementation: 2, review_rounds: 3, verification_failures: 3}
delivery: {commit: ask, push: ask, mr: ask, merge: disabled, release: disabled}
```

Это формат-пример, не готовая конфигурация Orca; не создавать отдельный parser без необходимости. Указать evidence/unknowns, требуемые роли/инструменты, какие шаги опциональны, deliverables, порядок интеграции. Режим review/walkthrough может согласовываться в начале, обязательные gates не отменяются самовольно. Тестовые критерии должны описывать наблюдаемое поведение. Риск оценивать до реализации и по фактическому diff после неё.

## Quick Fix

Подходит для ограниченного изменения без существенной неопределённости. Intake → короткая оценка scope/risk → план (краткий, согласование пропорционально риску; владелец выбрал согласование плана) → реализация → обязательные проверки → целевой QA → ревью/приёмка по согласованному уровню → delivery approval → commit/push/MR → краткая retrospective при наличии уроков. OpenSpec/Grill Me не обязательны для каждого typo. Если scope растёт, эскалировать в Feature/Critical.

## Feature

1. **Intake & Research:** изучить проект, issue, контракты, текущие ограничения; выбрать workflow.
2. **Risk & Grill Me:** интервью вопрос за вопросом только при существенной неопределённости, фиксировать решения и словарь.
3. **OpenSpec:** согласовать требования, non-goals, сценарии приёмки, изменения контрактов и rollback considerations. Использовать существующие OpenSpec артефакты.
4. **Plan & QA Plan:** стратегия реализации, вертикальные срезы, тестирование по риску, необходимость свежих review/QA сессий, модели, deliverables, learning opportunity. Не создавать сложный DAG для простой задачи.
5. **Human Approval:** владелец утверждает требования/план. Материальные изменения scope, критических контрактов, безопасности или acceptance criteria требуют повторного согласования.
6. **Implementation:** автономная реализация в worktree, developer tests/TDD по уместности. Координатор решает вопросы в пределах контракта, эскалирует действительно неизвестные. Не делать push и не запускать release.
7. **Deterministic Gate:** run setup/check/test/lint/build/security согласно проекту. Non-zero, timeout, missing mandatory test или изменение gate без согласия не являются pass.
8. **Independent Code Review:** свежий контекст, требования + diff + evidence, подтверждённые блокирующие замечания; не повторять механически линтер.
9. **Functional QA:** проверить реальное API/UI/UX/E2E/integration/compatibility и др. согласно QA-плану; зафиксировать PASS/FAIL/NOT TESTED и ограничения. При необходимости QA независимо от исполнителя.
10. **Human Walkthrough / acceptance:** показать изменения, значимые решения, доказательства, риски, возможные learning points. Human review выполняется согласно согласованному процессу и риску.
11. **Delivery Approval:** показать конкретный staged/unstaged diff, refs, предполагаемые commit/MR, QA и неустранённые ограничения; явное согласие на commit/push/MR.
12. **Delivery:** commit, push только согласованных feature branches, MR в GitLab, наблюдение за CI; при CI failure не считать задачу готовой. Исправление меняет согласованный diff — запросить новое разрешение доставки при необходимости. Merge/release/deploy не автоматизировать.
13. **Retrospective & Learning:** короткие наблюдения, scorecard, предложения по улучшению и заметкам Obsidian; не изменять глобальные policies автоматически.

## Multi-repo (обязательно в V0.1)

Не просто запуск N агентов в N репозиториях. Единая продуктовая задача, единый согласованный контракт, per-repo изменения и системная приёмка.

### Планирование

- Собрать карту репозиториев, remotes, текущие refs, языки, API/SDK/shared gems/images и совместимость. Выявить фактические version constraints, publish order, тестовые зависимости.
- Общая спецификация change в выбранном primary repo локально; дочерние specs/tasks в затронутых репозиториях при необходимости, связанные ID/ссылками. Не дублировать все требования.
- Разбить по вертикальным срезам, например минимальный end-to-end success flow, затем ошибки, затем расширения; не строго по слоям базы/API/UI, если это лишает ранней обратной связи.
- Согласовать общие контракты до параллельной реализации. Разные worker worktrees/branches, уникальные task IDs, порты/БД/compose project names, volumes и test credentials. Не редактировать одну область одновременно.
- Если B зависит от A, выбрать локальное связывание версий (path dependency, локальный package/image, test registry) по реальным инструментам проекта; не публиковать реальные release только ради теста.
- Подготовить порядок MR и совместимость промежуточного состояния: backward-compatible changes, feature flags, transition strategy; отметить зависимые MR и blockers в GitLab.

### Выполнение и приёмка

Координатор ведёт repo graph, даёт исполнителям минимальные scoped contracts, принимает результаты с Git refs, командами и доказательствами. Независимые задачи можно запускать параллельно; зависимые — после готовности контракта/артефакта. У каждого repo свой check/review. Затем cross-repo QA поднимает изменённые компоненты вместе, подтверждает совместимость старых клиентов/версий где нужно, и проверяет end-to-end acceptance. Только после общей приёмки — согласованная доставка по repo. План порядка release нужен, но фактические merge/release не автоматизируются в V0.1.

Пример статуса: Gateway готов; SDK ждёт согласованного контракта; клиент ждёт локального SDK; общий QA blocked. Не объявлять весь feature complete при зелёном CI только Gateway.

## State & checkpoints

OpenSpec — требования/актуальные specs; GitLab — issue, MR, CI и фактическое внешнее состояние; `.factory/tasks/<id>/` — локальные execution checkpoints, QA evidence, handoff и ссылки. Orca может хранить оперативный DAG. Не делать конкурирующие копии одного состояния; ссылки на источники истины и reconciliation при resume. Закрытие session не означает completion.

Концептуальные состояния:

```text
DISCOVERY → SPECIFICATION → AWAITING_PLAN_APPROVAL → READY
→ IMPLEMENTING → VERIFYING → REVIEWING → QA
→ AWAITING_ACCEPTANCE/DELIVERY_APPROVAL → DELIVERING → COMPLETED
```

Из активного состояния возможны PAUSED/BLOCKED/FAILED. Из failed checks/review/QA — обратно в IMPLEMENTING с ограничением attempts. Изменение scope — обратно к SPECIFICATION/approval. Для V0.1 COMPLETED означает согласованное изменение опубликовано в MR и обязательные доступные CI проверки завершены; не означает merged/released. Если CI pending или требуемый QA не выполнен, не ставить COMPLETED. При отсутствии технического state engine считать checkpoint записью, а не гарантированным gate; реальные защиты CI/permissions должны работать независимо. Если Orca не может обеспечить нужные автоматические переходы, документировать gap и согласовать минимальный скрипт/другое готовое решение.

Checkpoint содержит task ID, approved spec/version, текущую фазу, refs/worktrees, решения, pending gates, выполненные команды и результаты, known failures, blockers, next action, ссылки на artifacts и идентификаторы сессий. Не хранить секреты. На resume сначала сверить Git status/refs и GitLab CI, затем продолжать. Fresh context handoff не обязан переносить все сообщения. Не сбрасывать сессии по универсальному 100k лимиту; выбирать native compaction или fresh context по задаче.

## Retry / escalation

Стартовые значения для обсуждения: 2 реализации/попытки без прогресса, до 3 раундов LLM review, до 3 повторных failed verification. Это бюджеты, а не обязательное количество попыток. Координатор отслеживает одинаковые ошибки и отсутствие прогресса; эскалирует раньше при высоком риске. После исчерпания — анализ причины, новый подход/модель, уточнение требования, частичный rollback либо вопрос человеку. Не обнулять счётчики сменой worker. Не принимать ложные замечания без evidence и не ослаблять проверку ради завершения.

## Риск и автономность

Low: документация, ограниченный локальный fix без contract/security/data impact. Medium: обычные feature/refactor/dependencies. High: auth/OAuth, tenant isolation, public API, миграции, секреты, CI/security, multi-repo compatibility/release ordering. Риск — рекомендация, не автоматический источник полномочий. High требует усиленного независимого тестирования/ревью и человеческой приёмки. Повторно оценить по diff.

Владелец выбрал supervised plan + autonomous implementation. Learning mode отдельно: Delivery / Collaborative / Learning (см. KNOWLEDGE_AND_IMPROVEMENT.md). Нельзя самостоятельно отменять human delivery gate даже для low-risk.
