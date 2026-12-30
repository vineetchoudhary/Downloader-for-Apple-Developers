# Faster downloads on a Mac

If a download is slow, the reason is your connection or the site. A download manager can only help with the second one. This guide shows how to tell them apart, and what you can do.

## Find out what's slow

macOS can measure your connection. Open the Terminal, and type:

```bash
networkQuality
```

After a short while, it shows how fast your Mac can download, in megabits per second. Browsers show megabytes, so divide by 8: 200 megabits are 25 megabytes per second. The test uses some of your data volume, so be careful with a mobile plan.

- **The download is about that fast:** your connection is the limit. No program can go beyond it.
- **The download is much slower:** the site is the limit, and more connections may help.

## Use several connections

Some sites limit how fast each connection is, but not how many you open. A program that fetches the parts of a file over several connections is then several times as fast.

We tried it with a file of 24 MB on our own test server:

| | One connection | 16 connections |
|---|---|---|
| The server allows 3 MB/s for each connection | 8 seconds | 0.8 seconds |
| The server has no limit | 0.06 seconds | 0.04 seconds |

So more connections make a big difference when the site limits each one, and hardly any when it doesn't.

[Downloader for Mac](index.md) uses up to 16 connections by itself. In the Terminal, [aria2 needs three options](aria2-for-mac.md#use-16-connections) for it. If you know this from IDM on Windows, [IDM for Mac](idm-for-mac.md) shows what is the same here, and what isn't.

[Download the app](https://github.com/vineetchoudhary/Downloader-for-Mac/releases/latest){ .md-button .md-button--primary .download }

## When more connections don't help

- **The site refuses them.** Some sites turn away visitors who open many connections. Use fewer then. The app does that by itself. If it isn't enough, lower **Connections per file** in the [settings](settings.md#general).
- **The site limits each visitor.** Then all your connections share one limit.
- **You download several files at once.** They share your connection. One after the other takes about as long.

## What else helps

- Connect your Mac with a cable, or move closer to the Wi-Fi router.
- Pause backups, cloud storage and videos for a while.
- If the site offers several servers, choose one near you.
- Try it without your VPN, if you're allowed to turn it off.
- For AI models, [take only the files you need](download-hugging-face-models.md#which-files-you-need).
