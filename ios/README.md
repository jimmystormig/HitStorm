# HitStorm for iOS

Everything belonging to the native app lives in this folder.

- `HitStormHost/`: the host app. The iPhone plays the songs, runs the game and serves the
  browser players itself, so no Mac server is needed. Classic and Pro mode.
- `YouTubeKitProbe/`: macOS command-line tool that checks whether YouTubeKit can
  play the songs in `data/playlists`. Extraction is local only (no remote server).

```bash
cd ios/YouTubeKitProbe
xcrun --toolchain XcodeDefault swift run -c release YouTubeKitProbe ../../data/playlists/sommarhits.json --every 4 --play 2
```

`--every N` tests every Nth song, and `--offset N` picks which one to start from, so a
playlist can be split over parallel runs. `--play N` also plays the first N working songs, muted.

Use Xcode's own Swift, as above. A separately installed Swift (for example from swiftly) may
not match the Xcode SDK and then fails to build `Foundation`.

## Running the host app

Open `HitStormHost/HitStormHost.xcodeproj`, choose your team under Signing & Capabilities,
pick your iPhone and press Run. Players on the same Wi-Fi scan the QR code.

The project file is generated from `project.yml`. After adding files or changing settings, run
`xcodegen` in `HitStormHost/` (and put your team in `project.yml` so that it is kept).

Ports: 8080 serves the player page, 8081 the WebSocket.

### TV and sound

- **Picture and sound on a TV**: choose the Apple TV under Screen Mirroring in Control Center. The TV gets its
  own view (`Sources/TVView.swift`) with a visualizer that follows the music, and the video after each answer.
  It also shows the player's timeline and choices, and what they have selected. The winner is kept secret on the
  phones until the drum roll on the TV ends. `Tools/winner_sound.py` makes that sound.
- **Sound only**: tap the AirPlay button in the app and choose a speaker or receiver.

To try the TV view in a simulator, turn on its external display before starting the app:

```bash
xcrun simctl io booted screenConfig --display=external power on
```

### Languages

The app is in English and Swedish, and follows the iPhone's language. Its texts are in `Resources/Localizable.xcstrings`.
The browser page follows each player's own browser, with its texts in `Resources/player.html`.

### Rules

The rules are in `Sources/Game.swift`, with tests in `Tests/`:

- Everyone starts with one card, which counts towards the target of 5, 10 or 15.
- A player doesn't get two songs from the same year if it can be avoided. Otherwise the order is random, so a year
  comes up as often as it has songs in the playlist (`Sources/SongQueue.swift`).
- Place each song on your timeline. A wrong placement loses the card.
- After the answer the song plays on until the host taps "Next song" or it ends.
- When someone reaches the target, the round is finished so that everyone gets equally many turns.
- If the lead is shared after that, everyone plays another round.

Pro mode adds tokens:

- After a right placement you have 45 seconds to pick the artist and title. Both right earns a token (at most 5).
- On your turn, before placing, 1 token swaps the song and 3 tokens give you a card for free.

Run the tests with:

```bash
xcodebuild test -project HitStormHost.xcodeproj -scheme HitStormHost -destination 'platform=iOS Simulator,name=iPhone 17'
```
