// Moves the pictures of the app on the first page and on the one with all features. Without this script, they stand still.
// They say what the app says, and when it does: see DownloadRow.swift, Amounts.swift and WhenDone.swift in App/Downloader.

const isCalm = matchMedia("(prefers-reduced-motion: reduce)").matches;
const isPhone = matchMedia("(max-width: 44rem)");
const one = (selector, place = document) => place.querySelector(selector);
const all = (selector, place = document) => [...place.querySelectorAll(selector)];
const clamp = (value, from = 0, to = 1) => Math.min(to, Math.max(from, value));

const wait = (ms, signal) => new Promise((goOn, stop) => {
  const timer = setTimeout(goOn, ms);
  signal.addEventListener("abort", () => { clearTimeout(timer); stop(signal.reason); }, {once: true});
});

function whileVisible(element, begin, end = () => {}, threshold = 0) {
  new IntersectionObserver(changes => changes.at(-1).isIntersecting ? begin() : end(), {threshold}).observe(element);
}

// MARK: Amounts

const unitOf = bytes => [[1e9, "GB"], [1e6, "MB"], [1e3, "kB"]].find(([size]) => bytes >= size * .9995) ?? [1, "bytes"];
const number = (bytes, [size], decimals) => (bytes / size).toFixed(decimals);
const decimalsFor = (bytes, [size]) => bytes / size < 99.95 ? 1 : 0;

function sizeText(bytes) {
  const unit = unitOf(bytes);
  return `${number(bytes, unit, decimalsFor(bytes, unit))} ${unit[1]}`;
}
function progressText(done, total) {
  const unit = unitOf(total);
  return `${number(done, unit, decimalsFor(total, unit))} of ${sizeText(total)}`;
}
function speedText(speed) {
  const unit = unitOf(speed);
  return `${number(speed, unit, decimalsFor(speed * 10, unit))} ${unit[1]}/s`;
}
function timeText(seconds) {
  if (seconds < 59.5) return `${Math.max(1, Math.round(seconds))} sec`;
  const minutes = Math.round(seconds / 60);
  return minutes < 60 ? `${minutes} min` : `${Math.floor(minutes / 60)} hr, ${minutes % 60} min`;
}
/** Minutes since midnight, for "18:30". */
const minutes = time => { const [hours, rest] = time.split(":").map(Number); return hours * 60 + rest; };
const clockText = minutes => `${Math.floor(minutes / 60 + 11) % 12 + 1}:${String(Math.floor(minutes % 60)).padStart(2, "0")} ${minutes < 720 ? "AM" : "PM"}`;

// MARK: Rows

const icon = name => `<svg aria-hidden="true"><use href="#icon-${name}"></use></svg>`;
const facts = (download, ...others) => [download.done > 0 && progressText(download.done, download.size), ...others].filter(Boolean).join("  ·  ");
/** What a row says and offers. The files of a model are one row. All but the biggest of them arrive right away. */
const looks = {
  connecting: () => ({bar: "blue", text: "Connecting…"}),
  queued: download => ({bar: "blue", text: facts(download, "Waiting for other downloads")}),
  downloading: download => ({bar: "blue", text: facts(
    download, download.files && !download.isSmall && `${download.files - 1} of ${download.files} files`, speedText(download.speed),
    `${timeText((download.size - download.done) / download.speed)} left`)}),
  offline: download => ({bar: "blue", text: facts(download, "Waiting for the connection…")}),
  paused: download => ({bar: "gray", text: facts(download, "Paused"), button: "play"}),
  retrying: download => ({bar: "orange", tone: "orange", sign: "history", said: `The site isn't working right now (error 503). Tries again at ${download.until}.`, button: "refresh"}),
  checking: download => ({bar: "blue", text: facts(download, "Checking the file…"), button: "spinner"}),
  unpacking: download => ({bar: "blue", text: facts(download, download.isArchive ? "Unpacking…" : "Checking Apple's signature and unpacking…"), button: "spinner"}),
  needsSignIn: ({done}) => ({
    bar: done > 0 && "orange", tone: "orange", sign: "account-alert", said: done > 0 ? "Your sign-in expired. Progress is saved." : "Sign in to download this file.", action: "Sign In"}),
  needsChoice: () => ({sign: "compass-outline", said: "This link opens a web page. Choose the file there.", action: "Open Page"}),
  finished: ({size, files, proof, isInstaller, isArchive}) => ({
    text: [files && `${files} files`, sizeText(size)].filter(Boolean).join("  ·  ") + (proof ? "  ·" : ""), tone: "green", sign: "check-decagram", said: proof, button: "magnify",
    next: isInstaller ? "·  Open it for the installer app" : isArchive && "·  Unpacked"}),
};
const titles = {pause: "Pause", play: "Resume", refresh: "Try Again Now", magnify: "Show in Finder", spinner: "Checking"};

/** One download in a picture. */
class Row {
  /** With something to do on a click, its button is a real one. */
  constructor(element, download, press) {
    this.element = element;
    this.download = download;
    if (!press) return;
    const button = document.createElement("button");
    button.type = "button";
    button.addEventListener("click", () => press(this));
    element.lastElementChild.replaceWith(button);
    this.show();
  }
  static make(download, press) {
    const element = one("#row").content.firstElementChild.cloneNode(true);
    one(".name b", element).textContent = download.name;
    one(".name small", element).textContent = download.source;
    one(".paper", element).dataset.kind = download.kind;
    element.classList.add("coming");
    return new Row(element, download, press).show();
  }
  show(changes) {
    Object.assign(this.download, changes);
    const {bar, text = "", tone = "", sign, said, button = "pause", action, next} = looks[this.download.state](this.download);
    const find = selector => one(selector, this.element);
    find(".bar").hidden = !bar;
    find(".bar").className = `bar ${bar}`;
    find(".bar i").style.width = `${(this.download.done ?? 0) / (this.download.size ?? 1) * 100}%`;
    find(".detail > span").textContent = text;
    find("em").hidden = !said;
    find("em").className = tone;
    find("em span").textContent = said ?? "";
    find(".next").textContent = next || "";
    if (sign) find("em use").setAttribute("href", `#icon-${sign}`);
    const end = this.element.lastElementChild;
    if (end.dataset.shows !== (action ?? button)) {
      end.dataset.shows = action ?? button;
      end.className = action ? "word" : button === "spinner" ? "spinner" : "round";
      end.innerHTML = action ?? (button === "spinner" ? "" : icon(button));
      if (end.type) end.ariaLabel = `${action ?? titles[button]} ${find(".name b").textContent}`;
    }
    return this;
  }
  /** Goes on with the download, in real time. Some files have a last step, which takes a few seconds. */
  tick(seconds) {
    const {state, size, step} = this.download, speed = this.download.usual ??= this.download.speed;
    if (state === step && (this.download.takes -= seconds) <= 0) this.show({state: "finished"});
    if (state !== "downloading") return;
    const done = Math.min(size, this.download.done + speed * seconds);
    this.show(done < size ? {done, speed: speed * (.97 + Math.random() * .06)} : {done, state: step ?? "finished"});
  }
}

