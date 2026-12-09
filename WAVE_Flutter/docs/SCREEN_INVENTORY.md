# WAVE Screen Inventory — approved UI

| # | Screen | Flutter widget | Purpose |
|--:|---|---|---|
| 01 | Splash | WaveSplashScreen | WAVE logo + animated waveform |
| 02 | Home | WaveHomeScreen | Two core features + shortcuts + status |
| 03 | Audio Share Dashboard | AudioDashboardScreen | Current audio preview or start new |
| 04 | Sessions Dashboard | SessionsDashboardScreen | Hosted/joined/ongoing sessions |
| 05 | Transfer Method | TransferMethodScreen | Wi-Fi / Bluetooth / Hotspot |
| 06 | Role Selection | RoleSelectionScreen | Host / Receiver |
| 07 | Network Setup | NetworkSetupScreen | Method-specific guidance |
| 08 | Create Session | CreateSessionScreen | Host room name, capacity, approval |
| 09 | Join Session | JoinSessionScreen | Room code / QR / nearby placeholder |
| 10 | QR Scanner | QrScannerScreen | Camera placeholder + manual code |
| 11 | Connecting / Waiting | ConnectingScreen | Simulated receiver progress |
| 12 | Host Lobby | HostLobbyScreen | Room code, decorative QR, Start Live |
| 13 | Audio Source | AudioSourceScreen | Microphone / Music / Device Audio |
| 14 | Music Library | MusicLibraryScreen | Searchable demo track list |
| 15 | Music Player | WaveMusicPlayerScreen | Visual play controls and Share |
| 16 | Live Audio Host | LiveAudioHostScreen | Preview controls, details, participants |
| 17 | Live Audio Receiver | LiveAudioReceiverScreen | Volume, output, leave, recovery |
| 18 | Translation Host Setup | TranslationHostSetupScreen | Source language + toggles |
| 19 | Translation Preferences | TranslationReceiverPreferencesScreen | Target language + captions/voice |
| 20 | Live Translation Host | LiveTranslationHostScreen | Captions/AI availability/permissions |
| 21 | Live Translation Receiver | LiveTranslationReceiverScreen | Language, captions, voice and speak |
| 22 | Authorized Speaker | AuthorizedSpeakerScreen | Simulated speaker role |
| 23 | Session Details | SessionDetailsScreen | Metadata and resume/end |
| 24 | Participants | ParticipantsScreen | Connection/request empty states |
| 25 | Session History | SessionHistoryScreen | Ended local sessions |
| 26 | Connection Recovery | ConnectionRecoveryScreen | Retry/leave states |
| 27 | Settings | SettingsScreen | Local user preferences |

Two separately approved entry screens are also included: `WaveOnboardingScreen` and `WavePermissionsScreen`. These bring the total to 29 templates, but DO NOT add any main features or bottom tabs.

## Approved bottom navigation

- Audio Share — headphones icon (dashboard, existing audio preview + start)
- Home — house icon (main page)
- Sessions — broadcast/sensors icon (all active + history)

Music Player is a subflow of Audio Share, **not** a tab. Live Translate is launched from Home, **not** a bottom tab. Connect is an internal network method, **not** a feature or tab.
