<p align="center">
  <img src="BlinkMore/AppIcon.svg" width="128" alt="Stonegaze app icon">
</p>

<h1 align="center">Stonegaze</h1>

Stonegaze is an open source macOS menu bar app that helps reduce eye strain. It watches your eyes with the camera and fades the screen when you stare at it for too long without blinking. Blink, and the screen comes back.

It is based on [BlinkMoreFree](https://github.com/oxremy/BlinkMore) by oxremy.

## Requirements

- macOS 14 (Sonoma) or later
- A camera with a view of your eyes, built in or external

## Install

You need a Mac with Apple silicon.

1. Download the disk image from the [latest release](https://github.com/AlbertoFabbri93/Stonegaze/releases/latest) and open it.
2. Drag Stonegaze to the Applications folder.
3. Open Stonegaze. macOS will block it the first time, because the app is not notarized by Apple.
4. Go to **System Settings > Privacy & Security**, scroll down and click **Open Anyway**.
5. Allow camera access when asked.

### Build it yourself

You need the Xcode command line tools, but not Xcode itself:

```bash
xcode-select --install   # only if the tools are missing
./build.sh
open build/Stonegaze.app
```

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

Stonegaze is created by [AlbertoFabbri93](https://github.com/AlbertoFabbri93).

Released under the [MIT License](LICENSE.md).
