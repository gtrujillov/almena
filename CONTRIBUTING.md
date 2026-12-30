# Contributing

Issues are welcome in English or Spanish. Before writing a large change, open one so we can agree on the approach.

## Add a language

1. Copy `Sources/Almena/Resources/Languages/es.json` to `<code>.json`, for example `it.json`.
2. Translate the values. The keys are the English texts. Keep marks such as `{0}`.
3. Add the code to `CFBundleLocalizations` in `Packaging/Info.plist`.
4. Run `swift test`. It fails if a text is missing or left over.

The language appears in Settings by itself. French, German, Portuguese, Japanese and Chinese have not been reviewed by native speakers yet: corrections are very welcome.

The website is `site/index.html` with the texts in `site/languages`. Run `./scripts/site.py` to write its pages in `docs/`.

## Where things are

| Folder | Contents |
| --- | --- |
| `Sources/Almena/App` | Start, quit and system dialogs |
| `Sources/Almena/Design` | Mark, colors and shared controls |
| `Sources/Almena/Features` | Screens and their state |
| `Sources/Almena/Services` | Agents, events, Git, files, language and terminal |
| `scripts` | Icon and packaging |

## Checks

```sh
swift test
ALMENA_LIVE=1 swift test --filter live                       # real agents, with your account
ALMENA_SNAPSHOTS=docs/assets swift test --filter snapshots   # documentation images
```

## Branches

| Branch | Starts from | Goes into | For |
| --- | --- | --- | --- |
| `main` | | | What people download. Each version has a tag |
| `develop` | `main` | | The next version |
| `feature/…` | `develop` | `develop` | Something new or better |
| `fix/…` | `develop` | `develop` | A bug that can wait for the next version |
| `docs/…`, `chore/…` | `develop` | `develop` | Work that people who use the app do not notice |
| `release/0.4.0` | `develop` | `main` | Last changes before a version |
| `hotfix/0.3.1` | `main` | `main` | An urgent bug in a published version |

- Nothing goes straight into `main` or `develop`. Every change has a pull request.
- Use **Squash and merge** into `develop`, so each change is one line of the history. If a branch already gathers several finished changes, use **Create a merge commit** to keep them. Also use it into `main`, and when `main` goes back into `develop`.
- Titles say the kind of change and the area: `feat(review): …`, `fix(tasks): …`, `docs: …`, `chore: …`, `release: 0.4.0`.

## Changelog

Each `feature/` and `fix/` adds a line under **Unreleased** in `CHANGELOG.md`, in **New**, **Better** or **Fixed**. Say what the person notices, not how it was made. The same text becomes the notes of the release.

## Release

1. Create `release/0.4.0` from `develop` and run `./scripts/version.sh 0.4.0`. It dates the changelog and updates the app.
2. Open a pull request into `main` and merge it when the checks pass.
3. Tag that commit in `main` with `v0.4.0`. GitHub builds the DMG and publishes it.
4. Open a pull request from `main` into `develop`.

An urgent fix follows the same steps from `main`, with `hotfix/0.3.1`. The website is published from `main`, so it changes with each version.

With the secrets `DEVELOPER_ID_P12` (base64), `DEVELOPER_ID_PASSWORD`, `APPLE_ID`, `APPLE_TEAM_ID` and `APPLE_APP_PASSWORD`, the release is also signed and notarized.
