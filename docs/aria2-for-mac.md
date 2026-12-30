# aria2 for Mac

[aria2](https://aria2.github.io) is a free program that downloads a file over several connections at once, and continues where it stopped. It has no window: you type commands in the Terminal. This guide shows how to use it on a Mac that way, and how to get it as an app.

## Is there an official version for the Mac?

Not any more. The project's own downloads for the current version, 1.37.0, are the source code and programs for Windows and Android. Its last program for the Mac was 1.35.0, from October 2019. On a Mac, you get the current version from [Homebrew](https://formulae.brew.sh/formula/aria2), or inside an app like Downloader for Mac.

## In the Terminal

Install it with [Homebrew](https://brew.sh):

```bash
brew install aria2
```

The command is called `aria2c`. This saves a file in the current folder:

```bash
aria2c "https://example.com/file.zip"
```

Keep the quotes around the link. Many links contain a `&` or `?`, which the Terminal would misunderstand.

### Use 16 connections

By default, aria2 opens only one connection to a site. For more, it needs three options:

```bash
aria2c -x 16 -s 16 -k 1M "https://example.com/file.zip"
```

- `-x 16` allows 16 connections to one site, the most that aria2 can use.
- `-s 16` splits the file between 16 connections.
- `-k 1M` allows small parts. Many instructions leave it out, but without it aria2 doesn't make parts smaller than 20 MB. In our test, a file of 100 MB then got only 4 connections.

When that makes a download faster, and when it doesn't, is explained in [Faster downloads on a Mac](faster-downloads-on-mac.md).

### More useful commands

| What you want | Command |
|---|---|
| Continue after an interruption | The same command again, in the same folder |
| Continue what `curl` has begun | `aria2c -c "LINK"` |
| Save to another folder | `aria2c -d ~/Downloads "LINK"` |
| Download a list of links | `aria2c -i links.txt`, with one link per line |
| Limit the speed to 5 MB/s | `aria2c --max-overall-download-limit=5M "LINK"` |
| Compare the file with its [checksum](check-sha256-on-mac.md) | `aria2c --checksum=sha-256=CHECKSUM "LINK"` |
| Download as a signed-in user | `aria2c --load-cookies=cookies.txt "LINK"` |

aria2 reads options that you always want from the file `~/.aria2/aria2.conf`. Write them there in full, one per line:

```ini
max-connection-per-server=16
split=16
min-split-size=1M
```

## As an app

[Downloader for Mac](index.md) is a free app with aria2 1.37.0 inside. You don't need Homebrew or the Terminal. Paste a link, and it uses up to 16 connections by itself.

![The app with a list of downloads, each with its progress and speed](images/downloads-light.webp#gh-light-mode-only)
![The app with a list of downloads, each with its progress and speed](images/downloads-dark.webp#gh-dark-mode-only)

| | aria2 in the Terminal | Downloader for Mac |
|---|---|---|
| To install it | Homebrew | [Move the app](installation.md) to your Applications folder |
| 16 connections | With three options | By itself |
| Files that need a sign-in | With cookies that you take from a browser | You [sign in inside the app](sites.md) |
| After a restart | Type the command again | Continues when you open the app |
| Checksums | You look them up | Found and compared [by itself](usage.md#checksums) |
| Torrents and Metalink | Yes | No |
| Works on | Any Mac that Homebrew supports | macOS 26 or later, with Apple silicon |

The sign-in makes the biggest difference. aria2 doesn't know that you're signed in in your browser. When a site asks for a login, aria2 can save the sign-in page in place of the file, and still report success. The app notices that, and waits for you to sign in.

[Download the app](https://github.com/vineetchoudhary/Downloader-for-Mac/releases/latest){ .md-button .md-button--primary .download }

## Questions

### Can I use my own aria2 options in the app?

Most of them, under [Settings > aria2](settings.md#aria2-options), one per line. The app doesn't read your `aria2.conf`, so copy what you need from there. It tells you if one doesn't work, such as `disk-cache`.

### Does the app change the aria2 from Homebrew?

No. It has its own copy, and you can use both.

### Does it work with torrents?

The command from Homebrew does. The app doesn't, because its aria2 is built without that part.
