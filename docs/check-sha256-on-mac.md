# Check a SHA-256 checksum on a Mac

A checksum is a short code that changes if anything in a file changes. If your file has the same one as the site shows, it arrived complete and undamaged. Your Mac can check that without extra software.

## In the Terminal

Open the Terminal, and type this with your file:

```bash
shasum -a 256 ~/Downloads/file.zip
```

Or type `shasum -a 256` and a space, drag the file into the window, and press Return. You get 64 characters, then the file:

```
7ca46ed8705ae80e983715aa2d60e4c49c87465c9d9467cafddf02bfadf6fc77  /Users/you/Downloads/file.zip
```

## Let the Mac compare it

You don't have to read 64 characters. Go to the folder with the file:

```bash
cd ~/Downloads
```

Then type this, with the site's checksum in place of `CHECKSUM`, and two spaces after it:

```bash
echo "CHECKSUM  file.zip" | shasum -a 256 --check
```

The answer is `file.zip: OK`, or `FAILED` if the file is different. If it says `no properly formatted SHA checksum lines found`, a space is missing, or part of the checksum.

### A whole list

Some sites have one list for all files, often called `SHA256SUMS`. Save it in the folder with your download. This checks what you have, and skips the rest:

```bash
shasum -a 256 --check --ignore-missing SHA256SUMS
```

Without `--ignore-missing`, you get an error for every file you didn't download.

### `sha256sum` on a Mac

Instructions for Linux use `sha256sum`. macOS 15 and later have it, and it's faster: in our test, 1.5 GB took 0.9 seconds instead of 4.6. If you get `command not found` or `usage: sha256sum`, write `shasum -a 256` in its place. Every Mac has that.

## MD5 and SHA-1

Some sites only have an older kind: MD5 with 32 characters, or SHA-1 with 40. For SHA-1, write `1` in place of `256` above. MD5 has its own command:

```bash
md5 ~/Downloads/file.zip
```

Both still show whether a file was damaged on the way. They don't protect you from a fake, because it's possible to make two different files with the same MD5 or SHA-1. If the site also has SHA-256, use that.

## Without the Terminal

[Downloader for Mac](index.md) is a free app that compares the checksum by itself, if there is one. It looks on GitHub, Hugging Face and ipsw.me, in the lists for macOS, Linux and Android Studio, and [next to the file](usage.md#checksums).

![The last download in the list says Checksum verified](images/downloads-light.webp#gh-light-mode-only)
![The last download in the list says Checksum verified](images/downloads-dark.webp#gh-dark-mode-only)

It says **Checksum verified**, or that the file arrived damaged. If the file doesn't match a list next to it, the list may be out of date, and you can click **Keep Anyway**.

To check a file that you already have, drop it on the app's window, and paste the checksum from the web page. The app says whether they match. That works with MD5 and SHA-1, too.

[The app](installation.md) needs macOS 26 or later and a Mac with Apple silicon.

## Where to find the checksum

- **GitHub** shows it next to each file of a release. Leave out the `sha256:` in front. Files from before June 2025 have none.
- **Hugging Face** shows it as *SHA256* on the page of each large file. The *Xet backed hash* is something else.
- **Ubuntu, Debian** and other Linux distributions have a list next to their files.
- **Apple** shows none for Xcode or its packages. It signs them instead.

This shows who signed a `.pkg` or `.xip` file:

```bash
pkgutil --check-signature ~/Downloads/file.pkg
```

If it was Apple, it says `signed Apple Software`. Xcode can also come as an `.aea` file, which `pkgutil` can't read. Downloader for Mac [checks that as well](download-xcode.md#open-the-file) before it unpacks the file.

## If it doesn't match

1. Compare the name, version and size with the site. A file that's far too small may be an error page.
2. Did Safari unpack the file? The checksum is for the archive. Turn off **Open "safe" files after downloading** in Safari's settings.
3. Download it again from the beginning. If it still doesn't match, don't open it, and tell the publisher.

## What a checksum can't tell you

It only shows that you have the file from the site. Someone who breaks in there can change the file and the checksum. In 2016, attackers made the website of Linux Mint [point to a system with a back door](https://blog.linuxmint.com/?p=2994), and could have changed its checksums as well.

A signature is better. It can only be made with a secret key, so breaking into a website isn't enough. macOS [checks it](https://support.apple.com/102445) when you install an app or a package. Ubuntu signs its list, and explains how to [check that with GnuPG](https://ubuntu.com/tutorials/how-to-verify-ubuntu).
