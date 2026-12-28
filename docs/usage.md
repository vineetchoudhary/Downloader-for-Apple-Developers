# Using the app

![The list of downloads: two running, one waiting for a sign-in, one paused and two finished](images/downloads-light.webp#gh-light-mode-only)
![The list of downloads: two running, one waiting for a sign-in, one paused and two finished](images/downloads-dark.webp#gh-dark-mode-only)

## Download a link

Paste a link with ⌘V anywhere in the window, or drag it there. The download starts right away. If you paste a text with several links, the app downloads all of them.

The app first asks the site what is behind the link:

- **A file** is downloaded to your Downloads folder, or to the folder you chose in the [settings](settings.md).
- **A sign-in page** can't be the file, so the download waits. Click **Sign In**, and the site opens inside the app. The download starts once you're signed in.
- **Any other page** may have the file on it. Click **Open Page**, and choose it there.

## Pause, resume and cancel

Use the round button at the end of the row, or the one in the toolbar for all downloads. Right-click a download to open the file, show it in the Finder, copy its link or cancel it.

While a file is on its way, its name ends in `.part`. The small `.part.aria2` file beside it remembers what has arrived, so leave both where they are. When you remove a finished download from the list, its file stays.

## When a download stops

| The app says | What to do |
|---|---|
| Waiting for the connection… | Nothing. It continues when the connection is back. |
| Waiting for other downloads | Nothing. Only a few run [at once](settings.md#general), and the others follow. |
| Your sign-in expired. Progress is saved. | Click **Sign In**. It continues where it stopped, together with others from the same site. |
| This link opens a web page. Choose the file there. | Click **Open Page**, and click the download on that page. |
| Something in red | It says what went wrong. The round arrow tries again, and keeps what has arrived. More under [Troubleshooting](troubleshooting.md). |

If you quit the app or restart your Mac, unfinished downloads continue the next time you open the app. A few sites can't continue a file. The app then starts that file over.

## Checksums

GitHub and Hugging Face publish checksums for many of their files. If there is one, the app compares it with what arrived, and shows **Checksum verified**. If they differ, it tells you that the file is damaged. GitHub has published them since 2025, so older files there have none.

## Speed

The app fetches each file over up to 16 connections. That helps a lot when a site limits the speed of each connection. When it doesn't, your internet connection sets the pace, as in any browser. [Faster downloads on a Mac](faster-downloads-on-mac.md) shows how to find out which one it is.

A few sites refuse many connections at once. If downloads from a site keep failing, try fewer **Connections per file** in the [settings](settings.md#general).