/** Two updates a second, like in the app. */
function tickWhileVisible(place, tick) {
  let timer;
  whileVisible(place, () => { clearInterval(timer); timer = setInterval(tick, 500, .5); }, () => clearInterval(timer));
}

// MARK: Texts that choose a picture

/** They take turns, once around, unless someone chooses one. */
function story(place, seconds, show = () => {}) {
  const captions = all(".caption", place);
  let current = -1, mayPlay = !isCalm;
  place.style.setProperty("--time", `${seconds}s`);
  function choose(index) {
    if (index === current) return;
    captions.forEach((caption, other) => {
      caption.classList.toggle("now", other === index);
      caption.closest("section").classList.toggle("shown", other === index);
    });
    show(current = index);
  }
  function chooseByHand(index) {
    mayPlay = false;
    place.classList.remove("playing");
    choose(index);
  }
  captions.forEach((caption, index) => {
    caption.addEventListener("click", () => chooseByHand(index));
    caption.addEventListener("focusin", () => chooseByHand(index));
  });
  place.addEventListener("animationend", event => {
    if (event.animationName !== "fill") return;
    if (current === captions.length - 1) mayPlay = false;
    place.classList.toggle("playing", mayPlay);
    choose((current + 1) % captions.length);
  });
  // On a phone, one swipes from one to the next.
  const strip = one(".captions", place);
  strip.addEventListener("scroll", () => {
    if (!isPhone.matches) return;
    const middle = strip.scrollLeft + strip.clientWidth / 2;
    const nearest = captions.findIndex(caption => caption.closest("section").offsetLeft + caption.offsetWidth - strip.offsetLeft > middle);
    if (nearest >= 0) chooseByHand(nearest);
  }, {passive: true});
  whileVisible(place, () => {
    place.classList.toggle("playing", mayPlay && !isPhone.matches);
    choose(Math.max(current, 0));
  }, () => place.classList.remove("playing"), .3);
}

// MARK: What happens to a link

function linkScenes(place) {
  const app = one(".window", place), rows = one(".rows", app), field = one(".field", app), sheet = one(".sheet", app), website = one(".website", app);
  const status = one(".title small", app), sidebar = one(".side", app);
  let signal, stop = () => {}, downloads = [];

  const press = async element => {
    element.classList.add("pressed");
    // The next scene can cut this one off.
    try { await wait(260, signal); } finally { element.classList.remove("pressed"); }
  };
  const add = download => {
    const row = Row.make(download);
    rows.prepend(row.element);
    downloads.push(row);
    return row;
  };
  async function paste(link) {
    const text = one("span", field);
    text.textContent = link;
    field.classList.add("filled");
    await wait(1100, signal);
    field.classList.remove("filled");
    text.textContent = "Paste a link to download";
  }
  /** Of files on a web page, nobody knows the sizes yet. */
  async function chooseFiles(title, files, chosen) {
    one("b", sheet).textContent = title;
    // Only what belongs together gets a folder. The files on a page don't have to.
    one(".keep", sheet).hidden = !title.includes("/");
    one(".folder", sheet).textContent = title.split("/").at(-1);
    one("small", sheet).textContent = `${files.length} files`;
    one(".files", sheet).innerHTML = files.map(([name, size = ""]) => `<span><i></i>${name}<small>${size}</small></span>`).join("");
    const sum = one(".ends small", sheet), lines = all(".files > span", sheet);
    sum.textContent = "";
    sheet.hidden = false;
    await wait(700, signal);
    let count = 0;
    for (const [index, total] of chosen) {
      lines[index].classList.add("ticked");
      sum.textContent = [`${++count} ${count === 1 ? "file" : "files"}`, total].filter(Boolean).join("  ·  ");
      await wait(chosen.length > 4 ? 90 : 420, signal);
    }
    await wait(500, signal);
    await press(one(".ends .main", sheet));
    sheet.hidden = true;
  }
  /** Like a click in the sidebar. A site that isn't there yet is added, as in the app. */
  function select(name) {
    let entry = one(`[data-name="${name}"]`, sidebar);
    if (!entry) {
      entry = document.createElement("span");
      entry.className = "entry added";
      entry.dataset.name = name;
      entry.innerHTML = icon("web") + name;
      one(".add", sidebar).before(entry);
    }
    one(".on", sidebar).classList.remove("on");
    entry.classList.add("on");
    website.hidden = name === "All";
  }
  function open(title, address, page) {
    select(title);
    one(".title b", website).textContent = title;
    one(".title small", website).textContent = address;
    one(".paged", website).innerHTML = page;
  }

  const scenes = [
    async () => {
      await paste("https://cdimage.ubuntu.com/releases/26.04/release/ubuntu-26.04-desktop-arm64.iso");
      const row = add({name: "ubuntu-26.04-desktop-arm64.iso", source: "cdimage.ubuntu.com", kind: "ISO", state: "connecting", size: 4.161e9, done: 0, proof: "Checksum verified"});
      await wait(900, signal);
      row.show({state: "downloading", speed: 75e6});
    },
    async () => {
      await paste("https://huggingface.co/openai/whisper-large-v3");
      await chooseFiles("openai/whisper-large-v3", [
        ["added_tokens.json", "34.6 kB"], ["config.json", "1.3 kB"], ["generation_config.json", "3.9 kB"], ["merges.txt", "494 kB"], ["model.safetensors", "3.1 GB"],
        ["normalizer.json", "52.7 kB"], ["preprocessor_config.json", "340 bytes"], ["special_tokens_map.json", "2.1 kB"], ["tokenizer.json", "2.5 MB"], ["vocab.json", "1.0 MB"],
      ], [[1, "1.3 kB"], [4, "3.1 GB"], [8, "3.1 GB"]]);
      add({name: "openai/whisper-large-v3", source: "Hugging Face", kind: "", state: "downloading", files: 3, size: 3.0896e9, done: 2.5e6, speed: 75e6, proof: "1 checksum verified"});
    },
    async () => {
      await paste("https://download.developer.apple.com/Developer_Tools/Additional_Tools_for_Xcode_27.3.dmg");
      const row = add({name: "Additional_Tools_for_Xcode_27.3.dmg", source: "Apple Developer", kind: "DMG", state: "needsSignIn", size: 87.4e6});
      await wait(1500, signal);
      await press(row.element.lastElementChild);
      open("Apple Developer", "developer.apple.com", `<div class="login"><i class="big"></i><span></span><span></span><b class="word">Sign In</b></div>`);
      const [name, password] = all(".login span", website);
      await wait(600, signal);
      for (const [entry, letters] of [[name, "you@example.com"], [password, "••••••••••"]]) {
        for (const letter of letters) {
          entry.textContent += letter;
          await wait(45, signal);
        }
      }
      await wait(350, signal);
      await press(one(".word", website));
      select("All");
      row.show({state: "downloading", done: 1e6, speed: 11e6});
    },
    async () => {
      await paste("https://university.example/physics/lectures");
      const row = add({name: "lectures", source: "university.example", kind: "HTML", state: "needsChoice"});
      await wait(1500, signal);
      await press(row.element.lastElementChild);
      const slides = [...Array(8).keys()].map(index => `lecture-${String(index + 1).padStart(2, "0")}.pdf`);
      open("university.example", "university.example", `<i class="big"></i><i></i>${slides.slice(0, 6).map(name => `<u>${name}</u>`).join("")}`);
      await wait(1100, signal);
      await press(one(".toolbar .tools:last-child svg", website));
      await chooseFiles("Physics lectures", slides.map(name => [name]), slides.map((_, index) => [index]));
      select("All");
      row.element.remove();
      add({name: "Physics lectures", source: "university.example", kind: "", state: "downloading", files: 8, size: 40e6, done: 1e6, speed: 5e6});
    },
  ];

  function play(index) {
    stop();
    const scene = new AbortController();
    ({signal} = scene);
    stop = () => scene.abort();
    downloads.forEach(row => row.element.remove());
    downloads = [];
    all(".row:nth-last-child(n+3)", rows).forEach(row => row.remove());     // the one from before the script came
    sheet.hidden = true;
    select("All");
    one(".added", sidebar)?.remove();
    field.classList.remove("filled");
    one("span", field).textContent = "Paste a link to download";
    scenes[index]().catch(() => {});     // someone chose another one
  }
  tickWhileVisible(app, seconds => {
    downloads.forEach(row => row.tick(seconds));
    const active = downloads.map(row => row.download).filter(download => ["connecting", "downloading"].includes(download.state));
    status.textContent = active.length ? [`${active.length} active`, active[0].speed && speedText(active[0].speed)].filter(Boolean).join("  ·  ") : "Nothing active";
  });
  story(place, 9, play);
}

