"""Adds what the website needs to the pages in docs/ while MkDocs builds it (hooks: in mkdocs.yml).

"What's new" is made from releases/, so a version is described only once. The titles and descriptions for search engines
are here, because GitHub would show them as a table on top of each page.
"""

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
        "Paste or drop a link, pause and resume, what each message means, and when many connections make a download faster."),
    "sites.md": (
        "Downloads that need a sign-in",
        "Sign in to Apple Developer, GitHub, Hugging Face or a site you add, and download its files with aria2."),
    "settings.md": (
        "Settings and aria2 options",
        "The download folder, downloads at once, connections per file, a speed limit, and any other option of aria2."),
    "troubleshooting.md": (
        "When something doesn't work",
        "What to do when a site refuses a download, a sign-in doesn't work, or the app can't save, open or update."),
    "whats-new.md": (
        "What's new in each version",
        "What changed in each version of Downloader for Mac."),
}

log = get_plugin_logger("website")


def on_files(files, config):
    """Adds the page with the notes of every version, the newest first."""
    notes = sorted(RELEASES.glob("*.md"), key=lambda file: [int(part) for part in file.stem.split(".")], reverse=True)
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
