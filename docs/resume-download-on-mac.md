# Resume a download on a Mac

A download that was interrupted doesn't have to start from zero. How you continue it depends on the program that began it.

## In Safari

Click the Show Downloads button near the top right corner of the window, then the Resume button beside the file. Apple's [Safari guide](https://support.apple.com/guide/safari/download-items-from-the-web-sfri40598/mac) shows where they are.

## In Chrome

Open the downloads at the top right of the window, point to the file, and click **Resume**. After some errors, Chrome continues by itself. More is in [Chrome's help](https://support.google.com/chrome/answer/95759).

## In the Terminal

`curl` comes with macOS. Go to the folder with the unfinished file, and type:

```bash
curl -C - -O "https://example.com/file.zip"
```

With `-C -`, curl looks how much is already there, and asks only for the rest.

[aria2](aria2-for-mac.md) keeps track by itself. Type the same command again in the same folder, and it continues. It can also finish what curl has begun:

```bash
aria2c -c "https://example.com/file.zip"
```

Not every command can do that. For example, `hf` from Hugging Face [starts an unfinished file over](download-hugging-face-models.md#with-the-hf-command).

## In Downloader for Mac

[Downloader for Mac](index.md) continues by itself when the connection is back, and after a restart as soon as you open it. If a site has signed you out in the meantime, the app tells you, and continues after you've signed in again.

![A list of downloads. One has kept its progress and waits for a sign-in, another one is paused](images/downloads-light.webp#gh-light-mode-only)
![A list of downloads. One has kept its progress and waits for a sign-in, another one is paused](images/downloads-dark.webp#gh-dark-mode-only)

[Download the app](https://github.com/vineetchoudhary/Downloader-for-Mac/releases/latest){ .md-button .md-button--primary .download }

## When it starts from zero anyway

- **The site can't continue files.** You can ask it with `curl -I "LINK"`. If the answer has the line `accept-ranges: bytes`, it can.
- **The link has expired.** Many download links work only for a short time. Get a new one from the site, and use it for the old file. Type `curl -C - -o file.zip "NEW LINK"` with the name of the unfinished file. In Downloader for Mac, [paste the new link](usage.md#use-a-new-link).
- **The file is a new version.** An old part and a new rest don't fit together, and the result would be damaged. curl doesn't notice that, but [a checksum](check-sha256-on-mac.md) shows it. Downloader for Mac compares both before it continues.
