"""Adds what the website needs to the pages in docs/ while MkDocs builds it (hooks: in mkdocs.yml).

"What's new" is made from releases/, so a version is described only once. The titles and descriptions for search engines
are here, because GitHub would show them as a table on top of each page.

In docs/index.md and docs/features.md, {newest} is the newest version, and {new 3.2.0} becomes a label. It disappears by
itself when the next version comes. {demo race} becomes the moving picture docs/overrides/pictures/race.html. The headings
with .feature are listed for search engines.
"""

import re
from pathlib import Path

from mkdocs.plugins import get_plugin_logger
from mkdocs.structure.files import File

RELEASES = Path(__file__).resolve().parents[1] / "releases"

PAGES = {
    "installation.md": (
        "Install, update and remove",
        "Install Downloader for Mac on a Mac with Apple silicon, keep it up to date, and what to know when you come from version 2."),
    "usage.md": (
        "Download any link",
        "Paste a link, choose files from a model or release, work with several downloads at once, what each message means, and when many connections help."),
    "sites.md": (
        "Downloads that need a sign-in",
        "Sign in to Apple Developer, GitHub, Hugging Face or a site you add, and pick a version of Xcode, macOS, iOS, Linux or Android Studio from a list."),
    "settings.md": (
        "Settings and aria2 options",
        "Folders for each site and type of file, a schedule that limits the speed, sleep when everything is done, connections per file, and any other option of aria2."),
    "troubleshooting.md": (
        "When something doesn't work",
        "What to do when a site refuses a download, a sign-in doesn't work, or the app can't save, open or update."),
    "aria2-for-mac.md": (
        "aria2 for Mac, with Homebrew or as an app",
        "aria2 has no official Mac version any more. Install it with Homebrew, use 16 connections the right way, or get it as a free Mac app with a window."),
    "idm-for-mac.md": (
        "IDM for Mac: a free alternative",
        "Internet Download Manager only runs on Windows. See what a free Mac app can do instead, what it can't, and when another app fits better."),
    "download-xcode.md": (
        "Download Xcode without the App Store",
        "Get any version of Xcode from Apple's download page with a free Apple Account, continue after an interruption, and open the .xip or .aea file."),
    "download-macos-installer.md": (
        "Download the full macOS installer",
        "Get the full installer (.pkg) for any macOS from Big Sur to the newest beta, straight from Apple, and make a bootable USB stick with it."),
    "restore-with-ipsw.md": (
        "Restore an iPhone, iPad or Mac with IPSW",
        "Download the IPSW file for your device from Apple, see which versions can still be installed, and restore it with the Finder, step by step."),
    "download-hugging-face-models.md": (
        "Download Hugging Face models on a Mac",
        "Download only the files you need, with an app, the hf command or your browser, and get the model into Ollama, LM Studio, llama.cpp or MLX."),
    "check-sha256-on-mac.md": (
        "Check a SHA-256 or MD5 checksum on a Mac",
        "Show the SHA-256 or MD5 checksum of a file in the Terminal, let your Mac compare SHA-256 with the site, and what to do if it differs."),
    "faster-downloads-on-mac.md": (
        "Faster downloads on a Mac",
        "Find out if your connection or the site is slow, and when 16 connections make a download faster. With measured times and free tools."),
    "resume-download-on-mac.md": (
        "Resume a download on a Mac",
        "Continue an interrupted download in Safari, Chrome, the Terminal or an app, and learn why some downloads start from zero again."),
    "whats-new.md": (
        "What's new in each version",
        "What changed in each version of Downloader for Mac."),
}

log = get_plugin_logger("website")


def notes_of_all_versions():
    """The newest comes first."""
    return sorted(RELEASES.glob("*.md"), key=lambda file: [int(part) for part in file.stem.split(".")], reverse=True)


def on_files(files, config):
    """Adds the page with the notes of every version."""
    notes = notes_of_all_versions()
    versions = [f"## {file.stem} {{ #v{file.stem} }}\n\n{file.read_text(encoding='utf-8')}" for file in notes]
    page = File.generated(config, "whats-new.md", content="\n\n".join(["# What's new", *versions]))
    page.edit_uri = f"../releases/{notes[0].name}"
    files.append(page)
    return files


def on_page_markdown(markdown, page, config, files):
    name = page.file.src_uri
    if name in PAGES:
        page.meta["title"], page.meta["description"] = PAGES[name]
    elif not page.meta.get("description"):
        log.warning(f"'{name}' has no title and description for search engines. Add them to PAGES in Tools/website.py.")
    newest = notes_of_all_versions()[0].stem
    markdown = markdown.replace("{newest}", newest)
    return re.sub(
        r"\{new ([\d.]+)\} ?",
        lambda label: f'<span class="new">New in {label[1]}</span> ' if label[1] == newest else "", markdown)


def on_page_content(html, page, config, files):
    features = re.findall(r'<h[23] class="feature"[^>]*>(.*?)<a class="headerlink"', html)
    if features:
        page.meta["features"] = [re.sub(r"<.*?>", "", feature) for feature in features]
    if "<p>{demo " in html:
        pictures = config.theme.get_env()
        html = re.sub(
            r"<p>{demo ([\w-]+)}</p>",
            lambda demo: pictures.get_template(f"pictures/{demo[1]}.html").render(config=config, base="../" * page.url.count("/")), html)
    return html
