# Troubleshooting

## The app doesn't open

It needs macOS 26 or later and a Mac with Apple silicon. Choose **Apple menu > About This Mac** to see what you have.

If macOS says that `Downloader.app` will damage your computer, that's version 2. See [Coming from version 2](installation.md#coming-from-version-2).

## A site refuses the download

- **The site refused access. The file may be gone, or the link may have expired.** Many download links only work for a short time. Get a new one from the site, and [continue with that](usage.md#use-a-new-link). What has arrived isn't lost.
- **The site doesn't have this file, or shows it only to people who are signed in.** Open the site from the sidebar, sign in, and click the download there.
- **The site sent something else instead of this file.** That is usually a sign-in or error page. Open the site from the sidebar, and start the download there.
- **Only some people can get this file, and Google doesn't let them sign in here.** Click **Open in Browser**, and download it there. Or ask the owner to share the file with anyone who has the link.
- **Google Drive doesn't give out this file right now.** When many people download a file, Google stops that for up to 24 hours. The owner can also turn off downloads. The link opened in your browser tells you which one it is.
- **Hugging Face gives out files over 50 GB only through its own command, hf.** The guide to Hugging Face models shows [how to use it](download-hugging-face-models.md#with-the-hf-command).
- **The site has too much to do right now.** It turned the app away even with a single connection. The app [tries again](usage.md#when-a-site-has-a-problem) by itself for about four hours. If it still says this in red after that, try again later.

## The list isn't available

When a list can't be loaded, the app usually shows the one from the last time, or opens the site's own page. If it says **The List Isn't Available**, there is no older list, and that page couldn't be reached either. For Linux, there is no such page. Check your internet connection, and click **Try Again**.

## Signing in doesn't work

**Sign in with Google** can't work inside the app, and neither can a small window that asks for a name and password. What you can do then is under [What doesn't work](sites.md#what-doesnt-work).

## It isn't faster than my browser

Many connections only help when the site limits each one. More under [Speed](usage.md#speed).

## The app isn't allowed to save in this folder

Open **System Settings > Privacy & Security > Files & Folders**, and allow the folder for Downloader for Mac.

## The file arrived damaged

The file doesn't match the checksum that the site publishes. Try again. If it happens again, tell the people who published the file. There is more to check under [If it doesn't match](check-sha256-on-mac.md#if-it-doesnt-match).

If the app says that the file **doesn't match the checksum next to it on the site**, the list there may simply be out of date. Try again first. If you trust the site, you can click **Keep Anyway**.

If the file doesn't match **the checksum you have for it**, look at the web page again. The checksum may be for another version, or for another file. The app doesn't delete the file, but don't open it before you know.

If the app says that a file **couldn't be compared**, it may still be fine. For an installer for macOS, Apple's list of checksums didn't arrive. For a checksum of yours, the app couldn't read the file. Then right-click the file, and choose **Compare with Checksum…**. If it says **Not checked yet**, connect the disk that the file is on. The app then does that by itself.

## An archive isn't unpacked

The app only does that if you turn on [Unpack archives](settings.md#general), and not for files that you chose together. It opens ZIP, 7z and tar files, also with `.gz`, `.bz2` or `.xz` at the end. For others, such as `.rar` and `.zst`, you need another program. If it can't unpack one, the row says why, for example because the archive needs a password. The file stays where it is, so you can open it in the Finder.

Many disks on a network have no Trash. There, the archive stays next to what was in it, and the row says so.

## Xcode was moved to the Trash

The archive isn't the way Apple signed it. It was damaged on the way, or someone has changed it. Click the round arrow to download it again.

## Notifications don't appear

Open **System Settings > Notifications**, choose Downloader for Mac, and allow them. They only come while the app is in the background.

## The Mac doesn't shut down when everything is done

Open **System Settings > Privacy & Security > Automation**, and turn on **loginwindow** for Downloader for Mac. If it's on, another app stopped the shutdown, for example because of a document that isn't saved.

## The app doesn't open at login

Open **System Settings > General > Login Items & Extensions**, and allow Downloader for Mac. It opens in the background, so look for it in the Dock.

## An update can't be installed

Quit the app, move it to your Applications folder, and open it from there. macOS doesn't let it replace itself while it runs straight from where the zip was unpacked.

## Something else

[Open an issue](https://github.com/vineetchoudhary/Downloader-for-Mac/issues) with what you did, what the app said, and its version from **Downloader for Mac > About Downloader for Mac**. Leave out links that contain a password or an access key, because everyone can read issues.
