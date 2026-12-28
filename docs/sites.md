# Sites with a login

Some files are only for people who are signed in. Open the site inside the app, sign in, and click the download there.

![Apple's download page inside the app, with Xcode 27.3 at the top](images/apple-light.webp#gh-light-mode-only)
![Apple's download page inside the app, with Xcode 27.3 at the top](images/apple-dark.webp#gh-dark-mode-only)

## Sign in and download

1. Choose the site in the sidebar. Its own pages open in the window.
2. Sign in there, if the file needs it.
3. Click the site's own download button. The download starts in your list.

The title of the window always shows which site you're on, so you can see where you type your password.

## Built-in sites

| Site | What you get there |
|---|---|
| Apple Developer | Xcode and everything else on Apple's download page. Click **View Details** there to see the files. It needs an Apple Account. More in [Download Xcode](download-xcode.md). |
| GitHub | The files of any release. Private repositories need a sign-in. |
| Hugging Face | Models and datasets. Some of them need a sign-in, and that you accept their terms. |

On GitHub, the files are at the end of each release:

![A release page on GitHub inside the app, with the files to download](images/site-light.webp#gh-light-mode-only)
![A release page on GitHub inside the app, with the files to download](images/site-dark.webp#gh-dark-mode-only)

## Add a site

Click **Add Site…** in the sidebar, and enter the address of the page where you sign in or find the downloads. A name is optional.

To take a site off the list, right-click it and choose **Remove Site and Sign Out**. That also deletes its cookies.

## What happens to your sign-in

- You type your password on the site's own page. The app doesn't read or save it.
- Each site has its own cookies, so signing out of one doesn't affect the others.
- aria2, which fetches the file, only gets the cookies that a browser would send along with that link. For Apple, that's just the one that downloads need.
- The saved list of downloads has no cookies in it.

## What doesn't work

- **Sign in with Google:** Google blocks it in every app that isn't a full browser. Use the site's own password, or another way to sign in.
- **Sign-in pages that need a second window:** they open in the same window instead, which some of them can't handle.
- **Files that a page puts together inside the browser:** the app tells you when it meets one. Use your browser for those.
