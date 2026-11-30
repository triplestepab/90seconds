# Changelog

## 2026-11-30

### Added

- Display the current song title and artist over the countdown when system Now Playing metadata is available. Show a spinner while changing tracks.
- Observe the system player's playback state and track changes. While automatic track changes are enabled, playback starts the timer, external skips reset it, and pausing resets it to the full configured duration. Resume playback to start a fresh countdown.
- Add a permission dialog with **Request Permission**, **Open System Settings**, and **Dismiss** actions. Remember dismissal across launches and show the dialog again if previously granted access is lost.
- Check media-control access at startup and when the app becomes active. Request missing permission at startup unless the dialog was dismissed; keep a Request Permission button available afterward.
- Allow exact play-duration entry alongside the slider. The field does not take focus automatically; clicking outside it or leaving the window commits the edit and releases focus.

### Changed

- Count down remaining seconds instead of showing elapsed time in minutes and seconds. Use oversized, centered digits with a small “s” that follows the last digit.
- Color countdowns of seven seconds or longer: green above 90% remaining, a gradual green-to-red transition between 90% and 10%, and red at 10% and below. Use muted colors adapted to light and dark mode, with digit shadows and a subtle panel border and shadow.
- Separate the player's **Play/Pause** control from **Stop timer** and **Resume timer**. Stopping the timer leaves music playing and prevents external playback changes from restarting automatic skipping until the timer is resumed.
- Keep Previous and Next available for the current player when the timer is stopped. Recognize app-initiated track changes so their metadata updates do not reset the countdown again.
- Allow play-duration changes during playback; apply the new value when the next round begins.
- Update the countdown immediately for app-initiated Play/Pause. Process external playback-state changes without the track-metadata debounce and monitor playback state every 250 milliseconds.
- Update accessibility labels and diagnostic messages to describe remaining seconds.

### Removed

- Remove the gap-duration control and timed pause between tracks. After fading out, advance directly to the next track and fade back to the saved volume.

### Build and documentation

- Compile and bundle the system metadata bridge as part of the normal Xcode app build. Include documentation for its private MediaRemote API integration.
- Print the generated version at the start of `build.sh` and again after a successful build, signing, and verification.
- Update the README workflow diagram for the countdown and direct track-change loop.
