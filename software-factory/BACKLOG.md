# Backlog — consciously outside V0.1

Do not quietly promote these items into MVP. Revisit only when real evidence or owner priorities justify it.

| Item | Trigger to reconsider |
|---|---|
| T3 Code, Herdr | Orca has material usability, native harness, remote session or orchestration limitations |
| Sandcastle / other workflow engine | Orca cannot implement necessary task dependencies/gates/recovery with reasonable effort |
| Own deterministic state CLI | Existing runtime cannot validate critical transitions; first examine small script/reference implementations |
| Antigravity/Gemini | Owner needs Gemini models and has an approved access path |
| Extended model-specific Pi plugins | Measured recurring issue not covered by native tools or simple instructions |
| Full Pstack / Thermos | Selective skills proven insufficient; avoid duplication |
| Microsoft APM | Team distribution, dependency graph or lockfile requirements exceed Vercel Skills |
| External credential broker / NVIDIA OpenShell | Scoped phase credentials still cause operational burden or policy gap; prove GitLab/OCI/Bitwarden integration |
| Portable VM image for colleagues | Personal deployment works, need cross-host distribution; build self-contained NixOS image without mandatory host Nix store |
| Automated merge/release/deploy | Delivery approvals, rollback, CI and multi-repo compatibility established; owner explicitly authorizes |
| Mutation / property-based / fuzzing | Concrete gap in test quality or invariants; choose project-relevant tool (Mutant, Rantly, Schemathesis, Bombadil) |
| Feature Map/CDP custom driver | Real navigation/UX issue not solved by Playwright and existing semantic UI |
| TLA+/Lean | Critical state machine/algorithm warrants formal verification effort |
| Memento vs compaction controlled eval | Recurring context failures or substantial cost, test model-specific strategy |
| Reviewer Evals | Enough known defects and false positives to build meaningful holdout dataset |
| Harness² | Need controlled optimization experiments; isolated research VM, no production secrets, adapters verified |
| Formal model onboarding workflow | Frequent releases justify automation; initially use ad hoc official docs + retrospective |
| Automated self-improvement | Reliable evals, review gates, rollback and evidence; never permit automatic weakening of security |
| Expanded global/project memory | Simple Markdown/profile/checkpoints insufficient; consider CASS/session memory after privacy audit |
| RAG/vector/graph code search | Ordinary rg/find/file navigation demonstrably inadequate for large corpus |
| Permanent agent swarm / best-of-N | Specific complex task with objective verifier and measurable benefit justifies cost |

## Explicit non-goals

No custom IDE, universal harness or SDK simply for independence. No Kubernetes or Harbor merely for completeness. No unconditional command bypass, universal prompt rules from one video, or auto-approved production operations. No indiscriminate copying of personal or corporate data into Obsidian. No repeated execution of every production task just for A/B evaluation.

## Работы по инфраструктурному аудиту

Эти задачи входят в согласованный план. Обновлять статус и добавлять результат после каждого этапа проверки.

| ID | Статус | Задача и критерий завершения |
|---|---|---|
| VM-01 | Проверено | Отдельный flake активирован на demiurge. VM запустилась. SSH с закреплённым ключом, файл в home и Compose-том пережили перезапуск. Запись в выбранную папку видна на хосте. |
| VM-02 | Проверено для SOCKS5 | Штатный сетевой тест прошёл. В копии активного фильтра с недоступным SOCKS5 проверено из VM и Docker: разрешённый корпоративный HTTPS отвечает, публичный закрыт. Корпоративный маршрут проверен без VPN. |
| VM-03 | Базовая проверка пройдена | Docker запускает Alpine, разрешённый образ тянется через зеркало Harbor, запрос вне списка получает 403. Временный Compose-том пережил рестарт, Postgres и Redis отвечают. Реальный проект проверим на пилоте. |
| VM-04 | Отложено | Добавлена служба загрузки из Bitwarden Secrets Manager. Проверить с машинной учёткой проекта VM, включая запуск при отказе и ротацию GitLab-токена. |
| VM-05 | Отложено | Проверить правила GitLab, выдать токен проекта и подтвердить операции с рабочими ветками, MR и CI. Перед выдачей `api` проверить ограничения на секреты, merge, релизы и деплой, запрет запуска и повтора джоб публикации образов и запрет записи в целевой реестр из тестового CI. |
| VM-06 | Orca проверена | Orca 1.4.284 в тестовом профиле создала SSH-worktree в VM, запустила OpenCode и получила diff на хосте. После отключения и повторного подключения остались тот же терминал, процесс OpenCode и diff. Playwright прошёл локальную проверку. Kandev и dsh отсутствуют в госте как исполняемые инструменты. Очистка оставшихся настроек вступит в силу при следующем switch. |
| VM-07 | Есть базовый замер | В госте свободно 18 ГиБ на home, 30 ГиБ на Docker и 19 ГиБ на /tmp. В покое используется 0 из 7,6 ГиБ swap. Решение о размере после замера под рабочей нагрузкой. |
