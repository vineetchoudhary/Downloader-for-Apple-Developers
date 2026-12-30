<p align="center"><img src="docs/images/icon.png" width="128" alt=""></p>
<h1 align="center">Downloader for Mac</h1>
<p align="center">A fast and simple download manager for your Mac, powered by <a href="https://aria2.github.io">aria2</a>.<br>Formerly known as Downloader for Apple Developers.</p>
<p align="center">
  <a href="https://github.com/sponsors/vineetchoudhary"><img src="https://img.shields.io/badge/Sponsor%20on%20GitHub-EA4AAA?style=for-the-badge&logo=github&logoColor=white" alt="Sponsor on GitHub"></a>
  <a href="https://buymeacoffee.com/vineetchoudhary"><img src="https://img.shields.io/badge/Buy%20me%20a%20coffee-FFDD00?style=for-the-badge&logo=buy-me-a-coffee&logoColor=black" alt="Buy me a coffee"></a>
  <a href="https://github.com/vineetchoudhary/Downloader-for-Mac/releases/latest"><img src="https://img.shields.io/github/v/release/vineetchoudhary/Downloader-for-Mac?style=for-the-badge&logo=apple&logoColor=white&label=release" alt="Latest release"></a>
  <a href="https://github.com/vineetchoudhary/Downloader-for-Mac/releases"><img src="https://img.shields.io/github/downloads/vineetchoudhary/Downloader-for-Mac/total?style=for-the-badge&logo=github&logoColor=white&label=downloads" alt="Downloads"></a>
</p>

<p align="center">
  <a href="https://downloader-for-mac.dioss.org"><b>Website</b></a> ·
  <a href="https://downloader-for-mac.dioss.org/features/">Features</a> ·
  <a href="https://downloader-for-mac.dioss.org/installation/">Installation</a> ·
  <a href="https://downloader-for-mac.dioss.org/usage/">Using the app</a> ·
  <a href="https://downloader-for-mac.dioss.org/troubleshooting/">Troubleshooting</a>
</p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/downloads-dark.webp">
  <img src="docs/images/downloads-light.webp" alt="The list of downloads: two running, one waiting for a sign-in, one paused and two finished">
</picture>

## Install

