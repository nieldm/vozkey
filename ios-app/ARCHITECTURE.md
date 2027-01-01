# VozKey iOS: architecture

The phone turns voice into keystrokes and actions on a computer. It sends them to the VozKey board over Bluetooth, and the board types them as a USB/BLE keyboard or forwards them to a desktop client. This file defines how the app is layered and where each file goes.

## Layers

Dependencies point down only.

```
App        VozKeyApp, ContentView (the main screen), intents
  ↓
Features   Dictation, Shortcuts, Pad, Targets, Credentials, Settings: models, stores, runners, views
  ↓
Board      VozKeyProtocol (bytes), BoardLink (the link features see), VozKeyLink (Bluetooth, the Placa simulada or the Mac por la red), ClientState (data from desktop clients)
Design     Theme and the VK* components
Plugins    VozKeyPlugin and its capabilities, PluginContext, PluginRegistry, PluginStore
  ↓
Storage    SettingsStorage and StorageKey: where every setting is saved; SecretStore: secrets in the Keychain; AppendLog: a file of JSON lines (the History); VozKeyBackup: the `.vozkey` file of the settings, without secrets
```

- **Board** knows nothing about features or languages: it exposes cases and ids (`BoardLinkError`, `HIDKey.Group`, `MandoButton`), and `Text/BoardText.swift` gives them their interface words.
- **Board** knows nothing about features. Features reach the board only through `BoardLink` (`any BoardLink`) and the message builders in `VozKeyProtocol`. `VozKeyLink` is the one implementation, over Bluetooth, the Placa simulada or the Mac por la red; only `Board/` and the composition root (`App/VozKeyApp.swift`, which creates it) name it.
- **Design** knows nothing about features or the board.
- **Plugins** knows nothing about features or the board. A plugin reaches the app only through `PluginContext`: `type`, `speak`, `show` and `notify` (a notification while the app is not on screen), the dictation `locale` and the `lastDictation`, plus its own `SettingsStorage` («plugin.<id>.») and `SecretStore`. A plugin declares the default phrases of its commands; `PluginRegistry.voiceCommands(of:)` gives them with the user's edits, saved in that storage. A plugin that adopts `HoldsCalls` holds a Llamada (`PluginCall`): while `PluginRegistry.activeCall` is set, the main screen shows `CallView` and every dictation goes to the plugin's `say`; a pause sends what was said (`Dictation.pauseSends`, `SendPause`); it answers through `PluginContext.reply`, which speaks, waits for the end and listens again. The Llamada with VozKey is the app's own (`PluginRegistry.appCall`, an `AyudanteCall`): both adopt `TakesCalls`. A plugin that adopts `ClaimsDirectedMessages` may take a «dile a <nombre> …» whose name is no hueco (`PluginRegistry.claimDirected`). Features run plugin actions only through `PluginRegistry.perform`, which catches errors and cuts an action off after 5 s.
- **Storage** knows nothing above it. Every setting goes through `SettingsStorage`, never `UserDefaults` or `@AppStorage` directly.
- **A view never builds or sends a board message itself.** It calls a runner (`PadRunner`, `CommandRunner`) that does. Runners hold no UI and are testable with a fake link.

## Rules for a feature

1. **Model file** `<Feature>.swift`. Value types (`Codable`, `Hashable`, `Sendable`) and the feature's store. No `import SwiftUI`.
2. **Store.** `@Observable final class <Feature>Store` with `static let shared`. `init(storage: any SettingsStorage = UserDefaultsStorage.app)`, and it loads and saves through that `storage` with its `StorageKey`s. A changed format gets a new version (`StorageKey("…", version: 2, …)`) that migrates the old key with `migrating(from:as:)`. Tests pass an `InMemoryStorage`.
3. **View file(s)** `<Feature>View.swift`, plus `<Thing>Editor.swift` once an editor passes ~200 lines. Views read stores and call runners.
4. **One file, one concern.** Split a file when it passes ~300 lines or holds two features.
5. **Size, not device.** A layout that depends on the space asks `ScreenLayout`, never the device idiom or a size class: iPad windows resize and the iPhone Duo folds with the screen open. Side margins come from `readableColumn()` or `systemMargins()`, not a fixed padding.
6. **Tests** go in `VozKeyTests/<Feature>Tests.swift` and test models, stores and runners through their public API.

