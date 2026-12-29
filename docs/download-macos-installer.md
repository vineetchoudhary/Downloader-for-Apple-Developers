# Download the full macOS installer

To keep one Mac up to date, Software Update is all you need. The full installer is for everything else: several Macs, an older version, or a bootable USB stick. Apple offers installers from macOS Big Sur to the newest beta. Each is a single file of 12 to 19 GB.

![The installers for macOS, each with its build, date and size](images/macos-light.webp#gh-light-mode-only)
![The installers for macOS, each with its build, date and size](images/macos-dark.webp#gh-dark-mode-only)

## Download it

1. [Install Downloader for Mac](installation.md), and choose **macOS Installers** in the sidebar.
2. Find your version, and click **Download**. The search field takes a name, a version or a build, such as *Sequoia*, *26.7* or *25G450*.
3. When everything is here, the app compares it with Apple's checksums, and says **Checksum verified**. Then [open the file](#what-to-do-with-the-pkg-file).

You don't need an Apple Account. With files of this size, it helps that the app [continues after an interruption](usage.md#when-a-download-stops).

### With the Terminal

macOS has a command for it, too. This lists the versions that fit your Mac:

```bash
softwareupdate --list-full-installers
```

And this one downloads a version, straight into your Applications folder:

```bash
softwareupdate --fetch-full-installer --full-installer-version 26.7.5
```

It only offers what runs on the Mac you're using. In the app, you can also get an installer for another Mac.

## Choose the right version

| macOS | Runs on |
|---|---|
| 27 Golden Gate | Macs with Apple silicon |
| 26 Tahoe | Macs with Apple silicon, and a few Intel Macs from 2019 and 2020. It's the last version for them. |
| 15 Sequoia and older | Both, depending on the model |

Apple lists the [models for each version](https://support.apple.com/102662). No Mac runs a macOS that is older than the one it came with.

Three remarks in the app's list help you to choose:

- **Also for Intel Macs** is on every installer that has a version for them.
- **Only for a few new Macs:** Apple made this build for models that had just come out. All others need the one without this remark.
- **Beta** is a test version of what comes next. Don't use it on a Mac that you depend on.

## What to do with the .pkg file

What you download is a package. It doesn't install macOS, and a USB stick can't be made from it directly. It only puts the real installer on your Mac, which is an app:

1. Double-click the `.pkg` file, in the Finder or in the list of the app, and follow the steps. macOS asks for your password.
2. In your Applications folder, there is now an app such as *Install macOS Tahoe*.

If the file is on the same disk as your Applications folder, this takes hardly any extra space. After that, you can delete the `.pkg` file.

| What you want | What you need |
|---|---|
| Install macOS on this Mac | The app. Make a backup, then open it. |
| Make a bootable USB stick | The app. The command for it is inside. |
| Keep it for later, or for another Mac | The `.pkg` file is enough. |

You can open the package on any Mac. Whether the version fits only matters once you install it.

## Make a bootable USB stick

A Mac can start from such a stick and install macOS from there. That helps with several Macs, or when nothing else works. A stick with 32 GB is enough for every version. **Everything on it gets erased.**

1. Open the `.pkg` file, so that [the app](#what-to-do-with-the-pkg-file) is in your Applications folder.
2. Connect the stick, and name it *MyVolume* in the Finder.
3. Enter this in the Terminal, with the name of your version. This is the one for macOS Tahoe:

    ```bash
    sudo /Applications/Install\ macOS\ Tahoe.app/Contents/Resources/createinstallmedia --volume /Volumes/MyVolume
    ```

4. Enter your password, and confirm with *Y*. It's done when the Terminal says that the install media is now available.

To use it, shut down the other Mac and connect the stick:

- **With Apple silicon:** hold the power button until the startup options appear. Then choose the stick, and click **Continue**.
- **With an Intel processor:** turn the Mac on, and hold **Option** right away until you see the stick.

The Mac has to be online while it installs. Apple describes [every step](https://support.apple.com/101578), and has the command for each version.

## Installer or system file?

Apple also has system files (IPSW) for Macs with Apple silicon. They do something else:

| | Installer | System file (IPSW) |
|---|---|---|
| Use it when | the Mac still starts | the Mac doesn't start any more, or should be like new |
| Your files | stay | get erased |
| Intel Macs | yes | no |
| Second Mac | not needed | needed |

How that works is under [Restore an iPhone, iPad or Mac](restore-with-ipsw.md).

## Questions

### Does the file really come from Apple?

Yes. The app reads the same list that Software Update uses, and downloads from the same server. You can check it yourself in the Terminal. Type this, add a space, drag the file into the window, and press Return:

```bash
pkgutil --check-signature
```

It should say **signed Apple Software**.

### Can I go back to an older version?

Not by opening the installer, because it refuses to replace a newer macOS. Make a USB stick with the older version, start from it, and erase the disk in Disk Utility before you install. Your files are gone then, so make a backup. A backup by Time Machine from the newer version may not fit the older one, so copy your most important files by hand as well.

### Why isn't my version in the list?

The list is Apple's, and Apple takes old versions off it. Older ones than Big Sur are only in the App Store or on [Apple's page](https://support.apple.com/102662).
