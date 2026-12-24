<img src="docs/icon.png" width="112" alt="Glide app icon">

# Glide

Adjust your Mac's brightness and volume from the trackpad.

Hold the **right Command** key and slide one finger up or down:

| Trackpad edge | Controls |
|---|---|
| Left | Brightness |
| Right | Volume |

Glide is free and open source, made by [Primexa Labs](https://www.primexa.tech/labs).

**[Download for Mac](https://github.com/primexa-labs/glide/releases/latest/download/Glide.zip)** (macOS 13 or later, Apple silicon and Intel)

## Install

Open `Glide.zip` and move **Glide** to your Applications folder. Your Mac will block it the first time.

**Why?** Apple charges developers a yearly fee to register. We made Glide free for the community, so we skipped the fee and put all the code online for anyone to check. You only need to allow it once.

![Click Done on the warning, go to Privacy & Security in System Settings, then click Open Anyway](docs/first-open.png)

1. **Open Glide and click Done.** Don't click Move to Bin, because that deletes it.
2. **Go to Privacy & Security.** Open System Settings and find it in the list on the left.
3. **Click Open Anyway.** Scroll down to find it, then enter your Mac password. Glide will open.

If you'd rather not approve it, you can read the code here and build it yourself.

## Permissions and privacy

- Glide has no network code. It collects nothing and sends nothing.
- It checks whether right Command is held. It doesn't record what you type.
- Accessibility access is **optional**. It only keeps the cursor still while you slide.

## Good to know

- Tested on Apple silicon. The Intel version builds, but hasn't been tried on an Intel Mac yet.
- Brightness may not work on external monitors.
- Some HDMI and external audio devices have a fixed volume.
- Glide uses private Apple interfaces to read the trackpad and set brightness, so a future macOS update could break it.

Found a problem? [Open an issue](https://github.com/primexa-labs/glide/issues) with your Mac model and macOS version.

## Uninstall

Open Glide, turn off **Open at login**, click **Quit Glide**, then move the app to the Trash.

## Build it yourself

You need Apple's Command Line Tools (`xcode-select --install`).

```sh
git clone https://github.com/primexa-labs/glide.git
cd glide
./build.command
```

This creates `Glide.app` in the same folder.

## Licence

[MIT](LICENSE)