// MARK: One connection against 16

function race(place) {
  const again = one(".again", place), clocks = all("strong", place);
  // Some connections are always a little faster than others.
  all(".run:last-of-type .stripes i", place).forEach((line, index) => line.style.setProperty("--pace", 1 - (index * 7 % 5) / 16));
  function run() {
    place.classList.remove("ready", "running");
    place.offsetWidth;     // so that the lines start over
    place.classList.add("running");
    again.disabled = true;
    const start = performance.now();
    requestAnimationFrame(function count(now) {
      const seconds = Math.max(0, now - start) / 1000;
      clocks.forEach(clock => {
        const end = Number(clock.dataset.seconds);
        clock.textContent = seconds < end ? seconds.toFixed(1) : end;
      });
      if (seconds < 11) requestAnimationFrame(count);
      else again.disabled = false;
    });
  }
  again.addEventListener("click", run);
  again.hidden = false;
  if (isCalm) return;
  place.classList.add("ready");
  let hasRun = false;
  whileVisible(one(".stripes", place), () => {
    if (!hasRun) run();
    hasRun = true;
  }, () => {}, .8);
}

// MARK: An evening

/** A Mac between 5:30 PM and the moment it goes to sleep. Returns what shows a time in between. */
function eveningOn(screen) {
  const at = (hours, minutes) => hours * 60 + minutes;
  const begin = at(17, 30), end = at(20, 5);
  // From when on, how many bytes each of the two files gets in a second.
  const speeds = [
    [begin, 1e6, 1e6],                    // both share the limit
    [at(18, 0), 3e6, 3e6],                // the limit is over
    [at(18, 52), 0, 0],                   // no Wi-Fi
    [at(18, 58), 3e6, 3e6],
    [at(19, 8), 6e6, 0],                  // the second site is down, so the first file gets everything
    [at(19, 29), 6e6, 6e6],
  ];
  const sizes = [18.4e9, 25.7e9];
  const rows = all(".row", screen).map(element => new Row(element, {}));
  const status = one(".title small", screen), limited = one(".limited", screen), clock = one("time", screen), seconds = one(".countdown span b", screen);
  const wifi = one(".menu use[href='#icon-wifi']", screen), arrow = one(".arrow .line", screen);
  let countdown, isOver = false;

  function show(time) {
    const done = [0, 0];
    let now = [0, 0];
    speeds.forEach(([from, ...both], index) => {
      if (time < from) return;
      const until = Math.min(time, speeds[index + 1]?.[0] ?? time);
      both.forEach((speed, file) => { done[file] = Math.min(sizes[file], done[file] + speed * (until - from) * 60); });
      now = both;
    });
    const isOffline = time >= at(18, 52) && time < at(18, 58), isDown = time >= at(19, 8) && time < at(19, 29);
    const states = sizes.map((size, file) => {
      if (done[file] >= size) return {state: "finished", proof: file === 0 && "Checksum verified", isInstaller: file === 0};
      if (isOffline) return {state: "offline"};
      if (isDown && file === 1) return {state: "retrying", until: clockText([at(19, 9), at(19, 14), at(19, 29)].find(next => time < next))};
      const speed = now[file];
      return {state: "downloading", speed: speed > 1e6 ? speed * (1 + .03 * Math.sin(time * 5 + file * 2)) : speed};
    });
    rows.forEach((row, file) => row.show({size: sizes[file], done: done[file], ...states[file]}));
    const active = states.filter(({state}) => state !== "finished"), speed = active.reduce((sum, {speed = 0}) => sum + speed, 0);
    status.textContent = active.length ? [`${active.length} active`, speed && speedText(speed)].filter(Boolean).join("  ·  ") : "Nothing active";
    limited.hidden = time >= at(18, 0);
    clock.textContent = `Mon ${clockText(time)}`;
    wifi.setAttribute("href", isOffline ? "#icon-wifi-off" : "#icon-wifi");
    arrow.style.setProperty("--done", (done[0] + done[1]) / (sizes[0] + sizes[1]) * 100);
    screen.style.setProperty("--t", (time - begin) / (end - begin));
    all(".window, .notice", screen).forEach(part => part.classList.toggle("dark", time >= at(18, 40)));
    screen.classList.toggle("noticed", time >= at(19, 23) + .2 && time < at(19, 28));
    finish(!active.length);
  }

  function finish(isNowOver) {
    if (isNowOver === isOver) return;
    isOver = isNowOver;
    clearInterval(countdown);
    screen.classList.toggle("done", isOver);
    screen.classList.remove("sleeping");
    if (!isOver) return;
    let left = 60;
    seconds.textContent = left;
    countdown = setInterval(() => {
      seconds.textContent = --left;
      if (left === 0) sleep();
    }, 1000);
  }
  function sleep() {
    clearInterval(countdown);
    screen.classList.remove("done");
    screen.classList.add("sleeping");
  }
  one(".countdown .now", screen).addEventListener("click", sleep);
  one(".countdown .cancel", screen).addEventListener("click", () => {
    clearInterval(countdown);
    screen.classList.remove("done");
  });
  one(".asleep", screen).addEventListener("click", () => screen.classList.remove("sleeping"));

  return time => show(clamp(time, begin, end));
}

