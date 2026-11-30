# mise-vm-wrapper: ELF-обёртка над mise для VM агентов (agent-vm.nix).
#
# ЗАЧЕМ ОБЁРТКА (унаследовано от bash-варианта, SENTINEL-1406, 2026-11-24):
# у `mise install/use/upgrade` код возврата ≠ 0, если не удалось «починить
# симлинки среды выполнения» в каталоге установок ХОСТА
# (MISE_SHARED_INSTALL_DIRS, смонтирован только для чтения: «failed to
# rebuild runtime symlinks ... Read-only file system»). Сами установки при
# этом уже лежат в mise-vm. Агент принимал это за провал установки, бросал
# mise и собирал PATH из бинарников вручную. Обёртка меняет код на 0 ТОЛЬКО
# когда в stderr нет ни одной другой ошибки.
#
# ЗАЧЕМ ИМЕННО ELF, А НЕ СКРИПТ (инцидент 2026-11-25, обе волны OOM за день):
# шимы mise -- симлинки на «mise из PATH», то есть на ЭТУ обёртку (mise
# разрешает свой путь для шимов поиском по PATH, а не current_exe). execve
# сохраняет argv[0] вызова только для бинарников: для СКРИПТА ядро само
# подставляет argv[0]=путь_скрипта ещё до запуска интерпретатора (execve(2),
# «Script execution»). bash-обёртка поэтому получала «mise /tmp/x.py» вместо
# «python3 /tmp/x.py», теряла имя шима, звала настоящий mise с теми же
# аргументами -- тот считал argv[1] командой, форкал исполнение скрипта,
# shebang `#!/usr/bin/env python3` снова разрешался в шим... Бесконечная
# цепочка mise (по ~11 МБ и ~11 потоков каждая) за полчаса съела 12 ГБ RAM +
# 7.6 ГБ свопа, 1574 процесса, load 74, OOM-killer убил VM. ELF-обёртка
# exec'ит настоящий mise с НЕИЗМЕННЫМ argv: шимы работают, как задумано
# (mise видит argv[0]=python3 и действует как шим), а логика маскировки
# живёт в ней.
#
# Менять поведение маскировки по сравнению с bash-вариантом не нужно:
# тот же список подкоманд (install|i|use|u|upgrade|up), тот же разбор
# stderr (строки с «runtime symlink» не считаются ошибкой; «failed to
# rebuild» тоже; любые ДРУГИЕ строки со словом «error» -- считаются).
{ stdenv, mise, writeText }:

let
  csrc = writeText "mise-vm-wrapper.c" ''
    #define _GNU_SOURCE /* strcasestr */
    #include <errno.h>
    #include <stdio.h>
    #include <stdlib.h>
    #include <string.h>
    #include <sys/wait.h>
    #include <unistd.h>

    #ifndef MISE_BIN
    #error "compile with -DMISE_BIN=... (store path of the real mise)"
    #endif

    static const char *
    base_name(const char *path)
    {
      const char *slash = strrchr(path, '/');
      return slash ? slash + 1 : path;
    }

    static int
    is_masked_subcommand(const char *arg)
    {
      static const char *const masked[] = {
        "install", "i", "use", "u", "upgrade", "up"
      };
      for (size_t k = 0; k < sizeof masked / sizeof masked[0]; k++)
        if (strcmp(arg, masked[k]) == 0)
          return 1;
      return 0;
    }

    int
    main(int argc, char **argv, char **envp)
    {
      if (argc < 1 || argv[0] == NULL || argv[0][0] == '\0') {
        fputs("mise-wrapper: пустой argv[0]\n", stderr);
        return 127;
      }

      const int cli = strcmp(base_name(argv[0]), "mise") == 0;
      const int mask = cli && argc >= 2 && is_masked_subcommand(argv[1]);

      if (!mask) {
        /* Шим (argv[0] != «mise») и все команды, кроме install/use/upgrade:
           прозрачный exec с НЕИЗМЕННЫМ argv -- в этом весь смысл обёртки. */
        execve(MISE_BIN, argv, envp);
        fprintf(stderr, "mise-wrapper: execve(%s): %s\n",
                MISE_BIN, strerror(errno));
        return 127;
      }

      /* `mise install|use|upgrade`: запускаем настоящий mise, забирая его
         stderr через канал. Читаем ДО waitpid: иначе длинный stderr
         заполняет канал и блокирует ребёнка -- классический дедлок. */
      int pfd[2];
      if (pipe(pfd) == -1) {
        perror("mise-wrapper: pipe");
        execve(MISE_BIN, argv, envp); /* деградируем в прозрачный запуск */
        return 127;
      }

      pid_t pid = fork();
      if (pid == -1) {
        perror("mise-wrapper: fork");
        close(pfd[0]);
        close(pfd[1]);
        execve(MISE_BIN, argv, envp);
        return 127;
      }
      if (pid == 0) {
        if (dup2(pfd[1], STDERR_FILENO) == -1)
          _exit(126);
        if (pfd[0] != STDERR_FILENO)
          close(pfd[0]);
        if (pfd[1] != STDERR_FILENO)
          close(pfd[1]);
        execve(MISE_BIN, argv, envp);
        _exit(127);
      }

      close(pfd[1]);
      size_t cap = 1 << 16, len = 0;
      char *buf = malloc(cap);
      for (;;) {
        if (buf == NULL)
          break;
        if (len + 1 >= cap) {
          char *grown = realloc(buf, cap * 2);
          if (grown == NULL)
            break; /* хвост stderr теряется, но ребёнок не виснет */
          buf = grown;
          cap *= 2;
        }
        ssize_t n = read(pfd[0], buf + len, cap - len - 1);
        if (n < 0) {
          if (errno == EINTR)
            continue;
          break;
        }
        if (n == 0)
          break;
        len += (size_t)n;
      }
      close(pfd[0]);

      int status = 0;
      while (waitpid(pid, &status, 0) == -1 && errno == EINTR)
        ;
      if (buf != NULL && len > 0) {
        (void)!write(STDERR_FILENO, buf, len);
        buf[len] = '\0';
      }

      int rc;
      if (WIFEXITED(status))
        rc = WEXITSTATUS(status);
      else if (WIFSIGNALED(status))
        rc = 128 + WTERMSIG(status);
      else
        rc = 1;

      /* Маскировка: rc≠0 И есть строка с «runtime symlink» И НЕТ других
         строк с «error» (строки «failed to rebuild» не считаются). */
      if (rc != 0 && buf != NULL && len > 0) {
        int symlink_err = 0, other_error = 0;
        char *save = NULL;
        for (char *line = strtok_r(buf, "\n", &save); line != NULL;
             line = strtok_r(NULL, "\n", &save)) {
          if (strstr(line, "runtime symlink") != NULL)
            symlink_err = 1;
          else if (strstr(line, "failed to rebuild") == NULL &&
                   strcasestr(line, "error") != NULL)
            other_error = 1;
        }
        if (symlink_err && !other_error) {
          fputs("mise: ошибки симлинков в каталоге хоста (только чтение) "
                "проигнорированы, установка выполнена\n", stderr);
          rc = 0;
        }
      }
      free(buf);
      return rc;
    }
  '';
in
stdenv.mkDerivation {
  pname = "mise-vm-wrapper";
  version = "1.0.0";

  inherit csrc;
  dontUnpack = true;

  # hiPrio в systemPackages (agent-vm.nix) ставит её поверх настоящего mise.
  # \" в -D: иначе шелл съедает кавычки и макрос оказывается голым путём
  # (не C-строкой), а нечелюстные 'execve' на нём не собираются.
  buildPhase = ''
    cc -O2 -Wall -Wextra -DMISE_BIN=\"${mise}/bin/mise\" -o mise "$csrc"
  '';
  installPhase = ''
    install -D -m 0755 mise "$out/bin/mise"
  '';
}