## Folders

`project.yml` lists `VozKey` as a source folder, and XcodeGen includes subfolders, so moving files needs only `xcodegen generate`.

```
VozKey/
  Info.plist, Assets.xcassets, Fonts/, THIRD_PARTY_NOTICES.txt   stay at the root (project.yml points at Info.plist)
  App/         VozKeyApp, SplashView (the launch animation, from the launch screen's LaunchLogo), ContentView, MicPadView*, PasteView, WriteSheet (PasteView over the main screen, with the mic), CallView (the Llamada's screen and how the main screen routes to it), CallLineView (one line of it, or the separator where a Llamada started),
               AgentChatsView («Llamadas»: VozKey's chat on top, then the chats of the Agentes, the chat beside the list when there is room; its toolbar button and the dot of news; «Contratar agente», which opens the new Agente's chat; swiping a row: «Borrar» and «Despedir»), FireAgentView («Despedir» asks first, for the list and the chat),
               ChatThreadView (one chat to read, write and call, for both), ChatFilesView (the clip beside its field: photos and files for an Agente, and the ones picked), AgentChatView (an Agente's chat, and VozKeyChatView: VozKey's, with the Ayudante's cards)
  Board/       Protocol, BoardLink (BoardSender, BoardLink, BoardLinkState, BoardLinkError), VozKeyLink, NetworkMac (the Mac por la red: Bonjour, pairing, the TLS link; docs/adr/0006),
               NetworkFrame and NetworkChannel (its frames, keys and TLS channel; the Mac app compiles these two too), SlotCache (each board's huecos, to show offline and restore), ClientData, PushToTalk (the trigger, not its settings view),
               WaitUntil (waits for a condition over `@Observable` state: wakes with its change, its deadline or its Task's cancellation, never polls),
               KeyCombo, HIDKey, HostAction, Mando (the protocol carries them, so they are Board types)
  Design/      Theme, ScreenLayout (what each size shows: the panel beside the dictation, the Mando turned, the Llamada split, the chat beside «Llamadas»)
  Storage/     SettingsStorage (StorageKey, UserDefaultsStorage, InMemoryStorage), SecretStore (Keychain), AppendLog, VozKeyBackup
  Dictation/   Dictation, SendPause (the pause that sends in a Llamada), CallKeepAlive (silence played in a Llamada in the background, so iOS does not suspend the app between turns), DictationActivity, VoiceCommand, CommandLexicon (command words per language), CommandRunner*, PostProcessor, ExternalModel (a server with the OpenAI chat API, as a Pulir model), CodexAccount (a ChatGPT account signed in as Codex, as a Pulir model),
               Abbreviations, History, HistoryView, CorrectionSheet, TranscriptView*, Speaker (spoken answers: the protocol, the audio session, the system voice and its voice of each gender), VoiceRouter (the app's Speaker: Kitten or the system voice for each answer, and Kitten's voice for a PluginVoice), VoiceSettings (which voice, chosen in «Respuesta hablada»), ONNXSession (a model in ONNX Runtime, for Kitten),
               Ayudante («VozKey, …»: trigger, AyudanteModel over the Pulir model, reply parsing, confirm/cancel), AyudanteCatalog (what is enabled, as the prompt's list), AyudanteCard (Ejecutar / Cancelar, and the steps of a request in course),
               Ayudante+Tools (a request with Herramientas: time, memory, confirming), AyudanteCall (the Llamada with VozKey: one request at a time, answers read; what is written in its chat, answered without voice),
               AyudanteChat (VozKey's chat across Llamadas: AyudanteChatStore, one file of JSON lines in Application Support, outside the `.vozkey` backup; only shown, the model keeps `AyudanteMemory`), AyudanteRun (runs the calls: limit, order, failures), AyudanteToolbox (the app's Herramientas), AyudanteToolModel (tool calls for Foundation Models and for an ExternalModel)
               SpanishG2P (text → the phonemes of Kitten TTS, as kittenml gets them from espeak-ng: SpanishPhrase, SpanishWord, SpanishSpelling, SpanishNumbers, SpanishLexicon), KittenTokenizer (those phonemes → the model's chunks, ids and voice row), KittenVoicePack (`voices_es.npz`), KittenSynthesizer (text → 24 kHz audio, as kittenml), KittenModel (the download at a fixed revision, and the loaded model), KittenSpeaker (says an answer sentence by sentence with AVAudioEngine)
  Shortcuts/   Shortcuts (Paso, Shortcut, ShortcutStore), ShortcutRunner (an Atajo's Pasos, on CommandRunner),
               ShortcutsView, ShortcutEditor*, PasosEditor (the list of Pasos)
  Pad/         Pad (PadButton, PadPage, PadStore, PadRunner), PadView, OpenAppsView*, AppsRefresh (asking for the app list),
               PadButtonEditor*, QuickControls*, QuickControlsView,
               OnScreenKeyboard (Expulsar at the end of a dictation, when the board is this iPhone's keyboard),
               MandoRunner, MandoSweep (every input in turn, for testing), MandoHoldView (holding Botones de mando),
               MandoView (the whole Mando on screen)
  Targets/     TargetsView (the list), TargetSwitch (choosing the active one), TargetEditor (one target's settings), StatusCard, ActiveTargetDisplay*, FocusProfiles,
               VoiceTargetList (the huecos Siri can name)
  Plugins/     Plugin (VozKeyPlugin, capabilities, PluginContext, PluginVoice: an Agente's voice in no engine's terms), PluginCall (HoldsCalls, PluginCall, «colgar»), AppTool (a Herramienta, and OffersTools for a plugin's own), PluginRegistry (and PluginStore),
               PluginSettingsView (ProvidesSettings), SpokenReplyPlugin («Respuesta hablada»; its settings view is in Settings/, since the voice is the app's),
               SpotifyPlugin, SpotifyAuth (PKCE, tokens, SpotifyHTTP), SpotifyAPI (Web API requests), SpotifyView («Spotify»),
               DemoPlugin, DemoPluginView (Debug only, for the Maestro flow),
               Hc/ (the «hc» plugin: HcPlugin, HcPlugin+Call (the Llamada with one Agente: summary, «más detalle», «llamar a …»), AgentChat (each Agente's chat across Llamadas: AgentChatStore, one file of JSON lines per chat in Application Support, outside the `.vozkey` backup), AgentChatFile (ChatFile: a photo as a JPEG or a file, at most 8 MB, to send with `terminal.put`), AgentChatList (the «Llamadas» list: «Conversaciones» and «Sin llamar», where each runs, the time since), HcPlugin+Chats (its answers go to the chat outside a Llamada: after a message, when it stops working, and when the app comes back), HcPlugin+ChatCall («Llamar» from a chat: a finished Agente made by VozKey is resumed with `claude --resume` and takes over its chat), HcPlugin+Fire («Despedir»: `terminal.kill`, `terminal.rm` and its chat deleted), HcPlugin+Settings (the settings actions and their states), HcActions (HcProblem: errors in plain words,
               HcActionState, HcConnection), HcPluginView (status card and Agentes), HcAgentSheet («Nombre para la voz» and «Voz»), HcConnectionView («Conexión»), HcClient (JSON-RPC over an HcLineStream), HcTypes (from `hc schema`),
               HcSSH (Citadel: `hc connect` over SSH, host key pinned), HcKeys (the Ed25519 key, trust on first use), HcSpeech (names, notices, answers), HcBrief (a new Agente's first message, ordered by the Pulir model through `PluginContext.prepare`), HcDemoCore (Debug only: a fake core for the Maestro flow, `-VozKeyHcDemo`))
  Credentials/ Credentials (Credential, CredentialPart: what each send types, CredentialStore: the Llavero, all in the Keychain),
               CredentialRunner (Face ID, then types on the active Ordenador with chat mode off; never the Historial), LlaveroView, CredentialEditor
  Notices/     Notice (a notice the Mac sends as `vozkey://aviso`, and its NoticeOutcome), NoticePoster (posts it to Notification Center, the notification center's delegate)
  Text/        BoardText: the interface words for the Board types
  Settings/    SettingsView*: Settings and its screens for abbreviations, cleanup, focus and push to talk; BackupView (export and import `.vozkey`); PluginsView;
               NetworkMacView («Mac por la red»: pair with a Mac's code, its state, forget it),
               SpokenReplyView (the settings of «Respuesta hablada»: the voice, Kitten's model and voice, «Licencias»);
               PluginPhrasesView (a plugin's «Frases de voz»), PhrasesEditor (the phrases of a built-in or plugin command)
Shared/        what the Live Activity extension also compiles: DictationActivityAttributes, DictateIntent (Siri and the control:
               DictateRequest, TargetEntity and its query, VoiceTargets in the App Group; see docs/siri.md)
LiveActivity/  the extension: the Live Activity and DictateControl (Centro de control)
```

`*` = a new file, split out of an existing one:

| New file | Comes from |
|---|---|
| `CommandRunner.swift` | `run`, `sendDictated`, `press`, `needsSpace` and `followChat` in `ContentView` |
| `Board/HostAction.swift` | `HostAction` in `Pad.swift` |
| `Board/KeyCombo.swift` | `KeyCombo`, `HIDKey` in `Shortcuts.swift`; `Shortcut.maxSteps` becomes a `VozKeyProtocol` constant |
| `QuickControls.swift` | `QuickSlot`, `QuickLayout`, `QuickControls` in `Pad.swift` |
| `PadButtonEditor.swift` | `PadView.swift` |
| `OpenAppsView.swift` | `OpenAppsPage` and `Monogram` in `PadView.swift` |
| `MicPadView.swift`, `TranscriptView.swift`, `ActiveTargetDisplay.swift` | `ContentView.swift`: the row around the mic, the transcript with `VoiceCommand.highlighted`, and `ActiveTargetDisplay` |
| `SettingsView.swift`, `ShortcutEditor.swift` | `ShortcutsView.swift` (keeps the shortcuts list); `PushToTalkView` from `PushToTalk.swift` |

## Order of the migration

Each step builds, passes `xcodebuild test` and `scripts/ui-test.sh`, and is its own commit.

1. Fix `ShortcutStore` to save to the `defaults` it loaded from (rule 2).
2. Move files into folders with `git mv`. No code changes.
3. Split `Pad.swift`, `PadView.swift` and `ShortcutsView.swift` as in the table. No code changes.
4. Extract `CommandRunner` from `ContentView`, with tests for what each target receives.

## Checks

`scripts/lint.sh` runs both checks. It fails on a SwiftLint error or a new layer violation, and lists warnings as debt.

- **SwiftLint** (`.swiftlint.yml`). Size limits warn at the sizes in the rules above and fail at about twice that. Three custom rules encode this file:
  - `view_sends_board_message`: a `*View`, `*Sheet`, `*Card` or `*Editor` file calls a `VozKeyProtocol` builder.
  - `swiftui_in_model`: a model file imports SwiftUI.
  - `feature_names_concrete_link`: a file outside `Board/` and `App/VozKeyApp.swift` names `VozKeyLink`.
  All are errors.
- **Layers** (`scripts/arch-check.sh`). `layers.txt` lists the files or folders of each bottom layer. A file there may not use a type declared anywhere else in `VozKey/`. `arch-baseline.txt` holds the known violations. A new one fails, and a fixed one asks to be removed. When files move, update the paths in `layers.txt`.
