# Using the app

![The list of downloads: two running, one waiting for a sign-in, one paused and two finished](images/downloads-light.webp#gh-light-mode-only)
![The list of downloads: two running, one waiting for a sign-in, one paused and two finished](images/downloads-dark.webp#gh-dark-mode-only)

## Download a link

Paste a link with ⌘V anywhere in the window, or drag it there. The download starts right away. If you paste a text with several links, the app downloads all of them.

The app first asks the site what is behind the link:

- **A file** is downloaded to your Downloads folder, or to the folder you chose in the [settings](settings.md).
- **A sign-in page** can't be the file, so the download waits. Click **Sign In**, and the site opens inside the app. The download starts once you're signed in.
- **A whole model or release** has several files. You [choose which ones](#several-files-at-once).
- **Any other page** may have the file on it. Click **Open Page**, and choose it there.

## Several files at once

Paste the link of a model or data set on Hugging Face, or of a project or release on GitHub. The app lists all its files, and you tick the ones you want.

![The files of a model, with three of them ticked](images/choose-light.webp#gh-light-mode-only)
![The files of a model, with three of them ticked](images/choose-dark.webp#gh-dark-mode-only)

The files of a [model](download-hugging-face-models.md) go into a folder of their own, because they belong together. Those that are already there from an earlier download are marked, so you can add the rest later.

In the list, files that you chose together are one entry. Click the small arrow beside its name to see each file.

On any other site, open the page inside the app and click **Files on This Page** in the toolbar.

## Pause, resume and cancel

Use the round button at the end of the row, or the one in the toolbar for all downloads. Right-click a download for everything else, for example to show it in the Finder, copy its link or cancel it.

A few downloads have an **×** in that place. [Only the browser can fetch them](sites.md#downloads-that-only-work-in-a-browser), and they can't be continued later.

While a file is on its way, its name ends in `.part`. The small `.part.aria2` file beside it remembers what has arrived, so leave both where they are. When you remove a finished download from the list, its file stays.

## Work with several downloads

![Three videos are selected in the list](images/select-light.webp#gh-light-mode-only)
![Three videos are selected in the list](images/select-dark.webp#gh-dark-mode-only)

The list works like a folder in the Finder. Click a download to select it. Hold ⌘ to add others, or ⇧ to select everything in between. Then right-click them, choose something from the **Downloads** menu, or press one of these keys:

| Key | What it does |
|---|---|
| Space | Shows a finished file without opening it |
| Return, or a double-click | Opens it |
| ⌘C | Copies the links |
| ⌘⌫ | Moves finished files to the Trash, and takes them off the list |
| ⌫ | Takes downloads off the list. Finished files stay. If something would get lost, the app asks first. |
| ⌘F | Searches the list for a name or a site |

You can also drag finished files into a folder or another app. The app gives away a copy, so its own file stays where it is.

## In the menu bar

While something is downloading, there is an arrow in the menu bar. The line below it fills up as the files arrive. Click it to see each download, to pause, or to paste another link. As long as something is paused, the arrow stays, so that you can resume there. In the [settings](settings.md#general), you can keep the arrow there all the time, or never show it.

## When a download stops

![Six downloads: one running, one that tries again at 9:29 PM, one waiting for a sign-in, one paused, and two finished and checked](images/recover-light.webp#gh-light-mode-only)
![Six downloads: one running, one that tries again at 9:29 PM, one waiting for a sign-in, one paused, and two finished and checked](images/recover-dark.webp#gh-dark-mode-only)

| The app says | What to do |
|---|---|
| Waiting for the connection… | Nothing. It continues when the connection is back and your Mac is awake. |
| Waiting for other downloads | Nothing. Only a few run [at once](settings.md#general), and the others follow. |
| Starts at 6:00 PM | Nothing. It waits because of your [schedule](settings.md#schedule). Click the arrow to start it now. |
| This link stands for several files. | Click **Choose Files…**. |
| Checking Apple's signature and unpacking… | Nothing. For Xcode, this takes a few minutes. |
| Your sign-in expired. Progress is saved. | Click **Sign In**. It continues where it stopped, together with others from the same site. |
| This link opens a web page. Choose the file there. | Click **Open Page**, and click the download on that page. |
| Tries again at 8:15 PM. | Nothing. The site has a problem, and the app [tries again](#when-a-site-has-a-problem) by itself. The round arrow does it right away. |
| Something in red | It says what went wrong. The round arrow tries again, and keeps what has arrived. More under [Troubleshooting](troubleshooting.md). |

If you quit the app or restart your Mac, unfinished downloads continue the next time you open the app. When you quit while downloads are active, the app asks first. A few sites can't continue a file. The app then starts that file over.

### When a site has a problem

Sites have outages, and some turn visitors away when they are busy. The app then tries again after 1, 5 and 15 minutes, and after that every half hour, for about four hours. Whenever more of the file arrives, it starts counting anew. It keeps your Mac awake during that time, unless you turned that off.

If waiting can't help, for example because the file isn't there any more, the app says so right away. You can turn this off in the [settings](settings.md#general).

## Checksums

A checksum is a short code that changes if anything in a file changes. If there is one for a file, the app compares it with what arrived, and shows **Checksum verified**. It finds them in these places:

- **GitHub, Hugging Face and ipsw.me** publish them for most of their files. GitHub has done so since 2025, so older files there have none.
- **Installers for macOS** come with a list from Apple that has a checksum for every 10 MB.
- **Next to the file:** many servers have a small file with the same name and `.sha256` at the end, or a list called `SHA256SUMS`. Ubuntu, Raspberry Pi and JetBrains are examples.

If the two differ, the file is damaged. A list next to a file can also be out of date. In that case, you can try again or click **Keep Anyway**.

Xcode has no checksum. Apple signs it instead, and the app [checks that](download-xcode.md#open-the-file). For any other file, you can [check a checksum yourself](check-sha256-on-mac.md).

## Speed

The app fetches each file over up to 16 connections. That helps a lot when a site limits the speed of each connection. When it doesn't, your internet connection sets the pace, as in any browser. [Faster downloads on a Mac](faster-downloads-on-mac.md) shows how to find out which one it is.

A few sites refuse many connections at once. The app notices that and gets by with fewer. For Wikimedia, it never uses more than the three that are allowed there.

## Notifications, Shortcuts and Spotlight

While the app is in the background, it tells you when a download is done or needs you. The bar on its icon in the Dock shows how much has arrived.

You can also start a download without opening the app:

- **Spotlight:** press ⌘Space, type *Download Link*, and paste the link.
- **Shortcuts:** the same action is there for your own shortcuts and automations.
