# Overt

An iPhone study app. Start a session and the front camera films you while the
screen goes pure black. When you stop, a short timelapse is saved, labeled with
what you studied. The Stats tab shows your hours per subject.

Built with SwiftUI, AVFoundation, SwiftData and Swift Charts (iOS 17+, no dependencies).

## Privacy

Your videos never leave your phone. Overt has no accounts, no internet connection, no analytics and no tracking, so nothing is collected, uploaded or shared. Timelapses and session data are stored only inside the app on your iPhone, and the videos are excluded from iCloud backups. A video leaves the phone only if you share it yourself with the Share button. See the full [privacy policy](PRIVACY.md).

## How it saves battery and storage

- **Black screen, not sleep.** iOS doesn't allow the camera while the phone is locked, so the app keeps the phone awake. After 5 seconds it draws pure black (OLED pixels off), hides the status bar, turns the brightness to minimum, and removes the camera preview so the GPU has nothing to render. Tap to bring the controls back.
- **Timelapse while recording.** The camera runs at its lowest frame rate. `FrameSampler` keeps one frame per interval and drops the rest before they reach the encoder. Each kept frame is stamped to play at 30 fps, so the file is already the finished timelapse and needs no processing afterwards.
- **Short clips for long sessions.** The capture interval starts at 4 s and doubles after every 10 s of output: 20 min of study ≈ 10 s of video, 1 h ≈ 20 s, 2 h 20 min ≈ 30 s.
- **Small files.** Clips are 720p HEVC at about 1 Mbps with no audio, about 3.5 MB for 2 hours of study. They're kept out of iCloud backups.
- **Pause turns the camera off.** Paused time isn't counted in your stats or in the clip. Leaving the app pauses the session automatically.

## Project layout

```
project.yml                 XcodeGen spec (the .xcodeproj is generated, not committed)
Overt/OvertApp.swift        tabs + SwiftData container
Overt/Session.swift         saved session model + where clips are stored
Overt/FrameSampler.swift    which frames to keep, and when each one plays
Overt/TimelapseRecorder.swift  camera → sampler → HEVC file
Overt/StudyView.swift       pick a subject, start
Overt/RecordingView.swift   live session: dimming, pause/resume, stop
Overt/HistoryView.swift     past sessions: play, rename, share, delete
Overt/StatsView.swift       hours per subject
```

## Running it on your iPhone

The Simulator has no camera, so use a real phone.

1. **Install the tools.** Install Xcode from the App Store, then run:
   ```sh
   sudo xcode-select -s /Applications/Xcode.app
   brew install xcodegen
   ```
2. **Generate and open the project.** Run this again whenever you add or remove files:
   ```sh
   xcodegen
   open Overt.xcodeproj
   ```
3. **Sign in.** Go to Xcode → Settings → Accounts → **+** → Apple ID. A free account works.
4. **Set up signing.** Select the **Overt** target → **Signing & Capabilities**, tick *Automatically manage signing*, and choose your *Personal Team*. If Xcode says the bundle ID is taken, change `com.example.overt` to something unique, such as `com.yourname.overt`. Change it in `project.yml` too so it survives the next `xcodegen`.
5. **Prepare the iPhone.** Plug it in with a cable and tap *Trust* on the phone. Then turn on **Settings → Privacy & Security → Developer Mode** and restart the phone when it asks. (Developer Mode only appears after the phone has been connected to Xcode once.)
6. **Install.** Pick your iPhone in the run-destination menu at the top of Xcode and press **⌘R**.
7. **Trust the developer.** The first time, iOS blocks the app. Go to **Settings → General → VPN & Device Management**, tap your Apple ID, then tap **Trust**. Press ⌘R again.
8. **Allow camera access** when the app asks.

With a free account the app stops opening after 7 days. Plug the phone in and press ⌘R again to reinstall it. Your sessions are kept.

## Smoke test

- **Record:** type a subject and tap **Start studying**. The camera preview appears; line up the shot, then tap **Start** (or **Cancel** to back out). About 5 s later the screen should turn fully black with no status bar. A tap should show the timer and buttons again.
- **Stop:** after about 3 minutes, tap **Stop**. The session should appear in **History**. Open it and the timelapse should play (about 1.5 s long); the share sheet shows its file size.
- **Pause:** start a session, pause it for a minute, resume, then stop. The paused minute should be missing from both the session's time and the clip.
- **Interruptions:** during a session, swipe home and come back. The session should be paused with a **Resume** button, and the clip should still play once you stop.
- **Stats:** the Stats tab totals should equal the sum of your sessions per subject, and the 7 days / 30 days / All time picker should change them.

## Battery check

Charge the phone to a known level, set brightness to about 50%, and do a 1-hour session. On an OLED iPhone, expect it to use roughly 15% of the battery or less. For a closer look, run the app from Xcode and watch **Debug Navigator (⌘7) → Energy Impact** while it's dimmed.

## Tuning

- Starting capture interval and doubling rate: the `interval` and `framesPerStep` values in `FrameSampler.swift`
- Clip quality and size: `AVVideoAverageBitRateKey` in `TimelapseRecorder.swift`
- Time before the screen dims: `Task.sleep(for: .seconds(5))` in `RecordingView.swift`