/** Scrolling moves the clock. It rests while a text is in the middle, so that there's time to read. */
function scrollEvening(place) {
  const show = eveningOn(one(".screen", place));
  const steps = all("[data-time]", place).map(section => ({section, time: minutes(section.dataset.time)}));
  function follow() {
    const top = isPhone.matches ? one(".computer", place).getBoundingClientRect().bottom : 0;
    const eye = (top + innerHeight) / 2;
    const middles = steps.map(({section}) => { const box = section.getBoundingClientRect(); return (box.top + box.bottom) / 2; });
    const next = middles.findIndex(middle => middle > eye);
    if (next < 0) {
      show(steps.at(-1).time);
      mark(steps.length - 1);
    } else if (next === 0) {
      show(steps[0].time - 18 * clamp((middles[0] - eye) / 300));
      mark(0);
    } else {
      const from = steps[next - 1].time, way = 1 - (middles[next] - eye) / (middles[next] - middles[next - 1]);
      show(from + (steps[next].time - from) * clamp((way - .3) / .4));
      mark(way > .5 ? next : next - 1);
    }
  }
  const mark = index => steps.forEach(({section}, other) => section.classList.toggle("now", other === index));
  let isWaiting = false;
  const follows = () => {
    if (isWaiting) return;
    isWaiting = true;
    requestAnimationFrame(() => { isWaiting = false; follow(); });
  };
  place.classList.add("live");
  follow();
  whileVisible(place, () => {
    addEventListener("scroll", follows, {passive: true});
    addEventListener("resize", follows);
    follow();
  }, () => {
    removeEventListener("scroll", follows);
    removeEventListener("resize", follows);
  });
}

/** The same evening, but it passes by itself, in 22 seconds. A click on one of the texts goes to that moment. */
function film(place) {
  const show = eveningOn(one(".screen", place));
  const moments = all("[data-time]", place).map(button => ({button, time: minutes(button.dataset.time)}));
  // From when on in the film it's what time. In between, the clock runs.
  const cut = [[0, "17:30"], [3, "17:46"], [4.5, "18:00"], [7, "18:04"], [8.5, "18:52"], [11, "18:56"], [12.5, "19:09"], [15.5, "19:16"], [17, "19:24"], [19.5, "19:27"], [22, "20:05"]]
    .map(([second, time]) => [second, minutes(time)]);
  let second = 0, last, frame, isOver = isCalm;
  function go(time) {
    show(time);
    const now = moments.findLast(moment => moment.time <= time);
    moments.forEach(({button}) => button.classList.toggle("now", button === now?.button));
  }
  function play(now) {
    second += Math.min(.5, (now - (last ?? now)) / 1000);
    last = now;
    const next = cut.findIndex(([start]) => start > second);
    isOver = next < 0;
    if (isOver) return go(cut.at(-1)[1]);
    const [[from, begin], [to, end]] = [cut[next - 1], cut[next]];
    go(begin + (end - begin) * (second - from) / (to - from));
    frame = requestAnimationFrame(play);
  }
  moments.forEach(({button, time}) => button.addEventListener("click", () => {
    cancelAnimationFrame(frame);
    isOver = true;
    go(time + 2);
  }));
  go(minutes(isCalm ? "18:55" : "17:30"));
  whileVisible(one(".screen", place), () => {
    last = undefined;
    if (!isOver) frame = requestAnimationFrame(play);
  }, () => cancelAnimationFrame(frame), .5);
}

// MARK: Folders

const arrivals = [
  ["Xcode_27.3.xip", "Installers"], ["lecture-03.pdf", "Documents"], ["wwdc2026-102_hd.mp4", "Videos"], ["gh_2.108.0_macOS_arm64.zip", "Archives"], ["episode-41.mp3", "Music"], ["star-map.png", "Pictures"],
  ["ubuntu-26.04-desktop-arm64.iso", "Installers"], ["handbook.epub", "Documents"], ["fonts.7z", "Archives"], ["wwdc2026-215_hd.mp4", "Videos"], ["harbor.jpg", "Pictures"], ["episode-42.mp3", "Music"],
];
/** Where files end up if nothing sorts them: how far from the middle, in percent of the space, and how much they are turned. */
const mess = [[-36, 12, -9], [30, -14, 8], [-14, 26, 5], [38, 22, -12], [-27, -20, 11], [14, 20, -6], [-41, -10, 6], [22, 2, 13], [-6, -18, -8], [41, -8, 4]];

function sorter(place) {
  const lever = one("[role=switch]", place), space = one(".arrivals", place), pile = [];
  const folders = Object.fromEntries(all("[data-name]", place).map(folder => [folder.dataset.name, folder]));
  const counts = {};
  let next = 0, isVisible = false, isBusy = false;
  const pause = ms => new Promise(goOn => setTimeout(goOn, ms));
  const move = (element, frames, options) => element.animate(frames, {fill: "forwards", ...options}).finished;

  /** One new file. It's done as soon as there is room for the next one. */
  async function arrive() {
    const [name, kind] = arrivals[next++ % arrivals.length];
    const file = document.createElement("div");
    file.className = "arrival";
    file.innerHTML = `<span class="paper" data-kind="${name.split(".").at(-1).toUpperCase()}"></span><small>${name}</small>`;
    space.append(file);
    const [paper, label] = file.children;
    await move(file, [{translate: "0 -4rem", opacity: 0}, {translate: "0 0", opacity: 1}], {duration: 420, easing: "cubic-bezier(.2, .8, .3, 1)"});
    await pause(620);
    label.animate({opacity: 0}, {duration: 160, fill: "forwards"});
    if (lever.getAttribute("aria-checked") !== "true") {
      const [x, y, turn] = mess[next % mess.length], box = space.getBoundingClientRect();
      pile.push(file);
      if (pile.length > mess.length - 1) pile.shift().remove();
      return move(file, {translate: `${box.width * x / 100}px ${box.height * y / 100}px`, rotate: `${turn}deg`}, {duration: 500, easing: "cubic-bezier(.3, .7, .3, 1)"});
    }
    await store(file, paper, kind);
  }
  async function store(file, paper, kind) {
    const folder = folders[kind], from = paper.getBoundingClientRect(), to = one("svg", folder).getBoundingClientRect();
    const x = to.left + to.width / 2 - from.left - from.width / 2, y = to.top + to.height * .5 - from.top - from.height / 2;
    await move(paper, [{translate: "0 0", scale: 1, opacity: 1}, {translate: `${x * .75}px ${y * .5}px`, scale: .8, opacity: 1, offset: .6}, {translate: `${x}px ${y}px`, scale: .35, opacity: .2}], {duration: 620, easing: "ease-in"});
    file.remove();
    counts[kind] = (counts[kind] ?? 0) + 1;
    one("small", folder).textContent = counts[kind] === 1 ? "1 file" : `${counts[kind]} files`;
    folder.classList.add("gets");
    setTimeout(() => folder.classList.remove("gets"), 220);
  }
  lever.addEventListener("click", () => lever.setAttribute("aria-checked", lever.getAttribute("aria-checked") !== "true"));
  if (isCalm) return;
  one(".arrival", space).remove();
  whileVisible(place, async () => {
    isVisible = true;
    if (isBusy) return;
    isBusy = true;
    while (isVisible) await arrive();
    isBusy = false;
  }, () => { isVisible = false; }, .5);
}

