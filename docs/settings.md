# Settings

Choose **Downloader for Mac > Settings…** in the menu bar, or press ⌘,.

## General

![The general settings](images/settings-light.webp#gh-light-mode-only)
![The general settings](images/settings-dark.webp#gh-dark-mode-only)

| Setting | What it does | At first |
|---|---|---|
| Save files in | The folder for new downloads | Downloads |
| Keep the Mac awake while downloading | Your Mac doesn't go to sleep by itself until the downloads are done. The display still can. | On |
| Look for new versions of this app | [Once a day](installation.md#updates), on GitHub | On |
| Downloads at once | More than that wait for their turn | 5 |
| Connections per file | Up to 16. When that helps is explained under [Speed](usage.md#speed) | 16 |
| Limit the speed | In megabytes per second, for all downloads together | Off |

A download that is already running keeps its connections until you pause and resume it.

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
| `all-proxy=http://proxy.example.com:8080` | Downloads through a proxy |
| `timeout=120` | Waits 120 seconds for an answer from the site, instead of 60 |
| `max-tries=10` | Tries 10 times, instead of 5 |
| `lowest-speed-limit=10K` | Closes a connection that is slower than 10 KB per second |

The app asks aria2 right away whether it accepts your options. If one is wrong, it tells you which, and uses none of them until that's fixed. They apply to downloads that start or resume from then on, and win over the settings under **General**.

They are saved as plain text, so leave out passwords.

The app needs these options for itself, so they can't be changed: `allow-overwrite`, `always-resume`, `auto-file-renaming`, `checksum`, `conditional-get`, `continue`, `dir`, `dry-run`, `force-save`, `gid`, `hash-check-only`, `header`, `out`, `parameterized-uri`, `pause`, `referer`, `remove-control-file` and `user-agent`.
