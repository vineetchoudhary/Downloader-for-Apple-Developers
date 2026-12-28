# Troubleshooting

## The app doesn't open

It needs macOS 26 or later and a Mac with Apple silicon. Choose **Apple menu > About This Mac** to see what you have.

If macOS says that `Downloader.app` will damage your computer, that's version 2. See [Coming from version 2](installation.md#coming-from-version-2).

## A site refuses the download

- **The site refused access. The link may have expired.** Many download links only work for a short time. Get a new one from the site, or open the site from the sidebar and click the download there.
- **The site doesn't have this file, or shows it only to people who are signed in.** Open the site from the sidebar, sign in, and click the download there.
- **The site sent something else instead of this file.** That is usually a sign-in or error page. Open the site from the sidebar, and start the download there.

If a site refuses only some of the time, try fewer **Connections per file** in the [settings](settings.md#general).

## Signing in doesn't work

**Sign in with Google** can't work inside the app. The other limits are under [What doesn't work](sites.md#what-doesnt-work).

## It isn't faster than my browser

Many connections only help when the site limits each one. More under [Speed](usage.md#speed).

## The app isn't allowed to save in this folder

Open **System Settings > Privacy & Security > Files & Folders**, and allow the folder for Downloader for Mac.

## The file arrived damaged

The file doesn't match the checksum that the site publishes. Try again. If it happens again, tell the people who published the file.

## An update can't be installed

Move the app to your Applications folder, and open it from there. macOS doesn't let it replace itself while it runs straight from where the zip was unpacked.

## Something else

[Open an issue](https://github.com/vineetchoudhary/Downloader-for-Mac/issues) with what you did, what the app said, and its version from **Downloader for Mac > About Downloader for Mac**. Leave out links that contain a password or an access key, because everyone can read issues.
