# Sites with a login

Some files are only for people who are signed in. Open the site inside the app, sign in, and click the download there.

![A release page on GitHub inside the app, with the files to download](images/site-light.webp#gh-light-mode-only)
![A release page on GitHub inside the app, with the files to download](images/site-dark.webp#gh-dark-mode-only)

## Sign in and download

1. Choose the site in the sidebar. Its own pages open in the window.
2. Sign in there, if the file needs it.
3. Click the site's own download button. The download starts in your list.

The title of the window always shows which site you're on, so you can see where you type your password. The same goes for the second window that some sites open to sign you in.

The buttons at the top help you with the page. Point at one to see what it does:

- **Files on This Page** lists all files that the page links to, so you can take several at once.
- **Start Page** goes back to the page where the site begins.
- **Reload** loads the page again.
- **Switch to List** goes back to the app's own list. Only Apple Developer, ipsw.me and macOS Installers have one.

## Built-in sites

| Site | What you get there |
|---|---|
| Apple Developer | A list of all Xcode versions. **Switch to Web Page** opens Apple's own page with everything else. It needs an Apple Account. More in [Download Xcode](download-xcode.md). |
| GitHub | The files of any release, at the end of its page. Private repositories need a sign-in. |
| Hugging Face | Models and data sets. Some of them need a sign-in, and that you accept their terms. More in [Download Hugging Face models](download-hugging-face-models.md). |
| ipsw.me | System files (IPSW) for iPhone, iPad, Mac, Apple TV, HomePod and Vision Pro. No sign-in. More under [Restore a device](#restore-a-device). |
| macOS Installers | All installers that Apple offers for macOS. No sign-in. More under [Install macOS](#install-macos). |

![The list of Xcode versions, each with its date, size and the macOS it needs](images/xcode-light.webp#gh-light-mode-only)
![The list of Xcode versions, each with its date, size and the macOS it needs](images/xcode-dark.webp#gh-dark-mode-only)

The files for Xcode and for all devices come straight from Apple. The lists themselves are kept by [xcodereleases.com](https://xcodereleases.com) and [ipsw.me](https://ipsw.me), which learns the models you look at. The list of macOS installers is Apple's own.

The app keeps each list that it has loaded. So the list opens at once, and you still have it when a site is down. A bar above it then says from when it is. If there is no list to fall back on, the app opens the site's own page instead. Either way, **Try Again** in the bar asks for the newest list.

## Restore a device

To set up an iPhone, iPad or another device again, you need a file with its system. Choose **ipsw.me** in the sidebar, and pick the device. The list shows which versions Apple still lets you install.

There are no files for Apple Watch, for the first HomePod, and for Apple TV 4K, because Apple updates those only over the air.

[Restore an iPhone, iPad or Mac with an IPSW file](restore-with-ipsw.md) has all the steps.

## Install macOS

To install macOS on several Macs, or from a USB stick, you need the full installer. Choose **macOS Installers** in the sidebar, and click **Download** next to a version.

[Download a macOS installer](download-macos-installer.md) helps you to choose the right one, and shows what to do with it.

## Google Drive and Dropbox

Paste the link that someone shared with you, and the app gets the file instead of the page around it. From Dropbox, you also get a whole folder, as a ZIP file.

That works for everything that is open to anyone with the link. If a file is only for certain people:

- **Dropbox:** click **Open Page**. Sign in there with your email address and password, and click the download on the page.
- **Google Drive:** click **Open in Browser**, and download the file there. Google [doesn't let you sign in](#what-doesnt-work) inside other apps.

Google Docs, Sheets and Slides aren't files. For those, click **Open Page**, and choose **File > Download** there. A folder on Google Drive opens as a page, too.

## Add a site

Click **Add Site…** in the sidebar, and enter the address of the page where you sign in or find the downloads. A name is optional.

## Change or remove a site

Right-click a site in the sidebar:

- **Edit…** changes its name, its address and the folder for its files. Sites that came with the app keep their address.
- **Change Download Folder…** picks a folder for this site. **Use Default Folder** undoes that.
- **Open Download Folder** shows its files in the Finder.
- **Sign Out…** is there while you're signed in. Otherwise it's **Clear Cookies…**, if the site has saved some. Sites that you added always have that one, because the app can't tell whether you're signed in there.
- **Remove…** takes it out of the sidebar, and also signs you out. Your downloads stay. If the site came with the app, you can bring it back under **Add Site…**.

## What happens to your sign-in

- You type your password on the site's own page. The app doesn't read or save it.
- Each site has its own cookies, so signing out of one doesn't affect the others.
- aria2, which fetches the file, only gets the cookies that a browser would send along with that link. For Apple, that's just the one that downloads need.
- The saved list of downloads has no cookies in it.

## Downloads that only work in a browser

Some links work a single time, some files come only after you send a form, and some are put together by the page itself. aria2 can't fetch those, so the app's own browser does it.

These downloads use one connection. They can't be paused, and don't continue after you quit the app. If one gets lost, open its page again and click the download there.

## What doesn't work

- **Sign in with Google:** Google blocks it in every app that isn't a full browser. Use the site's own password, or another way to sign in. For [Google Drive](#google-drive-and-dropbox), there is no other way, so files there have to be open to anyone with the link.
