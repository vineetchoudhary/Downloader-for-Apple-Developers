# Download Xcode without the App Store

The App Store offers one version of Xcode. Apple's download page for developers also has older versions and betas, as files that you can keep or copy to another Mac. A free Apple Account is enough. You don't have to join the paid Apple Developer Program.

![The list of Xcode versions, each with its date, size and the macOS it needs. Buttons above it show all versions, stable ones, release candidates or betas.](images/xcode-light.webp#gh-light-mode-only)
![The list of Xcode versions, each with its date, size and the macOS it needs. Buttons above it show all versions, stable ones, release candidates or betas.](images/xcode-dark.webp#gh-dark-mode-only)

## Download it

1. [Install Downloader for Mac](installation.md), and choose **Apple Developer** in the sidebar.
2. Find your version, and click **Download**. The buttons above the list show only stable versions, release candidates (RC) or betas. The search field takes a version or a build, such as *26.4* or *27C47*.
3. The first time, click **Sign In** in the list of downloads, and sign in with your Apple Account. The download starts by itself afterwards.

You can also get the file from [Apple's page](https://developer.apple.com/download/all/) in any browser. The app helps when a big download gets interrupted: it keeps what has arrived, and [continues from there](usage.md#when-a-download-stops).

In our test, Xcode 27.3 with its 2.1 GB took a minute and a half. How long it takes for you depends on [your connection](faster-downloads-on-mac.md).

## Open the file

Xcode comes as an archive. The name ends in `.xip` or `.aea`. The app checks that the archive is signed by Apple, and unpacks it next to the file. That can take a few minutes. If you turn off **Unpack Xcode** in the [settings](settings.md#general), it does neither.

1. When the app says **Signed by Apple, unpacked**, click the magnifying glass to see Xcode in the Finder.
2. Move Xcode to your Applications folder. You can delete the archive.
3. Open Xcode, and let it install what it asks for.

If you got the file with a browser, double-click it in the Finder. macOS then unpacks it with Archive Utility.

Unpacked, Xcode is much bigger than the file, so make sure that there's enough space on your disk. An archive that isn't the way Apple signed it goes to the Trash. Such a file is damaged, or someone has changed it.

## Keep several versions

Give each version its own name in the Applications folder, for example `Xcode-27.3.app`. This chooses the one that tools in the Terminal use:

```bash
sudo xcode-select --switch /Applications/Xcode-27.3.app
```

## Questions

### Which version works on my Mac?

The list in the app says which macOS each version needs. Apple has [a list](https://developer.apple.com/support/xcode/) as well.

### Can I use curl or aria2 for it?

Not with the link alone. Apple only gives the file to people who are signed in, so a command would also need the cookies from your browser. The app does that part for you, and passes on just the one cookie that Apple's downloads need.

### Where does the list come from?

From [xcodereleases.com](https://xcodereleases.com), where developers keep track of every version. Apple's own list only opens after a sign-in. If xcodereleases.com can't be reached, the app shows the list from the last time. If there is none, it opens Apple's page, and you choose the version there. The files always come from Apple, and the app checks Apple's signature before it unpacks them.

### Where are the other tools?

Click **Switch to Web Page** to open Apple's page. It has the Command Line Tools, Additional Tools for Xcode, Icon Composer and more. They all download the same way.
