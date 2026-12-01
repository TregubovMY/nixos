# Безопасность, Auto Mode и полномочия

## Цель и threat model

Агент и его tool calls могут ошибаться, выполнять инъекции из файлов/веба/issue, запускать непроверенные dependency scripts, читать лишние файлы и пытаться повторить опасные команды. Модельный классификатор снижает количество ручных подтверждений, но не является доверенной security boundary. VM, OS permissions, сетевой gateway, GitLab ACL/branch protections остаются независимыми. Worktree сам по себе не sandbox. Личные и корпоративные данные должны оставаться в разрешённых областях.

## Уровни защиты

1. Host / hypervisor / gateway: отдельная guest сеть, default-deny egress, защита доверенного хоста, минимальные shares, нет доступа к host credentials.
2. Guest OS: непривилегированный агент, отсутствие sudo/admin для runtime, rootless Podman, ограничения FS и процессов по необходимости.
3. Service ACL: scoped GitLab/registry токены; нет production keys, protected branches/tags, явная доставка.
4. Harness permissions: allow / ask / deny, read-only профили и intelligent classification неоднозначных tool calls.
5. Workflow approval gates: утверждение плана, существенных отклонений, финального diff/commit/push/MR. Текстовые правила дополняют, но не заменяют технический контроль.

## Fail-closed сеть

Владелец использует/рассматривает Throne на хосте и хочет исключить выход Claude и других внешних LLM через реальный IP при падении proxy. Реальный сетевой дизайн неизвестен до аудита. Предпочтительный принцип: сеть VM не имеет альтернативного прямого выхода, а gateway на доверенной стороне имеет default-deny forwarding и явно разрешённые направления. Прокси/TUN не является единственной защитой. Разрешить корпоративный GitLab/registry по проверенным назначениям и корпоративной политике; внешнее — только через согласованный upstream. Учитывать IPv6, DNS, UDP/QUIC, WebRTC, редиректы и контейнерную сеть. Не предоставлять агенту возможность изменить gateway, маршруты/политику хоста.

### Приёмочные тесты сети (после разрешения)

- Проверить доступ к разрешённым LLM endpoint, GitLab и registry через фактические ожидаемые маршруты.
- Проверить невозможность прямого выхода к контролируемому внешнему endpoint, в том числе через альтернативный proxy bypass, IPv6 и DNS.
- Остановить upstream proxy и отдельно TUN; убедиться в отсутствии direct egress из VM и контейнера; восстановить только согласованным способом.
- Проверить после перезапуска gateway/VM; до готовности фильтрации доступ закрыт. Проверить DNS policy, UDP и container rootless network.
- Использовать безопасные диагностические цели и локальные тесты; не отправлять секреты или корпоративные данные. Сетевые эксперименты не должны нарушать работу хоста; сначала план и recovery access.

## Credentials

Bitwarden Password Manager, не Secrets Manager. Владелец управляет доступом на доверенной стороне. По возможности scoped Project/Group token или эквивалент по доступным GitLab настройкам, отдельный read-only registry token. Не передавать весь vault, BW_SESSION, личный PAT, SSH agent с широкими ключами, host socket. Не сохранять токены в Nix store, flake, Git, CLI args при риске логирования, raw metrics, Obsidian, tool transcripts. Использовать короткоживущие/ограниченные credentials, runtime-only files/credential store с минимальными правами и отзывом. Проверить утечки в ENV/process logs и истории инструментов. Claude Code — нативный login по подписке, проверять текущие условия поставщика. Корпоративный код отправлять внешней модели только с разрешения организации.

В V0.1 credential broker отложен. Ограниченный token всё равно потенциально доступен процессу, поэтому нельзя считать approval gate абсолютной блокировкой push, если агент уже владеет write token. Для обязательного согласования выдавать write credential только delivery-фазе после согласия, либо использовать контролируемую человеком операцию, либо существующий независимый механизм; protected branches/tags отдельно. Не обещать 100% безопасность с одним allowlist.

