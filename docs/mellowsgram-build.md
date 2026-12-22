# Сборка Mellowsgram

Пользователям проще установить готовый релиз с [mellowsgram.cc](https://mellowsgram.cc/). Эта страница — для тех, кто работает с исходниками.

## GitHub Actions

Сборки Mellowsgram выполняются через [workflow `build.yml`](../.github/workflows/build.yml). Он получает submodules, генерирует конфигурацию, собирает device IPA, проверяет его и загружает как artifact. Пуш в `indev` запускает тестовую сборку; её также можно запустить вручную:

```sh
gh workflow run build.yml --ref indev
```

Готовый IPA можно взять из Actions или [тестового источника InDev](https://testsource.mellowsgram.cc/source.json). Релизные версии публикуются в [отдельном источнике](https://source.mellowsgram.cc/).

Для workflow нужны секреты репозитория `TELEGRAM_API_ID` и `TELEGRAM_API_HASH`. `APPLE_TEAM_ID` используется при генерации device entitlements, если указан. Конфигурацию, API hash, сертификаты, provisioning profiles и IPA не добавляйте в Git.

## Установка на iPhone

Device IPA необходимо подписать своим Apple-сертификатом и provisioning profile. AltStore или SideStore выполняют переподпись при установке. Для подготовки App Groups entitlements в репозитории есть [`ci/mellowsgram_sideload.py`](../ci/mellowsgram_sideload.py).

Инструкции для работы с кодом и подсистемами находятся в [`CLAUDE.md`](../CLAUDE.md) и соседних с ним файлах. Для агентов действует [политика сборки](../AGENTS.md): не запускать локальные Mac-сборки этого репозитория.
