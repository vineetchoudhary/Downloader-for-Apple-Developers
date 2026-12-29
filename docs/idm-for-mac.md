# IDM for Mac

IDM, the Internet Download Manager, only exists for Windows. There is no version for a MacBook or any other Mac, and its maker, Tonec, only says that [there may be one in the future](https://www.internetdownloadmanager.com/register/new_faq/functions2.html).

If a website offers you IDM as a file for the Mac, it doesn't come from Tonec. Don't open it.

This guide shows how to do the same things with a free Mac app, what that app can't do, and when another one fits better.

## A free alternative to IDM

[Downloader for Mac](index.md) is our own download manager, free and open source. It isn't a version of IDM, but it does much of the same. It needs macOS 26 or later, and a Mac with Apple silicon.

![The app's window: a field to paste a link, and a list of downloads with their progress and speed](images/downloads-light.webp#gh-light-mode-only)
![The app's window: a field to paste a link, and a list of downloads with their progress and speed](images/downloads-dark.webp#gh-dark-mode-only)

| | IDM on Windows | Downloader for Mac |
|---|---|---|
| Connections for each file | Up to 32 | Up to 16 |
| Continues after an interruption | Yes | [Yes](usage.md#when-a-download-stops) |
| Continues with a new link when the old one has expired | Yes | [Yes](usage.md#use-a-new-link) |
| Takes over downloads from your browser | Yes, with an extension | No, you [paste the link](usage.md#download-a-link) |
| Shows a button on videos in web pages | Yes, with an extension | No |
| Gets the files of a whole website | Yes, with its site grabber | No, only [those that one page links to](sites.md#sign-in-and-download) |
| Schedule | Starts and stops downloads at set times | [Pauses or slows downloads](settings.md#schedule) at hours you choose |
| When everything is done | Can shut down the computer | Can [shut down the Mac](settings.md#when-all-downloads-are-done), or let it sleep |
| Folders | By type of file, or by site | [By type of file, or by site](settings.md#folders) |
| Speed limit | For each download | For [all downloads together](settings.md#general), with one click in the menu bar |
| Price | Free for 30 days, then paid | Free |

The facts about IDM come from its own website, as of December 2026.

More connections only help when a site limits the speed of each one. [Faster downloads on a Mac](faster-downloads-on-mac.md) shows how to find out.

## Coming from IDM

First, [install the app](installation.md). The usual things then work like this:

### Download a link from Safari or Chrome

1. Right-click the link. In Safari, choose **Copy Link**. In Chrome, it's **Copy Link Address**.
2. Press ⌘V anywhere in the app's window. The download starts right away.

If there is a web page behind the link instead of a file, click **Open Page**, and start the download there.

### Download many links at once

Copy a list or a text with the links written out, and paste it. The app downloads all of them.

For the files on a web page, paste the address of that page, and click **Open Page**. Then click **Files on This Page** in the toolbar, and tick the ones you want.

### Download from a site with a login

The app can't use your sign-in from Safari or Chrome. If a file needs one, the download waits. Click **Sign In**, and the site opens inside the app. The download starts once you're signed in there.

If you use a site often, [add it to the sidebar](sites.md#add-a-site). [Sign in with Google](sites.md#what-doesnt-work) doesn't work in the app, so choose another way to sign in.

### Download at night, and shut down the Mac

In IDM, you choose when downloads start. Here, you choose when they wait:

1. Open [Settings > Schedule](settings.md#schedule), and turn on **Hold back at certain hours**.
2. Enter when they should wait, for example from 7:00 AM to 11:00 PM, and choose **Pause All Downloads**.
3. For **When all downloads are done**, choose **Shut Down**.

Leave the app open, and the lid of your MacBook, too.

### Sort files into folders

In IDM, that's what categories are for. Here, turn on **Sort them by type** under [Settings > Folders](settings.md#folders). Videos, archives, documents and other types then get a folder each. You can also choose a folder for a site.

## When another app fits better

These apps can do things that Downloader for Mac can't:

- **[Folx](https://mac.eltima.com/download-manager.html)** takes over downloads from Safari, Chrome, Firefox and Opera, and can download torrents.
- **[Free Download Manager](https://www.freedownloadmanager.org/)** does the same in Chrome and Firefox, and also has a version for Intel Macs.
- **[Downie](https://software.charliemonroe.net/downie/)** saves videos that web pages only play, from more than a thousand sites.
- **[SiteSucker](https://ricks-apps.com/osx/sitesucker/index.html)** copies whole websites to your Mac, so you can read them offline.

## Questions

### Is Downloader for Mac free?

Yes, all of it. There is no paid version, and everyone can read the [source code](https://github.com/vineetchoudhary/Downloader-for-Mac).

### Does it run on an Intel Mac?

No. On an Intel Mac, try [aria2 in the Terminal](aria2-for-mac.md#in-the-terminal). It can use 16 connections, too.

### Does IDM's extension for Chrome work on a Mac?

No, it's of no use without IDM itself. Be careful if you look for it: Tonec [warns](https://www.internetdownloadmanager.com/register/new_faq/chrome_extension.html) that every IDM extension you find by searching the Chrome Web Store is fake. The real one doesn't show up there.
