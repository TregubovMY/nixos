# Вендорная копия lanzaboote, байт в байт (за исключением этого русского
# заголовка), из nix/tests/lanzaboote/common/image-helper.nix (закреплённая
# ревизия 7c9a54a7f87b4539ddbd8bda09a8a5f5f9361aa9, совпадает с flake.lock
# этого репозитория — полное описание происхождения см. в
# ../systemd-initrd.nix). Литералов путей здесь нет, так что поправка не
# понадобилась. Остальные комментарии -- апстримные, оставлены на английском.
#
# Генерирует префикс testScript на Python, который загружает машину с
# qcow2-оверлея образа, собранного repart (а не с обычного для тестового
# фреймворка корня поверх общего ресурса 9p), а затем один раз перезагружает,
# чтобы автоматическая регистрация systemd-boot зашитых в ESP переменных
# аутентификации UEFI действительно выполнилась до настоящих утверждений
# в testScript из systemd-initrd.nix.
{ machine, ... }:
''
  import os
  import subprocess
  import tempfile

  tmp_disk_image = tempfile.NamedTemporaryFile()

  subprocess.run([
    "${machine.virtualisation.qemu.package}/bin/qemu-img",
    "create",
    "-f",
    "qcow2",
    "-b",
    "${machine.system.build.image}/${machine.image.fileName}",
    "-F",
    "raw",
    tmp_disk_image.name,
  ])

  # Set NIX_DISK_IMAGE so that the qemu script finds the right disk image.
  os.environ['NIX_DISK_IMAGE'] = tmp_disk_image.name

  # Enroll keys via systemd-boot by rebooting
  ${machine.networking.hostName}.start(allow_reboot=True)
  ${machine.networking.hostName}.connected = False
''
