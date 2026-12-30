# Using the app

![The list of downloads: two running, one waiting for a sign-in, one paused and two finished](images/downloads-light.webp#gh-light-mode-only)
![The list of downloads: two running, one waiting for a sign-in, one paused and two finished](images/downloads-dark.webp#gh-dark-mode-only)

## Download a link

Paste a link with ⌘V anywhere in the window, or drag it there. You can also drop it on the app's icon in the Dock. In other apps, right-click a link or a selected text, and choose **Services > Download with Downloader for Mac**. The download starts right away. If you paste a text with several links, the app downloads all of them.

The app first asks the site what is behind the link:

- **A file** is downloaded to your Downloads folder, or to the folder you chose in the [settings](settings.md).
- **A shared file on Google Drive or Dropbox** has a page around it. The app gets [the file itself](sites.md#google-drive-and-dropbox).
- **A sign-in page** can't be the file, so the download waits. Click **Sign In**, and the site opens inside the app. The download usually starts once you're signed in. If it doesn't, go back to the list, and click **Sign In** again.
- **A whole model or release** has several files. You [choose which ones](#several-files-at-once).
- **A folder in Amazon S3 or Google Cloud** can have many more. You [look around in it](sites.md#amazon-s3-and-google-cloud), and tick those you want.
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

While a file is on its way, its name ends in `.part`. The Finder shows its full size from the start, even if most of it is still missing. The small `.part.aria2` file beside it remembers what has arrived, so leave both where they are. When you remove a finished download from the list, its file stays.

### Choose what comes next

Only a few downloads run [at once](settings.md#general). The others wait, and the oldest one goes first. To change that, right-click one that waits, and choose **Download Next**. That also works with several at once.

### Use a new link

Many links only work for a short time. If one runs out while the file is on its way, get a new one from the site, and paste it like any other. The app recognizes the file, and continues the old download.

If the file has another name there, click **New Link…** in the row of the old download, or right-click it and choose **Use New Link…**. The app first compares some parts of the file. If the link leads to something else, the app tells you, and what has arrived stays.

### Download a file again

If you have moved or deleted a file, its row says so. The arrow there downloads it again.

### Continue in the Terminal

Right-click a download, and choose **Copy as curl Command**. The command gets the same file in the Terminal, for example on another computer. If the file needs a sign-in, yours is in the command. The app asks before it copies that, because whoever has the command can use your account until the sign-in runs out.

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

While something is downloading, there is an arrow in the menu bar. The line below it fills up as the files arrive. Click it to see each download, to pause, or to paste another link. As long as something is paused, the arrow stays, so that you can resume there.

In the [settings](settings.md#general), you can keep the arrow there all the time, or never show it.

## Suggestions

![Above the list, the app asks whether to unpack archives automatically. The answers are Unpack Automatically, Not Now and Don't Ask Again.](images/suggestion-light.webp#gh-light-mode-only)
![Above the list, the app asks whether to unpack archives automatically. The answers are Unpack Automatically, Not Now and Don't Ask Again.](images/suggestion-dark.webp#gh-dark-mode-only)

Now and then, the app suggests a setting that fits what you are doing. The question waits above the list, and doesn't stop anything.

| When | What the app suggests |
|---|---|
| You download a ZIP, 7z or tar file | [Unpack archives](settings.md#general) when they arrive. That includes the one you are downloading. |
| You download for the third time from a site in the sidebar | [A folder](settings.md#folders) for the files from this site |
| There are files of three different types in the list | [Folders by type](settings.md#folders) |
| Your Mac has restarted, and downloads waited until you opened the app | [Open the app at login](settings.md#general) |
| It's after 8 PM, and everything will take another hour or more | [Let the Mac sleep](settings.md#when-all-downloads-are-done) when all downloads are done |

**Not Now** means that the app asks again in a week at the earliest. After **Don't Ask Again**, it doesn't come back to that. You see at most one suggestion a day, and none for a setting that you have turned on already. To turn all of them off, use **Suggest settings that could help** in the [settings](settings.md#general).

## When a download stops

![Six downloads: one running, one that tries again at 9:29 PM, one waiting for a sign-in, one paused, and two finished and checked](images/recover-light.webp#gh-light-mode-only)
![Six downloads: one running, one that tries again at 9:29 PM, one waiting for a sign-in, one paused, and two finished and checked](images/recover-dark.webp#gh-dark-mode-only)

| The app says | What to do |
|---|---|
| Waiting for the connection… | Nothing. It continues when the connection is back and your Mac is awake. |
| Waiting for other downloads | Nothing. Only a few run at once, and the others follow. You can [choose which one is next](#choose-what-comes-next). |
| Starts at 6:00 PM | Nothing. It waits because of your [schedule](settings.md#schedule). Click the arrow to start it now. |
| This link stands for several files. | Click **Choose Files…**. |
| Checking Apple's signature and unpacking… | Nothing. For Xcode, this takes a few minutes. |
| Your sign-in expired. Progress is saved. | Click **Sign In**. It continues where it stopped, together with others from the same site. |
| This link opens a web page. Choose the file there. | Click **Open Page**, and click the download on that page. |
| Tries again at 8:15 PM. | Nothing. The site has a problem, and the app [tries again](#when-a-site-has-a-problem) by itself. The round arrow does it right away. |
| The site refused access. The file may be gone, or the link may have expired. | Get a new link from the site, and [continue with that](#use-a-new-link). |
| Something else in red | It says what went wrong. The round arrow tries again, and keeps what has arrived. More under [Troubleshooting](troubleshooting.md). |
| Moved or deleted | The file isn't where it was saved. The arrow [downloads it again](#download-a-file-again). |

If you quit the app or restart your Mac, unfinished downloads continue the next time you open the app. When you quit while downloads are active, the app asks first. A few sites can't continue a file. The app then starts that file over. If a file was already complete, but not yet compared or unpacked, the app does that now.

If a file belongs on a disk that isn't connected, the app says so, and goes on as soon as the disk is there.

### When a site has a problem

Sites have outages, and some turn visitors away when they are busy. The app then tries again after 1, 5 and 15 minutes, and after that every half hour, for about four hours. Whenever more of the file arrives, it starts counting anew. It keeps your Mac awake during that time, unless you turned that off.

If waiting can't help, for example because the file isn't there any more, the app says so right away. You can turn off trying again in the [settings](settings.md#general).

## Checksums

A checksum is a short code that changes if anything in a file changes. If there is one for a file, the app compares it with what arrived, and shows **Checksum verified**. It finds them in these places:

- **GitHub, Hugging Face and ipsw.me** publish them for most of their files. GitHub has done so since 2025, so older files there have none.
- **Installers for macOS** come with a list from Apple that has a checksum for every 10 MB.
- **Linux and Android Studio:** the lists in the app have the checksums, too.
- **Next to the file:** many servers have a small file with the same name and `.sha256` at the end, or a list called `SHA256SUMS`. Ubuntu, Raspberry Pi and JetBrains are examples.

If the two differ, the file is damaged. A list next to a file can also be out of date. In that case, you can try again or click **Keep Anyway**.

Xcode has no checksum. Apple signs it instead, and the app [checks that](download-xcode.md#open-the-file) before it unpacks Xcode.

### Use a checksum from a web page

Right-click the download, choose **Compare with Checksum…**, and paste what the page shows. You don't have to wait for the file: the app then compares it as soon as everything is here. If you took the wrong checksum, open the same window again, and empty the field.

For a file that isn't in the list, drop it on the window, or choose **Downloads > Check a File…**. The app knows SHA-256, SHA-384, SHA-512, SHA-1 and MD5, and sees by itself which one you have pasted. It also works [in the Terminal](check-sha256-on-mac.md).

## Speed

The app fetches each file over up to 16 connections. That helps a lot when a site limits the speed of each connection. When it doesn't, your internet connection sets the pace, as in any browser. [Faster downloads on a Mac](faster-downloads-on-mac.md) shows how to find out which one it is.

A few sites refuse many connections at once. The app notices that and gets by with fewer. For dumps.wikimedia.org, it never uses more than the three that are allowed there.

To leave room for other things, such as video calls, your [schedule](settings.md#schedule) can limit the speed of all downloads together at certain hours. While it does that, a small badge next to the total speed shows the limit, at the top of the window. Click it to change your schedule. When the hours are over, your downloads get full speed again.

## Notifications, Shortcuts and Spotlight

While the app is in the background, it tells you when a download is done or needs you. The bar on its icon in the Dock shows how much has arrived.

You can also start a download without opening the app:

- **Spotlight:** press ⌘Space, type *Download Link*, and paste the link.
- **Shortcuts:** the same action is there for your own shortcuts and automations.