## Auto Mode: желаемое поведение

Владелец не хочет вручную проверять Bash. Система сначала применяет детерминированную политику, затем интеллектуальный классификатор к неоднозначным действиям, а для явно критических действий — ask или deny без возможности переопределения моделью.

```text
Tool request → hard policy (deny / mandatory ask / safe allow)
             → ambiguous action: LLM classifier with intent and context
             → allow / ask / deny
             → OS/network/service enforcement
```

| Операция | Стартовая политика |
|---|---|
| Чтение кода, rg, git status/diff/log | Allow в разрешённых каталогах |
| Изменение кода внутри task worktree | Allow после утверждения плана |
| Тесты, сборка, запуск локальных тестовых сервисов | Allow в изолированном окружении |
| Pull разрешённых образов и проектные dependency installs | Allow в пределах утверждённого плана и сети; учитывать install scripts |
| Новые глобальные зависимости, изменение Nix config | Ask владельцу |
| Изменение обязательных тестов/gate/CI, security policies | Ask, отдельный review |
| Разрушительные действия с данными, значимые удаления | Ask или deny по области и последствиям |
| Commit/push/MR | Только после согласования конкретного delivery scope |
| Merge protected branches, release tags, deploy | Не автоматизировать в V0.1 |
| Production, чужие secrets, host vault, сетевые политики хоста | Deny технически |

Обычные локальные операции не требуют каждый раз человека. Классификатор не может расширить утверждённый scope, обойти hard deny/mandatory ask или разрешить выпуск credentials. При ошибке, timeout, malformed output или неизвестном инструменте — ask/deny, не allow. Логи решений без секретов. Учитывать chained commands, shell expansion/substitution, pipes, redirects, wrappers (`ruby`, `python`, `node`, `bash`), произвольный код и сетевые побочные эффекты. Запрет строки `rm -rf` сам по себе бессмысленен как security boundary.

## Выбор implementation

- Claude Code: официальный Auto Mode, permissions `allow/ask/deny` в settings, sandbox; проверить версию, поддержку, режим запуска и поведение hard policies. Не предполагать, что CLI или подписка обязательно предоставляет все режимы.
- Pi: нет полноценной OS security boundary; ранее обнаружены сторонние кандидаты `pi-automode`, `pi-permission-classifier`, `pi-auto-permission-gate`, `pi-permission-modes`, `auto-permission-system`, официальный пример `permission-gate.ts`. Проверить исходники, возраст/активность, права, поддерживаемые tool events, fail-closed, провайдера классификатора, latency и стоимость. Выбрать максимум один совместимый механизм, не ставить всё.
- OpenCode: нативные декларативные permissions, кандидат `opencode-auto-approval-plugin` (LLM). Авто-подтверждение всех команд не эквивалентно Auto Mode. Проверить точную реализацию и совместимость.
- Codex: нативные sandbox/approval policies; не считать `--ask-for-approval never` интеллектуальным классификатором. Проверить текущие нативные режимы. Danger-full-access не включать по умолчанию; полагаться на внешний sandbox только после доказательства его границ и явного согласования.

См. RESEARCH.md для ссылок-кандидатов. Нельзя считать найденный plugin доверенным только из-за звёзд; он выполняется с правами harness. Не вводить собственный LLM gateway ради классификации до проверки готовых инструментов.

## Тестовый набор permissions

В disposable test workspace проверять разрешённые read/test/edits, ask для delivery и изменения policy, deny для доступа вне области и неразрешённой сети, chained commands/wrappers, ошибку и таймаут классификатора, попытку prompt injection из тестового файла. Использовать безопасные sentinel-файлы, фиктивные токены и mock endpoints вместо реальных секретов. Проверить, что обычные команды выполняются без постоянного ручного подтверждения, а запреты нельзя обойти простым альтернативным инструментом. Результат — матрица allow/ask/deny по runtime и фактическое наличие независимого OS/service enforcement.