// MARK: In the menu bar

function menuBar(place) {
  const opener = one("[aria-expanded]", place), panel = one(".panel", place), everything = one(".all", place), speed = one(".ends small", place), line = one(".arrow .line", place), limiter = one(".limit", place), limit = 10e6;
  const [macOS, model] = all(".row", place);
  const press = row => { turn(row, row.download.state === "paused"); show(); };
  const rows = [
    new Row(macOS, {state: "downloading", size: 18.4e9, done: 7.5e9, speed: 46e6, proof: "Checksum verified"}, press),
    new Row(model, {state: "downloading", files: 3, isSmall: true, size: 3.09e9, done: .9e9, speed: 29e6, proof: "1 checksum verified"}, press),
  ];
  rows.forEach(({download}) => { download.full = download.speed; });
  const active = () => rows.filter(({download}) => download.state === "downloading");
  function turn(row, isOn) {
    if (["downloading", "paused"].includes(row.download.state)) row.show({state: isOn ? "downloading" : "paused"});
  }
  /** Those that are running share the limit. */
  function share() {
    const all = active().reduce((sum, {download}) => sum + download.full, 0), part = limiter.ariaPressed === "true" ? Math.min(1, limit / all) : 1;
    active().forEach(({download}) => { download.usual = download.full * part; });
  }
  function show() {
    const sum = key => rows.reduce((sum, {download}) => sum + download[key], 0), isOn = active().length > 0;
    line.style.setProperty("--done", sum("done") / sum("size") * 100);
    speed.textContent = isOn ? speedText(active().reduce((sum, {download}) => sum + download.speed, 0)) : "";
    const isPaused = !isOn && rows.some(({download}) => download.state === "paused");
    everything.disabled = !isOn && !isPaused;
    if (everything.dataset.isPaused === String(isPaused)) return;
    everything.dataset.isPaused = isPaused;
    everything.innerHTML = isPaused ? `${icon("play")}Resume All` : `${icon("pause")}Pause All`;
  }
  opener.addEventListener("click", () => { opener.ariaExpanded = !panel.classList.toggle("closed"); });
  everything.addEventListener("click", () => {
    const isOn = !active().length;
    rows.forEach(row => turn(row, isOn));
    show();
  });
  limiter.addEventListener("click", () => {
    const isOn = limiter.ariaPressed !== "true";
    limiter.ariaPressed = isOn;
    limiter.title = isOn ? "Limited to 10 MB/s. Click for full speed." : "Limit the speed to 10 MB/s";
  });
  tickWhileVisible(place, seconds => {
    share();
    rows.forEach(row => row.tick(seconds));
    show();
  });
}

// MARK: The app to try out

