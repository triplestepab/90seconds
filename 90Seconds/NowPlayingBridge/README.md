# System Now Playing metadata

This read-only bridge streams the active system media player's title, artist, track identifier, playing state, and process ID as newline-delimited JSON. The Swift app displays song information over the countdown and uses playback changes to synchronize its timer.

Apple's public [Now Playing framework](https://developer.apple.com/documentation/nowplaying) publishes an app's own media sessions. Reading another player's metadata requires the private MediaRemote framework. This small bridge loads MediaRemote dynamically from a library hosted by the system Perl interpreter, using the interoperability technique documented by [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter). It does not include that project's source or require a runtime download.

The helper requests an initial snapshot and listens for metadata, playback-state, and player changes. Playback state is also checked every 250 milliseconds and published immediately using cached track information; complete metadata is refreshed every two seconds as a fallback. It suppresses duplicate updates and ends when the app terminates it. The helper itself does not send playback commands or change the active player.

The normal Xcode build compiles the library for the app's target architectures and bundles it with the Perl launcher. There is no separate build script or build command for the helper. The bridge uses a private system API and may need updates after macOS changes; failure leaves the countdown and playback controls available.
