# Installation

Downloader for Mac needs macOS 26 or later and a Mac with Apple silicon. Intel Macs aren't supported.

## Install the app

1. Download the zip from the [latest release](https://github.com/vineetchoudhary/Downloader-for-Mac/releases/latest).
2. Open it, and move **Downloader for Mac** to your Applications folder.
3. Open the app. The first time, macOS asks whether you want to open an app from the internet.

With your first download, macOS also asks for access to your Downloads folder. That's where files are saved, unless you choose [another folder](settings.md#general).

### With Homebrew

If you use [Homebrew](https://brew.sh), two commands are enough:

```bash
brew tap vineetchoudhary/downloader https://github.com/vineetchoudhary/Downloader-for-Mac
```

```bash
brew install --cask vineetchoudhary/downloader/downloader-for-mac
```

The first one adds this project to Homebrew. You need it only once. After that, the app keeps itself up to date.

## Updates

Once a day, the app looks for a new version on GitHub. It shows what's new, and installs it when you click **Install Update**. Downloads that are running carry on afterwards.

![The window that offers a new version and shows what is new in it](images/update-light.webp#gh-light-mode-only)
![The window that offers a new version and shows what is new in it](images/update-dark.webp#gh-dark-mode-only)

- To look right away, choose **Downloader for Mac > Check for Updates…** in the menu bar.
- To turn the daily check off, open the [settings](settings.md#general) and switch off **Look for new versions of this app**.

The app refuses an update that doesn't have this project's signature.

## Coming from version 2

Version 2 was called *Downloader for Apple Developers*. It no longer opens, because its signing certificate was revoked. Delete it, and install the new version. Your downloaded files stay where they are.

Please don't turn off your Mac's protection to open version 2. Older guides also show an install command that uses `xcdownloader.com`. Don't run it, because that address is no longer part of this project.

## Remove the app

Quit the app, and move it to the Trash. If you installed it with Homebrew, use `brew uninstall --cask vineetchoudhary/downloader/downloader-for-mac` instead. To delete its data too, open your Library folder: in the Finder, hold ⌥ and choose **Go > Library**. Then move these to the Trash:

- `Application Support/io.github.vineetchoudhary.Downloader`: the list of downloads, and the sites you added
- `WebKit/io.github.vineetchoudhary.Downloader`: your sign-ins
- `Preferences/io.github.vineetchoudhary.Downloader.plist`: your settings
- `Caches/io.github.vineetchoudhary.Downloader` and the entries with that name in `HTTPStorages`