1. Download the zip from the [latest release](https://github.com/vineetchoudhary/Downloader-for-Mac/releases/latest).
2. Open it, and move **Downloader for Mac** to your Applications folder.

Or use [Homebrew](https://brew.sh):

```bash
brew tap vineetchoudhary/downloader https://github.com/vineetchoudhary/Downloader-for-Mac
```

```bash
brew install --cask vineetchoudhary/downloader/downloader-for-mac
```

It needs macOS 26 or later and a Mac with Apple silicon. Intel Macs aren't supported. The app is notarized by Apple and keeps itself up to date.

**Coming from version 2?** It no longer opens, because its signing certificate was revoked. Please don't turn off your Mac's protection to get around that. Delete it and install the new version.

## What it does

- **Any link.** Paste one anywhere in the window, or drop it on the icon in the Dock. The download starts right away. For a shared link from Google Drive or Dropbox, you get the file, not the page around it.
- **Several files at once.** Paste the link of a Hugging Face model, a GitHub project, or a public folder in Amazon S3 or Google Cloud, and tick the files you want.
- **Every Xcode.** Pick a version from a list. The app checks Apple's signature and unpacks it.
- **Installers for macOS.** All versions that Apple offers, also for Intel Macs and for a bootable USB stick.
- **Linux for virtual machines.** The newest Ubuntu, Debian, Fedora and Kali for Apple silicon, each from those who make it.
- **Every Android Studio.** All versions for Apple silicon, from Google, with their checksums.
- **System files (IPSW).** Pick an iPhone, iPad, Mac, Apple TV or another device, and see which versions can still be installed on it.
- **Sites with a login.** Open Apple Developer, GitHub, Hugging Face or a site you add yourself, right inside the app. Sign in, and click the site's own download button.
- **Picks up where it stopped.** After a pause, a lost connection, a restart or an expired sign-in. When a site has an outage, the app tries again later. When a link has expired, give the download a new one.
- **Checks what arrives.** If a checksum is published for a file, the app compares it. You can also paste one yourself. A sign-in page is never saved in place of a file.
- **A list like in the Finder.** Select several downloads at once, search, preview a file with the space bar, or drag it into another app.
- **At hand in the menu bar.** See what is going on, pause, or paste a link without opening the window.
- **Your settings.** Folders for each site and each type of file, a schedule that limits the speed while you work, and many more options of aria2. Your Mac can go to sleep when everything is done. There is an action for Shortcuts and Spotlight, too.

[All features](https://downloader-for-mac.dioss.org/features/) are on the website.

## Good to know

- **Speed:** the app uses up to 16 connections per file. That helps a lot when a site limits each connection. When it doesn't, your internet connection sets the pace, as in any browser.
- **Guides:** [aria2 for Mac](https://downloader-for-mac.dioss.org/aria2-for-mac/), [Xcode without the App Store](https://downloader-for-mac.dioss.org/download-xcode/), [macOS installers](https://downloader-for-mac.dioss.org/download-macos-installer/), [restoring a device](https://downloader-for-mac.dioss.org/restore-with-ipsw/), [Hugging Face models](https://downloader-for-mac.dioss.org/download-hugging-face-models/), [IDM for Mac](https://downloader-for-mac.dioss.org/idm-for-mac/), [SHA-256 checksums](https://downloader-for-mac.dioss.org/check-sha256-on-mac/), [faster downloads](https://downloader-for-mac.dioss.org/faster-downloads-on-mac/) and [resuming a download](https://downloader-for-mac.dioss.org/resume-download-on-mac/).
- **Google sign-in** doesn't work inside the app, because Google blocks it in every app that isn't a full browser.
- **Privacy:** no analytics. The app talks to the sites you use, and to GitHub once a day to look for a new version, which you can turn off in Settings. The list of Xcode versions comes from [xcodereleases.com](https://xcodereleases.com). The one for system files comes from [ipsw.me](https://ipsw.me), which learns the models you look at. The one for macOS comes from Apple, the one for Linux from Ubuntu, Debian, Fedora and Kali, and the one for Android Studio from [JetBrains](https://plugins.jetbrains.com/docs/intellij/android-studio-releases-list.html).

## Build it yourself

Open `App/Downloader.xcodeproj` in Xcode 27 and press Run. The first build also builds aria2 from source, which takes a few minutes. If you use the app already, quit it first, because only one copy can run at a time.

After that, run the tests with `xcrun swift test --package-path Packages/DownloadKit`. How a release is made is explained at the top of [Tools/release.sh](Tools/release.sh). The [website](https://downloader-for-mac.dioss.org) is made from [docs](docs), and [mkdocs.yml](mkdocs.yml) says how to see it while writing.

## Help out

Bug reports and ideas are welcome as [issues](https://github.com/vineetchoudhary/Downloader-for-Mac/issues), and so are pull requests.

## Support

If Downloader for Mac has been useful to you, consider supporting its continued development.

<a href="https://github.com/sponsors/vineetchoudhary">
  <img src="https://img.shields.io/badge/Sponsor%20on%20GitHub-EA4AAA?style=for-the-badge&logo=github&logoColor=white" alt="Sponsor on GitHub" height="50">
</a>
&nbsp;
<a href="https://buymeacoffee.com/vineetchoudhary">
  <img src="https://img.shields.io/badge/Buy%20me%20a%20coffee-FFDD00?style=for-the-badge&logo=buy-me-a-coffee&logoColor=black" alt="Buy Me a Coffee" height="50">
</a>

Thank you for supporting open source! 🙏

## Thanks and licences

Special thanks to [Tatsuhiro Tsujikawa](https://github.com/tatsuhiro-t) and everyone who contributed to aria2.

Downloader for Mac is available under the [MIT license](LICENSE). The app contains these programs under their own licences, which also ship inside it:

- [aria2](https://github.com/aria2/aria2) 1.37.0, GPL 2.0 or later, unchanged and built by [Tools/build-aria2.sh](Tools/build-aria2.sh) from [this source](https://github.com/aria2/aria2/releases/download/release-1.37.0/aria2-1.37.0.tar.xz)
- [OpenSSL](https://www.openssl.org) 3.5.10, Apache 2.0
- [Sparkle](https://sparkle-project.org) 2.11.1, MIT
