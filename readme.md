# 90 Seconds

## Demo

![15 second demo](animation.gif)

## Running

```
Apple could not verify “90 seconds.app” is free of malware that may harm your Mac or compromise your privacy.
```

Now you have three choices:

1. Give up 😊
2. Download and built it yourself (see instructions below)
3. Tell MacOS to ignore this and run the app anyway.

On the last option, do this:

```bash
# if in Applications
xattr -dr com.apple.quarantine "/Applications/90 seconds.app"

# if in downloads
xattr -dr com.apple.quarantine ~/Downloads/90\ seconds.app
```


## Internal workflow

```mermaid
flowchart LR
    countdown["Count down from play duration"] --> fadeOut["Fade out over the final two seconds"]
    fadeOut --> nextTrack["Send Next Track at zero volume"]
    nextTrack --> fadeIn["Fade back to the saved volume"]
    fadeIn --> countdown
```

## Debugging

Go to the application menu -> View -> "Enable debugging window"

```bash
# Deep dive logging
/usr/bin/log stream --level info --predicate 'process == "90 seconds"'
```

## Building

In order to build, you need Apples official `Xcode` tool installed.

Open the terminal.app and do the following:

```bash
# Clone the repository
cd ~/Desktop
git clone https://github.com/triplestepab/90seconds.git

# Switch folder
cd 90seconds

# Create the application inside the "dist" folder (this will output a _lot_ of information)
./build.sh

# The build succeeds with the following message
Successfully built /Users/<your-username>/Desktop/90seconds/dist/90 seconds.app
```

Next open the Finder and go to `~/Desktop/90seconds/dist`