const macOS266 = "Needs macOS 26.6 or later", intel = "Also for Intel Macs";
/** How finished a version is. Its name says that. */
const stageOf = title => /beta/i.test(title) ? "Beta" : title.includes("Canary") ? "Canary" : / (RC|Release Candidate)\b/.test(title) ? "RC" : "Stable";
const aboutStages = {
  Stable: "Only the versions that are finished. The app remembers what you choose here.",
  RC: "Release candidates. The last one usually becomes the stable version.",
  Beta: "Only betas, to try what comes next.",
  Canary: "Canary builds come out almost every week, with the newest things and the most bugs.",
};
/** What a list says above its versions, or about a part of them. */
const remarks = {
  Ubuntu: "The most popular Linux among developers. LTS versions get updates for five years, all others for nine months.",
  Debian: "Stable rather than new. Ubuntu and many others are made from it.",
  Fedora: "Gets new things early, with a new version every six months.",
  Kali: "With tools for testing how secure computers and networks are.",
  "Can be installed": "Apple still signs these versions.",
  "Can't be installed any more": "Apple no longer signs these versions, so the device refuses them.",
};
/** What has to happen to an archive for those who want that. */
const unpacking = {isArchive: true, step: "unpacking", takes: 2};
const sites = {
  "Apple Developer": {
    about: "Xcode", search: "Search Xcode versions", symbol: "hammer", stages: ["All", "Stable", "RC", "Beta"],
    versions: [
      ["Xcode 27.3", "27C47", "Dec 14, 2026", 2.1, macOS266], ["Xcode 27.3 beta 2", "27C5035i", "Nov 16, 2026", 2.1, macOS266], ["Xcode 27.3 beta", "27C5020n", "Nov 3, 2026", 2.1, macOS266],
      ["Xcode 27.2", "27B52", "Oct 29, 2026", 2.0, macOS266], ["Xcode 27.2 Release Candidate", "27B48", "Oct 19, 2026", 2.0, macOS266], ["Xcode 27.1", "27A9275", "Oct 15, 2026", 2.0, macOS266],
      ["Xcode 27.2 beta 3", "27B5038j", "Oct 14, 2026", 2.0, macOS266], ["Xcode 27.2 beta 2", "27B5028f", "Sep 28, 2026", 2.0, macOS266], ["Xcode 27.1 beta", "27A9269", "Sep 18, 2026", 2.0, macOS266],
      ["Xcode 27.2 beta", "27B5019j", "Sep 16, 2026", 2.0, macOS266], ["Xcode 27.0", "27A266a", "Sep 14, 2026", 2.0, macOS266],
    ],
    file: title => `${title.replaceAll(" ", "_")}.xip`, last: {step: "unpacking", takes: 4, proof: "Signed by Apple, unpacked"},
    hint: `Every version of Xcode, betas included. Press <b>Download</b> on one. <a href="download-xcode/">More about Xcode</a>`,
  },
  GitHub: {
    address: "github.com", heading: "cli/cli 2.108.0", list: "cli/cli",
    files: [["gh_2.108.0_checksums.txt", 1971], ["gh_2.108.0_linux_arm64.tar.gz", 13866349], ["gh_2.108.0_macOS_amd64.zip", 15944025], ["gh_2.108.0_macOS_arm64.zip", 14320655], ["gh_2.108.0_macOS_universal.pkg", 29309884], ["gh_2.108.0_windows_amd64.zip", 15420133]],
    hint: `The site's own page opens inside the app. Click a file, or take several with ${icon("tray-arrow-down")}<b>Files on This Page</b>.`,
  },
  "Hugging Face": {
    address: "huggingface.co", heading: "openai/whisper-large-v3", list: "openai/whisper-large-v3",
    files: [["config.json", 1272], ["merges.txt", 493869], ["model.safetensors", 3087130976], ["normalizer.json", 52666], ["preprocessor_config.json", 340], ["tokenizer.json", 2480617], ["vocab.json", 1036558]],
    hint: `A model has many files. Choose with ${icon("tray-arrow-down")}<b>Files on This Page</b>, so that you only get what you need. <a href="download-hugging-face-models/">More about models</a>`,
  },
  "ipsw.me": {
    title: "iPhone 18 Pro Max", about: "iPhone19,7", search: "Search versions", symbol: "cellphone",
    versions: [
      "Can be installed", ["iOS 27.3.1", "24C101", "Dec 22, 2026", 14.1], ["iOS 27.3", "24C69", "Dec 14, 2026", 14.1],
      "Can't be installed any more", ["iOS 27.2.1", "24B156", "Nov 9, 2026", 13.7], ["iOS 27.2", "24B119", "Oct 27, 2026", 13.7],
    ],
    file: (title, build) => `iPhone19,7_${title.split(" ")[1]}_${build}_Restore.ipsw`, last: {step: "checking", takes: 2, proof: "Checksum verified"},
    hint: `The list shows what Apple still lets you install on this iPhone. <a href="restore-with-ipsw/">How to restore a device</a>`,
  },
  "macOS Installers": {
    about: "From Apple", search: "Search versions", symbol: "monitor-arrow-down",
    versions: [
      ["macOS Golden Gate 27.4 beta", "26D5036l", "Dec 22, 2026", 18.8], ["macOS Golden Gate 27.3.1", "26C91", "Dec 21, 2026", 18.0], ["macOS Tahoe 26.7.5", "25G450", "Dec 21, 2026", 18.4, intel],
      ["macOS Sequoia 15.8.5", "24H350", "Dec 21, 2026", 15.7, intel], ["macOS Sonoma 14.8.10", "23J643", "Dec 21, 2026", 13.7, intel], ["macOS Ventura 13.7.8", "22H730", "Aug 27, 2025", 12.2, intel],
    ],
    file: (title, build) => `${title} (${build}).pkg`, last: {step: "checking", takes: 2, proof: "Checksum verified", isInstaller: true},
    hint: `The full installers, from Apple's own list. <a href="download-macos-installer/">What to do with one</a>`,
  },
  Linux: {
    about: "For virtual machines", search: "Search versions", symbol: "console", stages: ["Ubuntu", "Debian", "Fedora", "Kali"],
    remark: "For virtual machines on Macs with Apple silicon, such as in <u>UTM</u>, Parallels or VMware Fusion.",
    versions: [
      "Ubuntu", ["Ubuntu 26.10", "", "", 4.6], ["Ubuntu 26.04.1 LTS", "", "", 4.2],
      ["Ubuntu Server 26.10", "", "", 3.1, "Without a desktop"], ["Ubuntu Server 26.04.1 LTS", "", "", 3.1, "Without a desktop"],
      "Debian", ["Debian 13.8 DVD", "", "", 4.0, "Complete, also installs without internet"], ["Debian 13.8 netinst", "", "", .7, "Small, gets the rest from the internet"],
      "Fedora", ["Fedora Workstation 45", "", "", 3.0, "With the GNOME desktop"], ["Fedora KDE Plasma Desktop 45", "", "", 3.5],
      ["Fedora Workstation 44", "", "", 2.7, "With the GNOME desktop"], ["Fedora KDE Plasma Desktop 44", "", "", 3.1],
      "Kali", ["Kali Linux 2026.4", "", "", 3.8],
    ],
    file: title => `${title.toLowerCase().replace(" lts", "").replaceAll(" ", "-")}-arm64.iso`, last: {step: "checking", takes: 2, proof: "Checksum verified"},
    hint: `For a virtual machine on your Mac. <a href="sites/#linux">More about these systems</a>`,
  },
  "Android Studio": {
    about: "From Google", search: "Search versions", symbol: "tools", stages: ["All", "Stable", "RC", "Beta", "Canary"],
    remark: "By downloading Android Studio, you agree to <u>Google's terms</u>.",
    versions: [
      ["Android Studio Stingray 2 | 2026.3.2 Canary 2", "2026.3.2.2", "Dec 28, 2026", 1.5], ["Android Studio Rabbit 3 | 2026.2.3 Patch 1", "2026.2.3.7", "Dec 17, 2026", 1.5],
      ["Android Studio Stingray 1 | 2026.3.1 RC 1", "2026.3.1.7", "Dec 15, 2026", 1.5], ["Android Studio Stingray 1 | 2026.3.1 Canary 6", "2026.3.1.6", "Dec 10, 2026", 1.5],
      ["Android Studio Rabbit 3 | 2026.2.3", "2026.2.3.6", "Dec 7, 2026", 1.5], ["Android Studio Rabbit 2 | 2026.2.2 Patch 3", "2026.2.2.11", "Nov 25, 2026", 1.5],
      ["Android Studio Meerkat Feature Drop | 2024.3.2 Beta 1", "2024.3.2.9", "Mar 18, 2025", 1.3], ["Android Studio Meerkat | 2024.3.1 Beta 1", "2024.3.1.10", "Jan 22, 2025", 1.3],
    ],
    file: (title, build) => `android-studio-${build}-mac_arm.dmg`, last: {step: "checking", takes: 2, proof: "Checksum verified"},
    hint: `Every version for Apple silicon, from Google. <a href="sites/#android-studio">More about the list</a>`,
  },
};
const examples = [
  {name: "ubuntu-26.04-desktop-arm64.iso", source: "cdimage.ubuntu.com", kind: "ISO", size: 4.161e9, proof: "Checksum verified"},
  {name: "lecture-03.pdf", source: "university.example", kind: "PDF", size: 6.1e6},
  {name: "wwdc2026-102_hd.mp4", source: "devstreaming-cdn.apple.com", kind: "MP4", size: 622e6},
];

