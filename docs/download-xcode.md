# Download Xcode without the App Store

The App Store offers one version of Xcode. Apple's download page for developers also has older versions and betas, as files that you can keep or copy to another Mac. A free Apple Account is enough. You don't have to join the paid Apple Developer Program.

![Apple's download page inside the app, with Xcode 27.3 at the top](images/apple-light.webp#gh-light-mode-only)
![Apple's download page inside the app, with Xcode 27.3 at the top](images/apple-dark.webp#gh-dark-mode-only)

## Download it

1. [Install Downloader for Mac](installation.md), and choose **Apple Developer** in the sidebar.
2. Sign in with your Apple Account.
3. Find the version you want, and click **View Details**.
4. Click the file. The download starts in your list.

You can also open [the same page](https://developer.apple.com/download/all/) in any browser. The app helps when a big download gets interrupted: it keeps what has arrived, and [continues from there](usage.md#when-a-download-stops).

In our test, Xcode 27.3 with its 2.2 GB took a minute and a half. How long it takes for you depends on [your connection](faster-downloads-on-mac.md).

## Open the file

Xcode comes as an archive. The name ends in `.xip`, or in `.aea` for new versions such as 27.3.

1. Double-click it in the Finder. macOS unpacks it with Archive Utility, which can take a few minutes.
2. Move Xcode to your Applications folder.
3. Open it, and let it install what it asks for.

Unpacked, Xcode is much bigger than the file, so make sure that there's enough space on your disk.

## Keep several versions

Give each version its own name in the Applications folder, for example `Xcode-27.3.app`. This chooses the one that tools in the Terminal use:

```bash
sudo xcode-select --switch /Applications/Xcode-27.3.app
```

## Questions

### Which version works on my Mac?

Apple has [a list](https://developer.apple.com/support/xcode/) of all versions with the macOS that each one needs.

### Can I use curl or aria2 for it?

Not with the link alone. Apple only gives the file to people who are signed in, so a command would also need the cookies from your browser. The app does that part for you, and passes on just the one cookie that Apple's downloads need.

### What else is on that page?

The Command Line Tools, Additional Tools for Xcode, Icon Composer and more. They all download the same way.
