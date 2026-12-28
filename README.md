<p align="center"><img src="images/icon.png" width="128" alt=""></p>
<h1 align="center">Downloader for Mac</h1>
<p align="center">A fast and simple download manager for your Mac, powered by <a href="https://aria2.github.io">aria2</a>.<br>Formerly known as Downloader for Apple Developers.</p>
<p align="center">
  <a href="https://github.com/vineetchoudhary/Downloader-for-Apple-Developers/releases/latest"><img src="https://img.shields.io/github/release/vineetchoudhary/Downloader-for-Apple-Developers.svg?style=flat-square" alt="Latest release"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-brightgreen.svg?style=flat-square" alt="MIT license"></a>
  <a href="https://paypal.me/vineetchoudhary/"><img src="https://img.shields.io/static/v1?logo=paypal&label=PayPal&message=Support&color=brightgreen&style=flat-square" alt="Support with PayPal"></a>
</p>

![The Downloads window](images/downloads.png)

## Install

1. Download the zip from the [latest release](https://github.com/vineetchoudhary/Downloader-for-Apple-Developers/releases/latest).
2. Open it, and move **Downloader for Mac** to your Applications folder.

It needs macOS 26 or later and a Mac with Apple silicon. Intel Macs aren't supported. The app is notarized by Apple and keeps itself up to date.

**Coming from version 2?** It no longer opens, because its signing certificate was revoked. Please don't turn off your Mac's protection to get around that. Delete it and install the new version.

## What it does

- **Any link.** Paste one anywhere in the window, or drop it there. The download starts right away.
- **Sites with a login.** Open Apple Developer, GitHub, Hugging Face or a site you add yourself, right inside the app. Sign in, and click the site's own download button.
- **Picks up where it stopped.** After a pause, a lost connection, a restart or an expired sign-in.
- **Checks what arrives.** Files from GitHub and Hugging Face are compared with their published checksum. A sign-in page is never saved in place of a file.
- **Your settings.** Download folder, speed limit, connections per file, and any other aria2 option.

## Good to know

- **Speed:** the app uses up to 16 connections per file. That helps a lot when a site limits each connection. When it doesn't, your internet connection sets the pace, as in any browser.
- **Google sign-in** doesn't work inside the app, because Google blocks it in every app that isn't a full browser.
- **Privacy:** no analytics. The app talks to the sites you use, and to GitHub: once a day to look for a new version, which you can turn off in Settings, and for the checksum of a GitHub file.

## Build it yourself

Open `App/Downloader.xcodeproj` in Xcode 27 and press Run. The first build also builds aria2 from source, which takes a few minutes.

After that, run the tests with `xcrun swift test --package-path Packages/DownloadKit`. How a release is made is explained at the top of [Tools/release.sh](Tools/release.sh).

## Help out

Bug reports and ideas are welcome as [issues](https://github.com/vineetchoudhary/Downloader-for-Apple-Developers/issues), and so are pull requests.

## Thanks and licences

Special thanks to [Tatsuhiro Tsujikawa](https://github.com/tatsuhiro-t) and everyone who contributed to aria2.

Downloader for Mac is available under the [MIT license](LICENSE). The app contains these programs under their own licences, which also ship inside it:

- [aria2](https://github.com/aria2/aria2) 1.37.0, GPL 2.0 or later, unchanged and built by [Tools/build-aria2.sh](Tools/build-aria2.sh) from [this source](https://github.com/aria2/aria2/releases/download/release-1.37.0/aria2-1.37.0.tar.xz)
- [OpenSSL](https://www.openssl.org) 3.5.10, Apache 2.0
- [Sparkle](https://sparkle-project.org) 2.11.1, MIT