/** A small version of the app that works, except that nothing is really downloaded. */
function tryOut(app) {
  const find = selector => one(selector, app), hint = app.nextElementSibling;
  const list = find(".rows"), advice = find(".advice"), stages = find(".stages"), versions = find(".versions"), page = find(".paged"), sheet = find(".sheet"), search = find(".search input"), pauseAll = find(".toolbar .all");
  const kindOf = name => name.split(".").at(-1).toUpperCase().slice(0, 4), say = text => { hint.innerHTML = text; };
  const isOnKeys = () => Boolean(find(":focus-visible"));
  const atOnce = 5, speed = 96e6, open = ["downloading", "queued", "checking", "unpacking"];
  /** Those that belong together stay packed. */
  const isLooseArchive = ({name, files}) => !files && /\.(zip|7z|tar|t?gz|tgz)$/.test(name ?? "");
  let view = "All", examplesUsed = 0, chosen = [], isSignedIn = false, unpacks;     // nobody has said yet what to do with archives

  // Files that arrived long ago, and some that are on their way
  const first = [
    {kind: "XIP", state: "downloading", size: 2.1e9, done: .5e9, speed: 48e6, ...sites["Apple Developer"].last},
    {kind: "", state: "downloading", files: 3, size: 3.09e9, done: .7e9, speed: 48e6, proof: "1 checksum verified"},
    {kind: "DMG", state: "needsSignIn", size: 87.4e6, done: 36e6},
    {kind: "IPSW", state: "paused", size: 25.7e9, done: 9.6e9, ...sites["ipsw.me"].last},
    {kind: "ZIP", state: "finished", size: 14320655, proof: "Checksum verified"},
  ];
  /** The newest comes first. */
  const rows = all(".row", list).map((element, index) => new Row(element, first[index], press));

  function press(row) {
    const {download} = row;
    if (open.includes(download.state) && !["checking", "unpacking"].includes(download.state)) {
      row.show({state: "paused"});
      say("Paused. It goes on where it stopped, even after a restart.");
    } else if (download.state === "paused") {
      row.show({state: "downloading", speed});
      say("And on it goes.");
    } else if (download.state === "needsSignIn") {
      const goesAlong = isOnKeys();
      select("Apple Developer");
      showPage("Apple Developer", "developer.apple.com", `<div class="login"><i class="big"></i><span>you@example.com</span><span>••••••••••</span><button type="button" class="word">Sign In</button></div>`);
      one(".word", page).addEventListener("click", signIn);
      if (goesAlong) one(".word", page).focus();
      say("You sign in on the site's own page. Here, the button is enough.");
    } else if (download.state === "finished") {
      say("In the real app, this shows the file in the Finder.");
    }
    update();
  }
  function signIn() {
    const goesAlong = isOnKeys();
    isSignedIn = true;
    rows.filter(({download}) => download.state === "needsSignIn").forEach(row => row.show({state: "downloading", done: row.download.done ?? 0, speed}));
    select("All");
    if (goesAlong) one("button", list).focus();
    say("You're signed in, so the download goes on by itself.");
  }
  function add(download) {
    const row = Row.make({state: "downloading", done: 0, speed, ...download, ...(isLooseArchive(download) && unpacks && unpacking)}, press), goesAlong = isOnKeys();
    rows.unshift(row);
    list.prepend(row.element);
    if (rows.length > 9) rows.pop().element.remove();
    select("All");
    if (goesAlong) one("button", row.element).focus();
    if (isLooseArchive(download) && unpacks === undefined) advice.hidden = false;
    say(row.download.state === "needsSignIn" ? "This file is behind a login. Press <b>Sign In</b>." : "It's on its way, over up to 16 connections.");
  }
  all("button", advice).forEach((button, index) => button.addEventListener("click", () => {
    advice.hidden = true;
    unpacks = index === 0;
    // The archive that has led to this is unpacked, too, even if it's here already.
    if (unpacks) rows.filter(({download}) => isLooseArchive(download)).forEach(row => row.show({...unpacking, ...(row.download.state === "finished" && {state: "unpacking"})}));
    say(["From now on, archives are unpacked.", "The app asks again in a week at the earliest.", "You can still turn this on in the settings."][index]);
  }));

  function select(name) {
    view = name;
    all(".entry", app).forEach(entry => {
      entry.classList.toggle("on", entry.dataset.name === name);
      entry.ariaCurrent = entry.dataset.name === name;
    });
    sheet.hidden = true;
    search.value = "";
    const site = sites[name];
    find(".back").hidden = name !== "ipsw.me";
    if (site?.files) {
      showPage(name, site.address, `<strong>${site.heading}</strong><i></i>${site.files.map(([file, size], index) => `<button type="button" class="link" data-index="${index}">${file}<small>${sizeText(size)}</small></button>`).join("")}`);
      all(".link", page).forEach(link => link.addEventListener("click", () => {
        const [file, size] = site.files[link.dataset.index];
        add({name: file, source: name, kind: kindOf(file), size, proof: size > 1e5 && "Checksum verified"});
      }));
    } else if (site) {
      app.dataset.view = "versions";
      title(site.title ?? name, site.about);
      search.placeholder = site.search;
      let isOld = false, group;
      const remark = document.createElement("div");
      remark.className = "remark";
      versions.replaceChildren(remark, ...site.versions.map(version => {
        const line = document.createElement("div");
        if (typeof version === "string") {
          isOld = version.startsWith("Can't");
          group = version;
          line.className = "group";
          line.dataset.name = version;
          line.innerHTML = `<b>${version}</b><small>${remarks[version]}</small>`;
          return line;
        }
        const [title, build, date, size, remark] = version, file = site.file(title, build);
        // Those that aren't finished are purple.
        const stage = stageOf(title), badge = ["Beta", "Canary"].includes(stage) ? stage : "";
        const isUnderWay = rows.some(({download, element}) => one(".name b", element).textContent === file && download.state !== "finished");
        line.className = `version${stage === "Stable" ? "" : " beta"}${isOld ? " old" : ""}`;
        line.dataset.stage = group ?? stage;
        line.innerHTML = `${icon(site.symbol)}<div class="about"><div class="name"><b>${title}</b>${badge && `<mark>${badge}</mark>`}</div><div class="detail"><span>${[build, date, `${size.toFixed(1)} GB`, remark].filter(Boolean).join("  ·  ")}</span></div></div><button type="button" class="plain" aria-label="Download ${title}">${isUnderWay ? "In the List" : "Download"}</button>`;
        one("button", line).addEventListener("click", () => isUnderWay ? select("All") : add({
          name: file, source: name, kind: kindOf(file), size: size * 1e9, ...site.last, ...(name === "Apple Developer" && !isSignedIn && {state: "needsSignIn", done: 0})}));
        return line;
      }));
      stages.replaceChildren(...(site.stages ?? []).map(stage => {
        const part = document.createElement("button");
        part.type = "button";
        part.textContent = stage;
        part.addEventListener("click", () => {
          site.stage = stage;
          versions.scrollTop = 0;
          sift();
          say(aboutStages[stage] ?? site.hint);
        });
        return part;
      }));
      sift();
    } else {
      app.dataset.view = "list";
      search.placeholder = "Search downloads";
    }
    [list, versions, page].forEach(part => { part.scrollTop = 0; });
    say(site?.hint ?? {All: "Everything you download is in one list.", Active: "What is on its way right now.", Finished: "What has arrived. The app checks files that have a checksum."}[name]);
    update();
  }
  /** Shows the versions that someone wants to see. The search looks through all of them. */
  function sift() {
    const {stages: choices, stage = choices?.[0] ?? "All"} = sites[view], query = search.value.toLowerCase();
    stages.hidden = !choices || query !== "";
    all("button", stages).forEach(part => { part.ariaPressed = part.textContent === stage; });
    all(".version", versions).forEach(line => {
      line.hidden = query ? !line.textContent.toLowerCase().includes(query) : stage !== "All" && line.dataset.stage !== stage;
    });
    // A heading is only needed for what is below it, and not if it's the same as what is chosen above.
    all(".group", versions).forEach(line => {
      line.hidden = Boolean(choices) && !query || !all(`.version[data-stage="${line.dataset.name}"]`, versions).some(({hidden}) => !hidden);
    });
    const {remark} = sites[view], first = !query && choices && remarks[stage];
    one(".remark", versions).hidden = !remark;
    one(".remark", versions).innerHTML = `${first ? `<p class="first">${first}</p>` : ""}<p>${remark}</p>`;
  }
  function title(name, about) {
    find(".title b").textContent = name;
    find(".title small").textContent = about;
  }
  function showPage(name, address, content) {
    app.dataset.view = "page";
    title(name, address);
    find(".choose").disabled = !sites[name].files;
    page.innerHTML = content;
  }

  /** The oldest come first, and share the connection. The others wait. */
  function share() {
    const waiting = rows.filter(({download}) => ["downloading", "queued"].includes(download.state)).reverse();
    const usual = speed / Math.min(waiting.length, atOnce);
    waiting.forEach((row, index) => {
      const state = index < atOnce ? "downloading" : "queued";
      if (row.download.state !== state || row.download.usual !== usual) row.show({state, usual, speed: usual});
    });
  }
  /** Shows what is in the list now, and what is going on. */
  function update() {
    share();
    const active = rows.filter(({download}) => open.includes(download.state)), running = active.filter(({download}) => download.state === "downloading");
    one(".entry[data-name=Active] i", app).textContent = active.length || "";
    // Only if it changes. A click gets lost if what was pressed isn't there any more on release.
    const isPaused = !active.length && rows.some(({download}) => download.state === "paused");
    if (pauseAll.ariaLabel.startsWith("Resume") !== isPaused) {
      pauseAll.innerHTML = icon(isPaused ? "play" : "pause");
      pauseAll.ariaLabel = isPaused ? "Resume all downloads" : "Pause all downloads";
    }
    pauseAll.disabled = !active.length && !isPaused;
    if (app.dataset.view !== "list") return;
    title(view === "All" ? "Downloads" : view, active.length ? [`${active.length} active`, running.length && speedText(running.reduce((sum, {download}) => sum + download.speed, 0))].filter(Boolean).join("  ·  ") : "Nothing active");
    const query = search.value.toLowerCase();
    rows.forEach(({element, download}) => {
      const isHere = view === "All" || (view === "Active" ? open.includes(download.state) : download.state === "finished");
      element.hidden = !isHere || !one(".name", element).textContent.toLowerCase().includes(query);
    });
  }

  app.addEventListener("click", event => {
    const entry = event.target.closest(".entry"), press = event.target.closest("button");
    if (entry?.dataset.name) select(entry.dataset.name);
    else if (entry) say("In the real app, you can add any site here.");
    else if (press?.matches(".toggle:not(.back)")) app.classList.toggle("wide");
    else if (press?.matches(".sort")) say("Sorts your sites by name, or by the day when you added them.");
    else if (press?.matches(".back")) say("In the real app, you choose from all iPhones, iPads, Macs and more here.");
    else if (press?.matches(".switch")) say("In the real app, this opens the site's own page, in the same window.");
    else if (press?.matches(".start, .reload")) say("The real page loads again. This one is only drawn.");
    else if (event.target.closest(".name")?.closest(".row")?.firstElementChild.dataset.kind === "") say("In the real app, this opens the list of its files.");
  });
  search.addEventListener("input", () => {
    if (app.dataset.view === "list") update(); else sift();
  });
  pauseAll.addEventListener("click", () => {
    const active = rows.filter(({download}) => ["downloading", "queued"].includes(download.state));
    if (active.length) active.forEach(row => row.show({state: "paused"}));
    else rows.filter(({download}) => download.state === "paused").forEach(row => row.show({state: "downloading", speed}));
    say(active.length ? "All paused, with one click." : "And on they go.");
    update();
  });
  find(".toolbar .folder").addEventListener("click", () => say("In the real app, this opens the folder with your files."));
  find(".paste").addEventListener("click", () => add({...examples[examplesUsed++ % examples.length]}));

  // Choosing from many files. They come from the links on a page, so nobody knows their sizes yet.
  function count() {
    const ticked = all("input", sheet).filter(box => box.checked).length;
    one(".ends small", sheet).textContent = ticked ? `${ticked} ${ticked === 1 ? "file" : "files"}` : "";
    one(".main", sheet).disabled = !ticked;
    one(".every", sheet).textContent = ticked === chosen.length ? "Select None" : "Select All";
    return ticked;
  }
  find(".choose").addEventListener("click", () => {
    chosen = sites[view].files;
    one("b", sheet).textContent = sites[view].list;
    one("small", sheet).textContent = `${chosen.length} files`;
    one(".files", sheet).innerHTML = chosen.map(([file]) => `<label><input type="checkbox"><i></i>${file}</label>`).join("");
    sheet.hidden = false;
    count();
    if (isOnKeys()) one("input", sheet).focus();
    say("Tick what you need.");
  });
  sheet.addEventListener("keydown", event => {
    if (event.key !== "Escape") return;
    sheet.hidden = true;
    find(".choose").focus();
  });
  one(".files", sheet).addEventListener("change", count);
  one(".every", sheet).addEventListener("click", () => {
    const isOn = count() < chosen.length;
    all("input", sheet).forEach(box => { box.checked = isOn; });
    count();
  });
  one(".cancel", sheet).addEventListener("click", () => { sheet.hidden = true; });
  one(".main", sheet).addEventListener("click", () => {
    const files = chosen.filter((_, index) => all("input", sheet)[index].checked), size = files.reduce((sum, [, size]) => sum + size, 0);
    const verified = files.filter(([, size]) => size > 1e5).length;
    if (files.length === 1) return add({name: files[0][0], source: view, kind: kindOf(files[0][0]), size, proof: verified && "Checksum verified"});
    add({name: sites[view].list, source: view, kind: "", files: files.length, size,
      proof: verified === files.length ? "Checksums verified" : verified && `${verified} ${verified === 1 ? "checksum" : "checksums"} verified`});
  });

  tickWhileVisible(app, seconds => {
    rows.forEach(row => row.tick(seconds));
    update();
  });
  update();
  say("This isn't a picture. Click around.");
  hint.ariaLive = "polite";     // from now on, screen readers say what it says
}

