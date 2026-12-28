<img src="docs/icon.png" width="112" alt="Glide app icon">

# Glide

Control your Mac's brightness, volume and music from the trackpad.

Hold the **left Command** key and use one finger:

| Gesture | What it does |
|---|---|
| Slide the left edge | Brightness |
| Slide the right edge | Adjust the selected volume |
| Tap the right edge below the top corner | Cycle through Mac and available audio apps |
| Hold the right edge for about half a second | Return to Mac volume |
| Tap the top left corner | Previous track |
| Tap the top right corner | Next track |
| Tap the top centre | Play or pause the selected app, or use macOS playback controls when Mac is selected |
| Slide the top centre | Move through the song (Spotify and Apple Music) |

Glide is free and open source, made by [Primexa Labs](https://www.primexa.tech/labs).

**[Download for Mac](https://github.com/primexa-labs/glide/releases/latest/download/Glide.zip)** (macOS 13 or later, Apple silicon and Intel)

## App volume in 3.7

On **macOS 14.2 or later**, start playing audio, hold left Command and tap the right edge to select an app. Keep holding Command and slide up or down on that edge. The selector stays visible between taps and fades after you release Command. The selection lasts until you change it or restart Glide. On macOS 13 through 14.1, use the right edge for Mac volume.

Spotify and Apple Music use their own volume controls. Other compatible apps use local audio processing and require a supported stereo output. The browser volume applies to the whole browser.

For play/pause, Glide targets Spotify, Apple Music or Chrome directly. Chrome chooses its active media session, which can be in a background tab. Other apps need one accessible playback button in their main window. If playback is unavailable, start the media in the app first. Previous and next use the system player. Seeking works with Spotify and Apple Music independently of volume selection.

## Install

Open `Glide.zip` and move **Glide** to your Applications folder. Glide is ad hoc signed and isn't notarized. macOS may block it on first launch.

**Why?** Apple charges developers a yearly fee to register. We made Glide free for the community, so we skipped the fee and put all the code online for anyone to check. Updates may require approval again.

![Click Done on the warning, go to Privacy & Security in System Settings, then click Open Anyway](docs/first-open.png)

1. **Open Glide and click Done.** Don't click Move to Bin, because that deletes it.
2. **Go to Privacy & Security.** Open System Settings and find it in the list on the left.
3. **Click Open Anyway.** Scroll down to find it, then enter your Mac password. Glide will open.

If you'd rather not approve it, you can read the code here and build it yourself.

## Permissions and privacy

- Glide has no network code. It collects nothing and sends nothing.
- It checks whether left Command is held. It doesn't record what you type.
- Optional Accessibility access keeps the cursor still, supports playback buttons in other apps and provides a fallback for system media keys.
- macOS may request Automation permission for Spotify or Music to adjust volume, toggle playback or seek.
- For other apps, macOS may request system audio recording access. Glide processes the selected app’s audio locally to adjust its level. It does not save or transmit audio.

## Good to know

- Tested on Apple silicon. The Intel version builds, but hasn't been tried on an Intel Mac yet.
- Updating from 3.3? The key is now **left** Command, not right.
- Brightness may not work on external monitors.
- Some HDMI and external audio devices have a fixed volume.
- Glide uses private Apple interfaces to read the trackpad, set brightness and control music, so a future macOS update could break it.

Found a problem? [Open an issue](https://github.com/primexa-labs/glide/issues) with your Mac model and macOS version.

## Uninstall

Open Glide, turn off **Open at login**, click **Quit Glide**, then move the app to the Trash.

## Build it yourself

Use recent Apple Command Line Tools with the macOS 14.2 SDK or later (`xcode-select --install`).

```sh
git clone https://github.com/primexa-labs/glide.git
cd glide
./build.command
```

This creates `Glide.app` in the same folder.

## Licence

[MIT](LICENSE). The music in `docs/music` plays in the demo on our website. It is original and covered by the same licence.
