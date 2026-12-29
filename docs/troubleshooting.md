# Troubleshooting

## The app doesn't open

It needs macOS 26 or later and a Mac with Apple silicon. Choose **Apple menu > About This Mac** to see what you have.

If macOS says that `Downloader.app` will damage your computer, that's version 2. See [Coming from version 2](installation.md#coming-from-version-2).

## A site refuses the download

- **The site refused access. The file may be gone, or the link may have expired.** Many download links only work for a short time. Get a new one from the site, or open the site from the sidebar and click the download there.
- **The site doesn't have this file, or shows it only to people who are signed in.** Open the site from the sidebar, sign in, and click the download there.
- **The site sent something else instead of this file.** That is usually a sign-in or error page. Open the site from the sidebar, and start the download there.
- **Hugging Face gives out files over 50 GB only through its own command, hf.** The guide to Hugging Face models shows [how to use it](download-hugging-face-models.md#with-the-hf-command).
- **The site has too much to do right now.** It turned the app away even with a single connection. The app [tries again](usage.md#when-a-site-has-a-problem) by itself for about four hours. If it still says this in red after that, try again later.

## The list isn't available

Usually, the app opens the site's own page when its list can't be loaded. If it says **The List Isn't Available**, that page couldn't be reached either. Check your internet connection, and click **Try Again**.

## Signing in doesn't work

**Sign in with Google** can't work inside the app. The other limits are under [What doesn't work](sites.md#what-doesnt-work).

## It isn't faster than my browser

Many connections only help when the site limits each one. More under [Speed](usage.md#speed).

## The app isn't allowed to save in this folder

Open **System Settings > Privacy & Security > Files & Folders**, and allow the folder for Downloader for Mac.

## The file arrived damaged

The file doesn't match the checksum that the site publishes. Try again. If it happens again, tell the people who published the file. There is more to check under [If it doesn't match](check-sha256-on-mac.md#if-it-doesnt-match).

If the app says that the file **doesn't match the checksum next to it on the site**, the list there may simply be out of date. Try again first. If you trust the site, you can click **Keep Anyway**.

## Xcode was moved to the Trash

The archive isn't the way Apple signed it. It was damaged on the way, or someone has changed it. Click the round arrow to download it again.

## Notifications don't appear

Open **System Settings > Notifications**, choose Downloader for Mac, and allow them. They only come while the app is in the background.

## The Mac doesn't shut down when everything is done

Open **System Settings > Privacy & Security > Automation**, and turn on **loginwindow** for Downloader for Mac. If it's on, another app stopped the shutdown, for example because of a document that isn't saved.

## The app doesn't open at login

Open **System Settings > General > Login Items & Extensions**, and allow Downloader for Mac. It opens in the background, so look for it in the Dock.

## An update can't be installed

Move the app to your Applications folder, and open it from there. macOS doesn't let it replace itself while it runs straight from where the zip was unpacked.

## Something else

[Open an issue](https://github.com/vineetchoudhary/Downloader-for-Mac/issues) with what you did, what the app said, and its version from **Downloader for Mac > About Downloader for Mac**. Leave out links that contain a password or an access key, because everyone can read issues.
