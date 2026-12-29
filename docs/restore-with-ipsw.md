# Restore an iPhone, iPad or Mac with an IPSW file

An IPSW file has the complete system of a device in it. When you restore an iPhone, the Finder usually downloads this file by itself. It's better to have your own if you want to restore several devices, if the download in the Finder keeps failing, or if you need a version other than the newest.

![The versions for an iPhone: two can be installed, and four can't any more](images/ipsw-light.webp#gh-light-mode-only)
![The versions for an iPhone: two can be installed, and four can't any more](images/ipsw-dark.webp#gh-dark-mode-only)

## Get the right file

1. [Install Downloader for Mac](installation.md), choose **ipsw.me** in the sidebar, and pick the device. The search takes a name, such as *iPhone 15*, or a model, such as *iPhone15,4*. If you have a Mac with Apple silicon, it's at the top under **Mac**.
2. Click **Download** next to a version under **Can be installed**.

On an iPhone or iPad, the name of the model is under **Settings > General > About**.

### Why some versions can't be installed

Before a device installs a version, it asks Apple for a signature. For an iPhone or iPad, Apple usually gives it only to the newest one or two. Macs still get it for nearly all versions, but virtual machines don't. No app can get around that.

## Restore an iPhone or iPad

**This erases everything on the device.** Make a backup first, and turn off **Find My** in its settings.

1. Connect the device to your Mac, and select it in the sidebar of the Finder. If the device asks, tap **Trust**.
2. Hold the **Option** key, and click **Restore iPhone…** or **Restore iPad…**.
3. Choose the file, and confirm.

If the device doesn't start any more, put it into recovery mode first. Apple explains which buttons to press for an [iPhone](https://support.apple.com/118106) and for an [iPad](https://support.apple.com/108925).

A backup from a newer version doesn't fit an older one. So before you leave a beta, make sure that you have a backup from before.

## Restore a Mac

This is for Macs with Apple silicon that don't start any more. You need a second Mac with macOS 14 or later, and a USB-C cable that is made for data, but not one for Thunderbolt 3.

1. Connect the two Macs, and put the broken one into DFU mode. For each model, Apple has [the port and the keys](https://support.apple.com/108900).
2. The Finder on the other Mac shows it. Click **Revive Mac** first. That repairs it without erasing anything.
3. If that doesn't help, hold the **Option** key, click **Restore Mac…**, and choose the file. **This erases the Mac.**

If the Mac still starts, a [macOS installer](download-macos-installer.md) is easier, and your files stay.

## Other devices

- **Virtual machines:** apps such as UTM set up macOS with the file under **Virtual Machines**.
- **Macs with a T2 chip:** the file only has the system of that chip in it, not macOS.
- **Apple Watch, the first HomePod and Apple TV 4K** have no files. Apple updates them only over the air.

## Questions

### Is this safe?

The files come straight from Apple, and the app compares them with their checksums. The device also checks Apple's signature by itself, so it refuses a file that someone has changed. The list of versions is kept by [ipsw.me](https://ipsw.me), which learns the models you look at.

### Can I go back to an older iOS?

Only to a version that Apple still signs. That is usually the one right before the newest, for a few days or weeks. The app shows you which ones they are.

### Why is the file so big?

It has the whole system in it, not only what changed. For an iPhone, that's about 14 GB today, and for a Mac more than 20 GB. The app [picks up where it stopped](resume-download-on-mac.md) if the download gets interrupted.
