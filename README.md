# Stonegaze

Stonegaze is an open source macOS menu bar app that helps reduce eye strain. It watches your eyes with the camera and fades the screen when you stare at it for too long without blinking. Blink, and the screen comes back.

It is based on [BlinkMoreFree](https://github.com/oxremy/BlinkMore) by oxremy.

## Requirements

- macOS 14 (Sonoma) or later
- A camera with a view of your eyes, built in or external

## Install

Build it on your Mac with the Xcode command line tools (Xcode itself is not needed):

```bash
xcode-select --install   # only if the tools are missing
./build.sh
open build/Stonegaze.app
```

Successful runs of the [Build workflow](https://github.com/AlbertoFabbri93/BlinkMore/actions/workflows/build.yml) also have a `Stonegaze.zip` to download, for Apple silicon Macs. It is not signed with an Apple developer certificate, so macOS may block it until you allow it in System Settings.

The `BlinkMoreFree` disk images in this repository contain the original app, not Stonegaze.

## Menu bar icon

- **Open eye:** tracking is on and your eyes are open.
- **Closed eye:** tracking is on, but your eyes are closed or not detected.
- **Crossed-out eye:** tracking is off. This also happens by itself if the screen stays fully faded for 6 seconds.

## Privacy

Everything happens on your Mac. No data leaves your device or is kept after you close the app, apart from your settings. No accounts or personal information needed.

## Tips

- Make sure the camera has a clear view of your eyes. Reflections on glasses can get in the way at certain angles.
- Consider the angle of the camera. Blink detection may not work at extreme angles, such as lying in bed with the Mac on your lap.
- Stonegaze is best for text-heavy tasks like reading. Eye tracking uses a good amount of power.

## Credits

The original app was made by [oxremy](https://github.com/oxremy) and AI (Grok/Claude). You can support them by [buying them a coffee](https://www.buymeacoffee.com/oxremy) or getting [BlinkMore](http://oxremy.github.io/BuyBlinkMore/), their paid version, which turns eye tracking on and off based on the app you are using.

Stonegaze is modified by [AlbertoFabbri93](https://github.com/AlbertoFabbri93).

Released under the [MIT License](LICENSE.md).
