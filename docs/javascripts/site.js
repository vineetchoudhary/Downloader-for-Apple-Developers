// The download buttons lead to the newest release on GitHub. This makes them download its zip right away.
const buttons = document.querySelectorAll("a.download");
if (buttons.length) {
  fetch("https://api.github.com/repos/vineetchoudhary/Downloader-for-Mac/releases/latest")
    .then(answer => answer.json())
    .then(release => release.assets.find(file => /^Downloader-for-Mac-[\d.]+\.zip$/.test(file.name)))     // not the debug symbols
    .then(zip => {
      buttons.forEach(button => { button.href = zip.browser_download_url; });
      const about = document.querySelector(".release");
      if (about) about.textContent = `${zip.name.match(/[\d.]+\d/)[0]} · ${(zip.size / 1e6).toFixed(1)} MB · scanned by Apple`;
    })
    .catch(() => {});     // then they still lead to the release
}

// On a phone, a table that explains something becomes a list, with the first column as its headings. "What it does" is clear
// without words, and the other columns get a label. Tables that compare two things have nothing above their first column, and stay.
for (const table of document.querySelectorAll(".md-typeset table:not([class])")) {
  const heads = [...table.querySelectorAll("th")].map(head => head.textContent);
  if (!heads[0] || (heads.length < 3 && !table.querySelector("td code"))) continue;
  table.dataset.list = "";
  if (heads.length < 3) continue;
  for (const cell of table.querySelectorAll("td + td")) {
    const head = heads[cell.cellIndex];
    if (!head.startsWith("What ")) cell.dataset.label = head;
  }
}

// A click on a picture that's shown smaller than it is shows it large. Another click, or Esc, closes it.
document.addEventListener("click", event => {
  const picture = event.target.closest?.("figure img, .md-content__inner > p > img");
  if (!picture || picture.closest("a") || picture.naturalWidth <= picture.clientWidth) return;
  const box = document.createElement("dialog"), large = document.createElement("img");
  // Where fitting it into the window wouldn't make it larger, it's shown in full size, to scroll in: wide ones on a phone, and long ones.
  const fitted = picture.naturalWidth * Math.min(1, innerWidth * .94 / picture.naturalWidth, innerHeight * .92 / picture.naturalHeight);
  const place = picture.getBoundingClientRect(), isWhole = fitted <= picture.clientWidth * 1.1;
  box.className = isWhole ? "large whole" : "large";
  box.setAttribute("aria-label", picture.alt || "Picture");
  Object.assign(large, {src: picture.currentSrc || picture.src, alt: picture.alt});
  // The pictures have two pixels for each point of the app, for sharp screens. Where they don't fit, that would be far too large.
  if (isWhole && picture.naturalWidth > innerWidth) large.width = picture.naturalWidth / 2;
  box.append(large);
  box.addEventListener("click", () => box.close());
  box.addEventListener("close", () => box.remove());
  document.body.append(box);
  box.showModal();
  // what was clicked is in the middle
  large.decode().then(() => box.scrollTo((event.clientX - place.left) / place.width * box.scrollWidth - innerWidth / 2, (event.clientY - place.top) / place.height * box.scrollHeight - innerHeight / 2)).catch(() => {});
});
