# Contributing

Issues are welcome in English or Spanish. Before writing a large change, open one so we can agree on the approach.

## Add a language

1. Copy `Sources/Almena/Resources/Languages/es.json` to `<code>.json`, for example `fr.json`.
2. Translate the values. The keys are the English texts. Keep marks such as `{0}`.
3. Add the code to `CFBundleLocalizations` in `Packaging/Info.plist`.
4. Run `swift test`. It fails if a text is missing or left over.

The language appears in Settings by itself.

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

## Release

1. Change `CFBundleShortVersionString` and `CFBundleVersion` in `Packaging/Info.plist`, and update `CHANGELOG.md`.
2. Push a tag with the same version, for example `v0.3.0`. GitHub builds the DMG and publishes it.

With the secrets `DEVELOPER_ID_P12` (base64), `DEVELOPER_ID_PASSWORD`, `APPLE_ID`, `APPLE_TEAM_ID` and `APPLE_APP_PASSWORD`, the release is also signed and notarized.
