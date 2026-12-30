# Settings

Click **Settings** at the bottom of the sidebar, or press ⌘,.

## General

![The general settings](images/settings-light.webp#gh-light-mode-only)
![The general settings](images/settings-dark.webp#gh-dark-mode-only)

| Setting | What it does | At first |
|---|---|---|
| Save files in | The folder for new downloads. Sites and types of files can have [their own](#folders). | Downloads |
| Keep the Mac awake while downloading | Your Mac doesn't go to sleep by itself until the downloads are done. The display still can, and so can your Mac while the connection is lost. | On |
| Tell me when a download is done or needs me | As a notification, while the app is in the background. macOS asks for your permission first. | On |
| Try failed downloads again | By itself, [when a site has a problem](usage.md#when-a-site-has-a-problem) | On |
| Unpack Xcode | After the download, and only if [Apple's signature](download-xcode.md#open-the-file) is right. If this is off, the app doesn't check the signature. | On |
| Unpack archives | ZIP, 7z and tar files, after the download. The archive then goes to the Trash. Files that you [choose together](usage.md#several-files-at-once) stay as they are. | Off |
| Downloads at once | More than that wait for their turn | 5 |
| Connections per file | Up to 16. When that helps is explained under [Speed](usage.md#speed) | 16 |
| Open at login | The app starts in the background, and unfinished downloads continue | Off |
| Icon in the menu bar | [An arrow](usage.md#in-the-menu-bar) that shows the progress: always, while downloading, or never | While downloading |
| Look for new versions | [Once a day](installation.md#updates), on GitHub | On |
| Suggest settings that could help | At most one a day, [above the list of downloads](usage.md#suggestions). To hear about all of them again, turn this off and on. | On |

A download that is already running keeps its connections until you pause and resume it.

## Folders

![The folders: one for each site, and one for each type of file](images/folders-light.webp#gh-light-mode-only)
![The folders: one for each site, and one for each type of file](images/folders-dark.webp#gh-dark-mode-only)

- **Files from a site:** each site in the sidebar can have a folder of its own, for example on another disk for Xcode or [AI models](download-hugging-face-models.md). You can also [right-click a site](sites.md#change-or-remove-a-site) in the sidebar.
- **All other files:** with **Sort them by type**, archives go to a folder called *Archives*, videos to *Videos*, and so on. These folders are in your download folder, unless you choose others. Files of any other type stay where they were.

Both apply to new downloads. If a site has a folder of its own, its files aren't sorted. [Files that you choose together](usage.md#several-files-at-once) stay together.

## Schedule

Downloads can hold back at certain hours, on every day or only on weekdays.

![The schedule: from 8:00 AM to 6:00 PM on weekdays, limit the speed to 2 MB/s. When all downloads are done, sleep](images/schedule-light.webp#gh-light-mode-only)
![The schedule: from 8:00 AM to 6:00 PM on weekdays, limit the speed to 2 MB/s. When all downloads are done, sleep](images/schedule-dark.webp#gh-dark-mode-only)

- **Limit the Speed** keeps your connection free for other things, such as video calls. You choose what all downloads together may take, in megabytes per second. To limit the speed all day, choose 12:00 AM to 11:59 PM.
- **Pause All Downloads** makes them wait until these hours are over. To download only at night, set the hours of the day. The arrow at the end of a row starts that one right away. That counts for this pause only.

While downloads run or wait during these hours, a small badge at the top of the window shows the limit, or says **Paused**. Click it to change your schedule.

The app has to be open, and the Mac awake. While downloads wait, the app keeps your Mac awake, unless you turned that off under **General**. A MacBook with a closed lid sleeps anyway.

### When all downloads are done

Your Mac can go to sleep, shut down, or run a shortcut that you made in the Shortcuts app. You can also choose this in the **Downloads** menu.

- **Sleep** and **Shut Down** happen once. After that, it's back to **Do Nothing**, so that a small download tomorrow doesn't surprise you. The app first counts down from 60 seconds, and you can cancel it.
- **Run a Shortcut** happens every time.

Downloads that need you, for example to sign in, don't hold this up. If you pause the last one yourself, nothing happens.

For **Shut Down**, macOS asks whether the app may control *loginwindow*, the part of macOS that does it. Another app can still stop the shutdown, for example because of a document that isn't saved.

## aria2 options

![The text field for more aria2 options](images/aria2-light.webp#gh-light-mode-only)
![The text field for more aria2 options](images/aria2-dark.webp#gh-dark-mode-only)

[aria2](aria2-for-mac.md) can do much more than the settings under **General**. Write one [option](https://aria2.github.io/manual/en/html/aria2c.html#http-ftp-sftp-options) per line, as `name=value`. Lines that start with `#` are for your own notes.

```ini
# For a slow connection
timeout=120
max-tries=10
lowest-speed-limit=10K
```

| Option | What it does |
|---|---|
| `all-proxy=http://proxy.example.com:8080` | Downloads through a proxy. Set it in System Settings as well, under Network: the app looks at each link before aria2 does, and only uses the proxy from there. |
| `timeout=120` | Waits 120 seconds for an answer from the site, instead of 60 |
| `max-tries=10` | Tries 10 times, instead of 5 |
| `lowest-speed-limit=10K` | Closes a connection that is slower than 10 KB per second |

The app asks aria2 right away whether it accepts your options. If one is wrong, it tells you which, and uses none of them until that's fixed. They apply to downloads that start or resume from then on, and win over the settings under **General**.

They are saved as plain text, so leave out passwords.

The app needs these options for itself, so they can't be changed: `allow-overwrite`, `always-resume`, `auto-file-renaming`, `checksum`, `conditional-get`, `continue`, `dir`, `dry-run`, `force-save`, `gid`, `hash-check-only`, `header`, `out`, `parameterized-uri`, `pause`, `referer`, `remove-control-file` and `user-agent`. Options that aria2 can't set for a single download, such as `disk-cache`, don't work either.
