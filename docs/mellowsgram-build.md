# Building Mellowsgram

If you just want to install the app, get the current release from [mellowsgram.cc](https://mellowsgram.cc/en/). This page is for people working with the source code.

## GitHub Actions

Mellowsgram builds run through the [`build.yml` workflow](../.github/workflows/build.yml). It checks out the submodules, generates configuration, builds and verifies a device IPA, then uploads it as an artifact. Pushing to `indev` starts a test build. You can also start one manually:

```sh
gh workflow run build.yml --ref indev
```

You can download the IPA from Actions or use the [InDev test source](https://testsource.mellowsgram.cc/source.json). Tagged versions are published to the [release source](https://source.mellowsgram.cc/).

The workflow needs the `TELEGRAM_API_ID` and `TELEGRAM_API_HASH` repository secrets. `APPLE_TEAM_ID` is optional and is used when generating device entitlements. Do not commit generated configuration, API hashes, certificates, provisioning profiles or IPA files.

## Installing on an iPhone

A device IPA must be signed with your Apple certificate and provisioning profile. AltStore or SideStore can do the final re-signing during installation. The repository includes [`ci/mellowsgram_sideload.py`](../ci/mellowsgram_sideload.py) to prepare App Groups entitlements.

Developer guidance lives in [`CLAUDE.md`](../CLAUDE.md) and its subsystem guides. Agents must follow the [build policy](../AGENTS.md): do not run local Mac builds for this repository.