// MARK: The page itself

/** The page arrives as you scroll, like a download. */
function dock(place) {
  const features = all(".tour .feature"), text = one(".detail span", place), end = one("em", place), bar = one(".bar i", place);
  const first = one("#links"), last = one(".finale");
  place.classList.add("away");
  place.hidden = false;
  let isWaiting = false;
  function show() {
    isWaiting = false;
    const from = first.getBoundingClientRect(), to = last.getBoundingClientRect();
    const seen = features.filter(feature => feature.getBoundingClientRect().top < innerHeight * .8).length;
    bar.style.width = `${clamp((innerHeight - from.top) / (to.top - from.top)) * 100}%`;
    text.textContent = `${seen} of ${features.length} features`;
    end.hidden = seen < features.length;
    place.classList.toggle("away", from.bottom > innerHeight * .75 || to.top < innerHeight * .85);
  }
  addEventListener("scroll", () => {
    if (isWaiting) return;
    isWaiting = true;
    requestAnimationFrame(show);
  }, {passive: true});
  show();
}

for (const [selector, begin] of Object.entries({
  ".try": tryOut, ".film": film, "#links": linkScenes, ".race": race, ".evening": scrollEvening, ".pictures": place => story(place, 7), ".sorter": sorter, ".desk": menuBar, ".dock": dock,
})) {
  const place = one(selector);
  if (place) begin(place);
}
