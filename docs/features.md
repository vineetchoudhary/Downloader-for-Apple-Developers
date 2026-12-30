---
title: "Free Mac download manager: all features"
description: Resume downloads, limit the speed, sort files into folders, verify checksums, and let your Mac sleep when everything is done. Free and open source.
template: tour.html
hide:
  - navigation
  - toc
---

<div class="hero" markdown>
<div class="hero-text" markdown>

# A Mac download manager that <span class="filling">finishes what it&nbsp;starts</span>

Paste a link and walk away. The app fetches the file over up to 16 connections, carries on after an interruption, and checks what has arrived.

[:material-apple: Download for Mac](https://github.com/vineetchoudhary/Downloader-for-Mac/releases/latest){ .md-button .md-button--primary .download }

macOS&nbsp;26&nbsp;or&nbsp;later&nbsp;· Apple&nbsp;silicon&nbsp;· Free&nbsp;and&nbsp;open&nbsp;source
{ .small-print }

</div>
</div>

<div class="story" id="links" markdown>

{demo links}

<div class="captions" markdown>
<section markdown>
<figure class="small" markdown>

![The app's list of downloads. The file behind a pasted link is on its way, with its speed and the time that is left.](images/small-link-light.webp#only-light){ width=720 height=600 loading=lazy }
![The app's list of downloads. The file behind a pasted link is on its way, with its speed and the time that is left.](images/small-link-dark.webp#only-dark){ width=720 height=600 loading=lazy }

</figure>
<div class="caption" markdown>

### Paste any link { #any-link .feature }

The app asks the site what is behind it. A file starts right away, and lands in your Downloads folder.

[Download a link](usage.md#download-a-link){ .go }

</div>
</section>
<section markdown>
<figure class="small" markdown>

![The files of a model on Hugging Face in a list. Three of the eight are ticked.](images/small-files-light.webp#only-light){ width=720 height=600 loading=lazy }
![The files of a model on Hugging Face in a list. Three of the eight are ticked.](images/small-files-dark.webp#only-dark){ width=720 height=600 loading=lazy }

</figure>
<div class="caption" markdown>

### Download many files at once { #several-files .feature }

A [model on Hugging Face](download-hugging-face-models.md) or a project on GitHub has many files. Tick the ones you want.

[Choose files](usage.md#several-files-at-once){ .go }

</div>
</section>
<section markdown>
<figure class="small" markdown>

![The sign-in page of a university, open inside the app](images/small-login-light.webp#only-light){ width=720 height=600 loading=lazy }
![The sign-in page of a university, open inside the app](images/small-login-dark.webp#only-dark){ width=720 height=600 loading=lazy }

</figure>
<div class="caption" markdown>

### Get files behind a login { #logins .feature }

A sign-in page is never saved in place of your file. The site opens inside the app, and you sign in there.

[Sites with a login](sites.md){ .go }

</div>
</section>
<section markdown>
<figure class="small" markdown>

![The eight lectures that a page links to, all of them ticked](images/small-page-light.webp#only-light){ width=720 height=600 loading=lazy }
![The eight lectures that a page links to, all of them ticked](images/small-page-dark.webp#only-dark){ width=720 height=600 loading=lazy }

</figure>
<div class="caption" markdown>

### Collect all files on a page { #files-on-a-page .feature }

Slides, chapters, recordings: one button lists every file that a page links to.

[Files on a page](sites.md#sign-in-and-download){ .go }

</div>
</section>
</div>
</div>

<section class="part middle" markdown>

## Up to 16 connections for one file { #connections .feature }

Some sites limit how fast each connection is, but not how many you open. So the app fetches up to 16 parts of your file at the same time.
{ .lead }

{demo race}

We measured this with a file of 24 MB on our own test server, which allows 3 MB/s for each connection. If a site has no such limit, your internet connection sets the pace.
{ .fine }

[What makes a download fast](faster-downloads-on-mac.md){ .go }

</section>

<section class="part" markdown>

## You leave at six.<br>Your Mac does the rest. { #evening }

Two big downloads, one evening, and a few things that go wrong. Scroll, and watch the clock.
{ .lead }

<div class="evening" markdown>

{demo evening}

<div class="steps-of-evening" markdown>
<section data-time="17:48" markdown>

5:48 PM
{ .time }

### Limit the download speed while you work { #speed-limit .feature }

Both downloads share 2 MB/s, so your video call doesn't stutter.

[Set a limit](settings.md#general){ .go }

</section>
<section data-time="18:01" markdown>

6:01 PM
{ .time }

### Schedule downloads for after work { #schedule .feature }

At six, the limit is gone. You choose the hours, for every day or only for weekdays. Downloads can also wait until then.

[Set up a schedule](settings.md#schedule){ .go }

</section>
<section data-time="18:55" markdown>

6:55 PM
{ .time }

### Resume downloads after an interruption { #resume .feature }

The Wi-Fi is gone for a few minutes. When it's back, both carry on where they stopped. That also works after a restart, and after a sign-in that has expired.

[When a download stops](usage.md#when-a-download-stops){ .go }

</section>
<section data-time="19:16" markdown>

7:16 PM {new 3.2.0}
{ .time }

### Try again when a site is down { #try-again .feature }

After 1, 5 and 15 minutes, then every half hour, for about four hours. What has arrived stays, and your Mac stays awake.

[When a site has a problem](usage.md#when-a-site-has-a-problem){ .go }

</section>
<section data-time="19:24" markdown>

7:24 PM
{ .time }

### Verify checksums without the Terminal { #checksums .feature }

The first file is here. The app compares it with the [SHA-256 checksums](check-sha256-on-mac.md){ .whole } from its publisher, so you know that nothing was damaged on the way.

[Where it finds checksums](usage.md#checksums){ .go }

</section>
<section data-time="20:05" markdown>

8:05 PM {new 3.2.0}
{ .time }

### Put your Mac to sleep when everything is done { #when-done .feature }

It can also shut down, or run a shortcut of yours. You get a minute to change your mind.

[When all downloads are done](settings.md#when-all-downloads-are-done){ .go }

</section>
</div>
</div>

</section>

<section class="part middle" markdown>

## Xcode, macOS, IPSW files and Android Studio, straight from the source { #apple }

Pick a version from a list, instead of hunting for the right link.
{ .lead }

<div class="story pictures" markdown>
<div class="captions" markdown>
<section markdown>
<figure markdown>

![The list of Xcode versions, each with its date, size and the macOS it needs. Buttons above it show all versions, stable ones, release candidates or betas.](images/xcode-light.webp#only-light){ width=980 height=640 loading=lazy }
![The list of Xcode versions, each with its date, size and the macOS it needs. Buttons above it show all versions, stable ones, release candidates or betas.](images/xcode-dark.webp#only-dark){ width=980 height=640 loading=lazy }

</figure>
<div class="caption" markdown>

### Every version of Xcode { #xcode .feature }

Old ones and betas, too, without the App Store. If you only want stable versions, that's one click. The app checks Apple's signature, and unpacks Xcode if you like.

[Download Xcode](download-xcode.md){ .go }

</div>
</section>
<section markdown>
<figure markdown>

![The installers for macOS, each with its build, date and size](images/macos-light.webp#only-light){ width=980 height=640 loading=lazy }
![The installers for macOS, each with its build, date and size](images/macos-dark.webp#only-dark){ width=980 height=640 loading=lazy }

</figure>
<div class="caption" markdown>

### The full macOS installer { #macos .feature }

From Big Sur to the newest beta, also for Intel Macs and for a bootable USB stick. {new 3.2.0}

[Download a macOS installer](download-macos-installer.md){ .go }

</div>
</section>
<section markdown>
<figure markdown>

![The versions for an iPhone: two can be installed, and four can't any more](images/ipsw-light.webp#only-light){ width=980 height=640 loading=lazy }
![The versions for an iPhone: two can be installed, and four can't any more](images/ipsw-dark.webp#only-dark){ width=980 height=640 loading=lazy }

</figure>
<div class="caption" markdown>

### IPSW files for iPhone, iPad and Mac { #ipsw .feature }

For the day a device has to be restored. The list shows which versions Apple still lets you install.

[Restore a device](restore-with-ipsw.md){ .go }

</div>
</section>
<section markdown>
<figure markdown>

![The versions of Android Studio, with their dates and sizes. Early ones are marked as Canary. Buttons above them show only one kind.](images/android-studio-light.webp#only-light){ width=980 height=640 loading=lazy }
![The versions of Android Studio, with their dates and sizes. Early ones are marked as Canary. Buttons above them show only one kind.](images/android-studio-dark.webp#only-dark){ width=980 height=640 loading=lazy }

</figure>
<div class="caption" markdown>

### Every Android Studio for Apple silicon { #android-studio .feature }

The newest stable version, the one that your project needs, or this week's Canary. One click shows only the kind you want. The files come from Google. {new 3.3.0}

[Download Android Studio](sites.md#android-studio){ .go }

</div>
</section>
</div>
</div>

</section>

<section class="part beside" markdown>
<div markdown>

## Your password stays between you and the site { #privacy .feature }

You sign in on the site's own page. The app doesn't read or save what you type there. It has no analytics, no ads, and no account of its own.
{ .lead }

[What happens to your sign-in](sites.md#what-happens-to-your-sign-in){ .go }

</div>
<div class="talks" markdown>

Everyone the app talks to

- **The sites you use** for your files
- **GitHub** once a day, for new versions
- **xcodereleases.com** for the list of Xcode versions
- **ipsw.me** for the list of system files
- **Apple** for the list of macOS installers
- **Ubuntu, Debian, Fedora and Kali** for the list of Linux systems
- **JetBrains** for the list of Android Studio versions

[Read the source code](https://github.com/vineetchoudhary/Downloader-for-Mac){ .go }

</div>
</section>

<section class="part beside turned" markdown>
<div markdown>
<p class="time">{new 3.2.0}</p>

## A Downloads folder that sorts itself { #type-folders .feature }

Turn on one switch, and each new file goes to the right place: installers, archives, videos, music, pictures and documents have a folder of their own.
{ .lead }

### A folder for each site, too { #site-folders .feature }

Xcode can go to another disk, and AI models somewhere else.

[Set up folders](settings.md#folders){ .go }

</div>

{demo folders}

</section>

<section class="part beside" markdown>
<div markdown>
<p class="time">{new 3.2.0}</p>

## Your downloads in the menu bar { #menu-bar .feature }

The line below the arrow fills up as your files arrive. Click the arrow to see them, to pause, or to paste the next link.
{ .lead }

### Limit the speed with one click { #limit-switch .feature }

The turtle leaves room for a video call. Click it again, and your files get full speed. {new 3.3.0}

Try it here: click the arrow, the turtle, or pause something.

[In the menu bar](usage.md#in-the-menu-bar){ .go }

</div>

{demo menu-bar}

</section>

<section class="part" markdown>

## And everything else { #more }

<div class="lines" markdown>
<div class="group" markdown>

In the list

<div markdown>

### Select several downloads { #select .feature }

Pause, remove or trash them together, or drag them into another app. {new 3.2.0}

</div>
<div markdown>

### Search your downloads { #search .feature }

⌘F finds them by name or by site. {new 3.2.0}

</div>
<div markdown>

### Preview files with the space bar { #preview .feature }

Look into a file without opening it. The list has [more keys](usage.md#work-with-several-downloads) like the Finder. {new 3.2.0}

</div>
<div markdown>

### Choose which download is next { #next .feature }

The oldest one goes first, unless you [let another one pass](usage.md#choose-what-comes-next). {new 3.3.0}

</div>
<div markdown>

### Get a deleted file back { #again .feature }

The list knows where each file came from, and [downloads it again](usage.md#download-a-file-again) with one click. {new 3.3.0}

</div>
<div markdown>

### The right setting at the right time { #suggestions .feature }

When you download a ZIP file, the app offers to unpack them from now on. [Five more](usage.md#suggestions) come up when they help. {new 3.3.0}

</div>
</div>
<div class="group" markdown>

On your Mac

<div markdown>

### Drop links on the Dock { #dock .feature }

Drag a link from any app onto the icon. The window can stay closed. {new 3.3.0}

</div>
<div markdown>

### Linux for a virtual machine { #linux .feature }

The newest Ubuntu, Debian, Fedora and Kali [for Apple silicon](sites.md#linux), each from those who make it. {new 3.3.0}

</div>
<div markdown>

### Unpack archives { #zip .feature }

ZIP, 7z and tar files are unpacked when they arrive, if you [turn that on](settings.md#general). {new 3.3.0}

</div>
<div markdown>

### Keep your Mac awake while downloading { #awake .feature }

Only as long as something is on its way. The display can still go dark.

</div>
<div markdown>

### Open at login { #login .feature }

The app starts without its window, and [carries on](settings.md#general) with what was left. {new 3.2.0}

</div>
<div markdown>

### Notifications { #notifications .feature }

You hear when a file is there, or needs you. The icon in the Dock shows the progress.

</div>
<div markdown>

### Shortcuts and Spotlight { #shortcuts .feature }

Press ⌘Space, type *Download Link*, and paste. The same action works in [your own shortcuts](usage.md#notifications-shortcuts-and-spotlight).

</div>
</div>
<div class="group" markdown>

When it's tricky

<div markdown>

### A new link for an old download { #new-link .feature }

When a link has expired, paste a new one. The download [carries on](usage.md#use-a-new-link) where it stopped. {new 3.3.0}

</div>
<div markdown>

### Check any file { #any-checksum .feature }

Drop a file on the window, and [compare it](usage.md#use-a-checksum-from-a-web-page) with the checksum from a web page. {new 3.3.0}

</div>
<div markdown>

### Google Drive and Dropbox { #drive .feature }

A shared link leads to a page. The app gets [the file itself](sites.md#google-drive-and-dropbox). {new 3.3.0}

</div>
<div markdown>

### Amazon S3 and Google Cloud { #buckets .feature }

Paste an `s3://` or `gs://` link, [look around in the folder](sites.md#amazon-s3-and-google-cloud), and tick the files. {new 3.3.0}

</div>
<div markdown>

### Links that work only once { #browser-downloads .feature }

Some files come after a form, or are put together by the page. The app's [own browser](sites.md#downloads-that-only-work-in-a-browser) saves those.

</div>
<div markdown>

### Every option of aria2 { #aria2-options .feature }

A proxy, for example. The app checks [your options](settings.md#aria2-options) with aria2 right away.

</div>
<div markdown>

### Copy as a curl command { #curl .feature }

To get the same file [in the Terminal](usage.md#continue-in-the-terminal), or on another computer. {new 3.3.0}

</div>
<div markdown>

### A look at the free space { #space .feature }

If there isn't enough room for a file, you hear it at the start.

</div>
</div>
<div class="group" markdown>

The app itself

<div markdown>

### Updates with a click { #updates .feature }

Once a day, the app looks for a new version, and shows [what's new](whats-new.md) in it.

</div>
<div markdown>

### Open source { #open-source .feature }

Under the [MIT license](https://github.com/vineetchoudhary/Downloader-for-Mac/blob/master/LICENSE). Apple has scanned every version for malware.

</div>
</div>
</div>

</section>

<section class="part" markdown>

## Questions { #questions }

<div class="lines" markdown>
<div markdown>

### Is it free?

Yes, all of it. There is no paid version. If it helps you, you can [support the project](https://github.com/sponsors/vineetchoudhary).

</div>
<div markdown>

### Is it like IDM, but for the Mac?

Internet Download Manager only exists for Windows. Much of what people like about it is here: many connections, resuming, a schedule, and folders by type. The main difference: the app doesn't take over downloads from Safari or Chrome. You paste the link, or open the site inside the app. [Here is the whole comparison](idm-for-mac.md).

</div>
<div markdown>

### Does it run on an Intel Mac?

No, it needs Apple silicon, and macOS 26 or later. On an Intel Mac, you can use [aria2 in the Terminal](aria2-for-mac.md#in-the-terminal).

</div>
<div markdown>

### Can it download torrents, or videos from YouTube?

No. It fetches files that a site offers for download.

</div>
</div>

</section>

<section class="part middle finale" markdown>

## One last download { #get }

{demo get}

It needs macOS 26 or later and a Mac with Apple silicon. With Homebrew, [two commands](installation.md#with-homebrew) are enough.
{ .fine }

</section>

The downloads in these pictures are examples.
{ .small-print }
