# Changelog

## 2026-11-30

### Added

- Clear media-control permission instructions with **Request Permission**, **Open System Settings**, and **Dismiss** actions.
- Native macOS permission requests on startup when access is missing and the notice has not been dismissed. A Request Permission button remains available after dismissal.
- Permission checks at startup and when the app becomes active. Dismissal is remembered across launches and resets if previously granted access is lost.
- Magnetic snapping around **90 seconds** on the Play duration slider.
- Soft digit shadows and a subtle timer-panel border and shadow, with colors adapted for light and dark mode.

### Changed

- Play and gap timers now count down from their configured durations to zero instead of counting elapsed time.
- Replaced the minutes-and-seconds display with oversized, centered seconds digits and a small “s” aligned with the duration values.
- Countdown numbers stay green above 90% remaining, gradually fade from green to red between 90% and 10%, and stay red at 10% and below. Counters configured for less than 11 seconds remain uncolored.
- Replaced neon colors with a muted green-to-coral palette.
- Play and gap durations can be edited during playback. Both values take effect together at the start of the next round; the current round keeps its original settings.
- Updated accessibility labels and diagnostic messages to describe remaining seconds.

### Fixed

- Start is available when no audio is playing and sends the system media playback command before starting the timer. Starting while audio is already playing does not toggle playback off.
- Previous and Next are enabled after Start during the play phase, and disabled before Start, during gaps, and after Stop.
- Opening System Settings no longer permanently dismisses the permission notice. Only the explicit Dismiss action saves that preference.
