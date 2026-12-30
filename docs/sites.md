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
- **Switch to List** goes back to the app's own list. Only Apple Developer, ipsw.me, macOS Installers, Linux and Android Studio have one.

## Built-in sites

| Site | What you get there |
|---|---|
| Apple Developer | A list of all Xcode versions. **Switch to Web Page** opens Apple's own page with everything else. It needs an Apple Account. More in [Download Xcode](download-xcode.md). |
| GitHub | The files of any release, at the end of its page. Private repositories need a sign-in. |
| Hugging Face | Models and data sets. Some of them need a sign-in, and that you accept their terms. More in [Download Hugging Face models](download-hugging-face-models.md). |
| ipsw.me | System files (IPSW) for iPhone, iPad, Mac, Apple TV, HomePod and Vision Pro. No sign-in. More under [Restore a device](#restore-a-device). |
| macOS Installers | All installers that Apple offers for macOS. No sign-in. More under [Install macOS](#install-macos). |
| Linux | The newest installers of Ubuntu, Debian, Fedora and Kali for virtual machines on your Mac. No sign-in. More under [Linux](#linux). |
| Android Studio | A list of all versions for Macs with Apple silicon. No sign-in. More under [Android Studio](#android-studio). |

![The list of Xcode versions, each with its date, size and the macOS it needs. Buttons above it show all versions, stable ones, release candidates or betas.](images/xcode-light.webp#gh-light-mode-only)
![The list of Xcode versions, each with its date, size and the macOS it needs. Buttons above it show all versions, stable ones, release candidates or betas.](images/xcode-dark.webp#gh-dark-mode-only)

The buttons above the lists of Xcode and Android Studio choose what you see: all versions, only stable ones, release candidates (RC) or betas. Android Studio also has Canary builds. For Linux, they choose the system. The app remembers that for each list. The search field looks through all versions.

The files for Xcode and for all devices come straight from Apple. The lists themselves are kept by [xcodereleases.com](https://xcodereleases.com) and [ipsw.me](https://ipsw.me), which learns the models you look at. The list of macOS installers is Apple's own. Each Linux system comes from those who make it. JetBrains keeps the list for Android Studio, and the files come from Google.

The app keeps each list that it has loaded. So the list opens at once, and you still have it when a site is down. A bar above it then says from when it is. If there is no list to fall back on, the app opens the site's own page instead. For Linux, there is no such page. **Try Again** always asks for the newest list.

## Restore a device

To set up an iPhone, iPad or another device again, you need a file with its system. Choose **ipsw.me** in the sidebar, and pick the device. The list shows which versions Apple still lets you install.

There are no files for Apple Watch, for the first HomePod, and for Apple TV 4K, because Apple updates those only over the air.

[Restore an iPhone, iPad or Mac with an IPSW file](restore-with-ipsw.md) has all the steps.

## Install macOS

To install macOS on several Macs, or from a USB stick, you need the full installer. Choose **macOS Installers** in the sidebar, and click **Download** next to a version.

[Download a macOS installer](download-macos-installer.md) helps you to choose the right one, and shows what to do with it.

## Linux

To run Linux on your Mac, you need two things: a program for virtual machines, such as [UTM](https://mac.getutm.app), which is free, Parallels or VMware Fusion, and an installer for Apple silicon. Choose **Linux** in the sidebar, pick a system above the list, and click **Download** next to a version.

![The versions of Ubuntu, with the size of each file. Buttons above them lead to Debian, Fedora and Kali.](images/linux-light.webp#gh-light-mode-only)
![The versions of Ubuntu, with the size of each file. Buttons above them lead to Debian, Fedora and Kali.](images/linux-dark.webp#gh-dark-mode-only)

| System | Good to know |
|---|---|
| Ubuntu | The most popular one [among developers](https://survey.stackoverflow.co/2025/technology). LTS versions get updates for five years, all others for nine months. Ubuntu Server comes without a desktop. |
| Debian | Stable rather than new. The DVD has all you need. The one called netinst is small, and gets the rest from the internet. |
| Fedora | Gets new things early. Workstation has the GNOME desktop, and the other one has KDE Plasma. |
| Kali | Has tools for testing how secure computers and networks are. |

The files come from those who make each system, or from a mirror that they choose. The app compares each one with the checksum that they publish. **Switch to Web Page** opens the guides of UTM, which show how to set up a virtual machine.

These installers are only for Macs with Apple silicon. For an Intel Mac or a PC, you need the one for x64 from the system's own website.

## Android Studio

Choose **Android Studio** in the sidebar, and click **Download** next to a version. Those with a blue symbol are stable. A purple symbol means that a version isn't finished, such as the weekly Canary builds.

To see only one kind, use the buttons above the list. Under **Beta**, there are only older versions, because Google has gone from Canary straight to RC since March 2025.

The list goes back to 2021, when the first version for Apple silicon came out. When you download one, you agree to [Google's terms](https://developer.android.com/studio/terms). To install it, open the file, and drag Android Studio into the Applications folder.

The first time, it can take a few seconds until the list is there. After that, it opens at once.

## Google Drive and Dropbox

Paste the link that someone shared with you, and the app gets the file instead of the page around it. From Dropbox, you also get a whole folder, as a ZIP file.

That works for everything that is open to anyone with the link. If a file is only for certain people:

- **Dropbox:** click **Open Page**. Sign in there with your email address and password, and click the download on the page.
- **Google Drive:** click **Open in Browser**, and download the file there. Google [doesn't let you sign in](#what-doesnt-work) inside other apps.

Google Docs, Sheets and Slides aren't files. For those, click **Open Page**, and choose **File > Download** there. A folder on Google Drive opens as a page, too.

## Amazon S3 and Google Cloud

Data sets, models and nightly builds are often in public cloud storage. Paste the link to a folder there, and tick the files you want. You can use a link from a command, such as `s3://1000genomes/release/20130502/` or `gs://gcp-public-data-landsat/LC08/`, a web address, or a link from Google's console.

![A public folder in Amazon S3, with the folders and files in it](images/bucket-light.webp#gh-light-mode-only)
![A public folder in Amazon S3, with the folders and files in it](images/bucket-dark.webp#gh-dark-mode-only)

If a folder has up to 1,000 files, you see all of them at once, with those in the folders below. If it has more, you see the folders in it. Click one to open it, and use the arrow at the top to go back. What you have ticked stays ticked in the meantime, and on your Mac, the files keep their folders.

You don't need an account, but the storage has to be open to everyone. Some places give out single files, but don't show what is in a folder. Private files only work with a signed link to the file.

## Add a site

Click **Add Site…** in the sidebar, and enter the address of the page where you sign in or find the downloads. A name is optional.

## Change or remove a site

Right-click a site in the sidebar:

- **Edit…** changes its name, its address and the folder for its files. Sites that came with the app keep their address.
- **Change Download Folder…** picks a folder for this site. **Use Default Folder** undoes that.
- **Open Download Folder** shows its files in the Finder.
- **Sign Out…** is there while you're signed in. Otherwise it's **Clear Cookies…**, if the site has saved some. Sites that you added always have that one, because the app can't tell whether you're signed in there.
- **Remove…** takes it out of the sidebar, and also signs you out. Your downloads stay. If the site came with the app, you can bring it back under **Add Site…**.

## Sort the sites

The sites in the sidebar are sorted by name. To sort them by the date when they were added, click the arrows next to **Sites**, or choose **View > Sort Sites By** in the menu bar. A site that you remove and add again counts as new.

Older versions of the app didn't keep any dates. When you update to 3.3.0, all your sites get the date of that day.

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
- **A small window that asks for a name and password:** some servers use that instead of a page. The app can't answer it, so download these files in your browser.
