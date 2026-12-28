---
title: Download manager for Mac with aria2
description: Free and open-source download manager for Mac, powered by aria2. Paste any link, or sign in to Apple Developer, GitHub, Hugging Face and other sites.
hide:
  - navigation
  - toc
---

<div class="hero" markdown>
<div class="hero-text" markdown>

# Fast downloads, even behind a login

Paste a link, and aria2 fetches the file over up to 16 connections. For sites like Apple Developer, sign in inside the app and click the download there.

[:material-apple: Download for Mac](https://github.com/vineetchoudhary/Downloader-for-Mac/releases/latest){ .md-button .md-button--primary .download }
[How it works](usage.md){ .md-button }

macOS&nbsp;26&nbsp;or&nbsp;later · Apple&nbsp;silicon · Free&nbsp;and&nbsp;open&nbsp;source
{ .small-print }

</div>
<figure markdown>

![The list of downloads: two running, one waiting for a sign-in, one paused and two finished](images/downloads-light.webp#only-light){ width=980 height=640 loading=lazy }
![The list of downloads: two running, one waiting for a sign-in, one paused and two finished](images/downloads-dark.webp#only-dark){ width=980 height=640 loading=lazy }

</figure>
</div>

## Links, logins and big files { .center }

<div class="grid cards jobs" markdown>

-   :material-link-variant:{ .lg } __Any link__

    Paste it anywhere in the window, or drop it there. For a Hugging Face model or a GitHub project, tick the files you want.

    [Using the app](usage.md) · [Several files](usage.md#several-files-at-once)

-   :material-account-key:{ .lg } __Sites with a login__

    Open GitHub, Hugging Face or a site you add, right inside the app, and sign in there. For Xcode, and for the system of an iPhone, iPad or Mac, pick a version from a list.

    [How it works](sites.md) · [Xcode](download-xcode.md) · [Restore a device](sites.md#restore-a-device)

-   :material-check-decagram:{ .lg } __The whole file__

    Downloads carry on after a pause, a lost connection, a restart or an expired sign-in. The app compares files with their published checksums, and checks Apple's signature on Xcode.

    [When one stops](usage.md#when-a-download-stops) · [Checksums](usage.md#checksums)

</div>

## Quick installation { .center }

<div class="steps" markdown>

[:material-apple: Download for Mac](https://github.com/vineetchoudhary/Downloader-for-Mac/releases/latest){ .md-button .md-button--primary .download }

1. Open the zip, and move **Downloader for Mac** to your Applications folder.
2. Open the app, and paste a link with ⌘V.
3. For a site with a login, choose it in the sidebar and sign in.

</div>

[Installation, updates and version 2 :material-arrow-right:](installation.md){ .more }

Do you use Homebrew? [Two commands](installation.md#with-homebrew) are enough.
{ .center }

## Set it up once { .center }

Choose where files go, how many come at once, and how fast. A schedule keeps your connection free while you work. New versions install with a click.

<div class="panels" markdown>
<figure class="panel" style="--shape: 480 / 552" markdown>

![The general settings: folder, notifications, downloads at once, connections per file and speed limit](images/settings-light.webp#only-light){ width=480 height=552 loading=lazy }
![The general settings: folder, notifications, downloads at once, connections per file and speed limit](images/settings-dark.webp#only-dark){ width=480 height=552 loading=lazy }

</figure>
<figure class="panel" style="--shape: 480 / 393" markdown>

![The schedule: from 8:00 AM to 6:00 PM on weekdays, limit the speed to 2 MB/s](images/schedule-light.webp#only-light){ width=480 height=393 loading=lazy }
![The schedule: from 8:00 AM to 6:00 PM on weekdays, limit the speed to 2 MB/s](images/schedule-dark.webp#only-dark){ width=480 height=393 loading=lazy }

</figure>
<figure class="panel" style="--shape: 570 / 402" markdown>

![A new version, with what is new in it](images/update-light.webp#only-light){ width=570 height=402 loading=lazy }
![A new version, with what is new in it](images/update-dark.webp#only-dark){ width=570 height=402 loading=lazy }

</figure>
</div>

[All settings :material-arrow-right:](settings.md){ .more }

## Guides { .center }

<div class="grid cards jobs two" markdown>

-   :material-console-line:{ .lg } __aria2 for Mac__

    Install it with Homebrew, use 16 connections the right way, or get it with a window.

    [aria2 on a Mac](aria2-for-mac.md)

-   :material-hammer:{ .lg } __Xcode__

    Get any version from Apple's download page with a free Apple Account, without the App Store.

    [Download Xcode](download-xcode.md)

-   :material-speedometer:{ .lg } __Faster downloads__

    Find out if your connection or the site is slow, and when more connections help.

    [Speed up downloads](faster-downloads-on-mac.md)

-   :material-restart:{ .lg } __Interrupted downloads__

    Continue them in Safari, Chrome, the Terminal or the app, instead of starting from zero.

    [Resume a download](resume-download-on-mac.md)

</div>

<div class="grid cards facts" markdown>

-   __Private.__ No analytics. The app talks to the sites you use, to GitHub for updates, and to [two others](sites.md#built-in-sites) for the lists of Xcode versions and system files.

-   __Notarized.__ Apple has scanned every version for malware. An update is only installed if it has this project's signature.

-   __Open source.__ Free, under the [MIT license](https://github.com/vineetchoudhary/Downloader-for-Mac/blob/master/LICENSE). You can [report an issue](https://github.com/vineetchoudhary/Downloader-for-Mac/issues).

</div>

The downloads in these pictures are examples.
{ .small-print }
