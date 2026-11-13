## Unreleased

* `Player` and `DevicePlayer`: plays speech parts (16-bit mono PCM and its sample rate, never a URL), the parts of a line in order, and reports the heard time (`PlayerLine.heard`) for exact lips. Android: an `AudioTrack` in streaming mode, heard time from `getTimestamp`, else the playback head less the output latency. `cancel` one line, `stop` them all; `onStart` and `onEnd` once each.
* `DeviceCaps.player`: whether the device has a player (Android does; elsewhere none).
* Android player: a line's track, rate, frames and earlier time change together under the line's lock, so the heard time never counts a finished track twice; a timestamp's run-on never passes the playback head; draining a track waits for the head to pass the last frame and then the known output latency (with no timestamp), bounded by what was still to play.

* `EarReady`: the microphone is open (after any permission prompt), so an app says it listens only then. Android sends it from `onReadyForSpeech`; the server ear once recording starts.
* A voice engine that fails to start (Android's can time out the first time) is tried again on the next call instead of staying off until the app restarts.
* Word timing from the device voice, for Mira's lips: `Voice.say` takes `onWord`, the UTF-16 start of each word as the voice reaches it (Android's `onRangeStart`, API 26 and up; none before).

## 0.0.1

* Mira's ear and voice: the device's recognizer and voices on Android, and the product's speech service through a voice detector.
