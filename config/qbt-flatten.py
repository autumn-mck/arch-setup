#!/usr/bin/env python3
"""qbt-flatten: clean up release names and drop wrapper folders, as qBittorrent adds torrents.

Usage:
  qbt-flatten <torrent-id>                  run by qBittorrent on torrent added ("%K")
  qbt-flatten --all [--dry-run] [--clean]   every torrent; --clean also deletes leftovers
  qbt-flatten --junk [--dry-run]            remove files matching the excluded file names
"""
import contextlib
import difflib
import fnmatch
import itertools
import json
import os
import re
import string
import sys
import time
import urllib.parse
import urllib.request

API = os.environ.get("QBT_API", "http://127.0.0.1:8080/api/v2")
VIDEO = {".mkv", ".mp4", ".avi", ".m4v", ".mov", ".wmv", ".ts", ".webm", ".mpg", ".mpeg"}
SUBS = {".srt", ".ass", ".ssa", ".sub", ".idx", ".vtt", ".sup"}
MIN_VIDEO = 50 * 1024**2
LOG = os.path.join(os.environ.get("XDG_STATE_HOME", os.path.expanduser("~/.local/state")), "qbt-flatten.log")
MAX_YEAR = time.localtime().tm_year + 1

# Release tags, matched in any case...
TAGS = re.compile(r"""(?ix)^(
    \d{3,4}[pi] | 4k | uhd | hdr(10)?\+? | dv | dovi | sdr | \d{1,2}bit |
    hevc | avc | [xh]\.?26[45] | av1 | xvid | divx |
    web(-?(dl|rip))? | blu-?ray | bd(rip|remux)? | brrip | dvd(rip|scr)? | hdtv | hdrip | remux |
    amzn | nf | dsnp | hmax | atvp | pcok | itunes |
    aac[\d.]* | e?ac-?3 | ddp?[\d.+]* | dts(-?hd)? | truehd | atmos | flac | opus | mp3
)$""")
# ...and only in capitals, so "Max" or "Proper" in a title survive.
WEAK = {"PROPER", "REPACK", "INTERNAL", "LIMITED", "EXTENDED", "UNRATED", "REMASTERED", "IMAX",
        "COMPLETE", "MULTI", "DUAL", "ITA", "ENG", "FRE", "GER", "SPA", "SUBS", "MA"}
EPISODE = re.compile(r"(?i)(?<![a-z0-9])s(\d{1,2})[ ._-]?e(\d{1,3})(?:-?e(\d{1,3}))?(?!\d)|(?<![\dx])(\d{1,2})x(\d{2})(?!\d)")
SEASON = re.compile(r"(?i)^s\d{1,2}(-s?\d{1,2})?$")
# Releases that may carry translated episode titles.
FOREIGN = re.compile(r"""(?x)(?<![A-Za-z])(
    [Ii]TA | FRE | FRA | VFF | VOSTFR | GER | DEU | SPA | ESP | POR | RUS | PL | M[Uu]LT[Ii] |
    (?i:italian | (true)?french | german | spanish | castellano | latino | portuguese | dublado | polish | russian)
)(?![A-Za-z])""")
GENERIC = re.compile(r"(?i)^(episode|ep|part|chapter)\s*\d+$")
LANG = {"en", "eng", "english", "forced", "sdh", "cc", "hi", "fr", "fre", "french", "de", "ger",
        "german", "es", "spa", "spanish", "it", "ita", "italian", "nl", "dut", "pt", "por"}


def dotted(name):
    return " " not in name.strip() and name.count(".") >= 2


def words(name, dots):
    """Split a release name into words, minus [tags], brackets and 'site.org - ' prefixes."""
    name = re.sub(r"\[[^\]]*\]", " ", name)
    name = re.sub(r"(?i)^\s*(www\.)?[\w-]+\.(org|com|net|to|top|mx|ag|cc|li)\s+-\s+", " ", name)
    name = re.sub(r"[_()]", " ", name)
    if dots:
        name = name.replace(".", " ")
    return [w.strip("-–") for w in name.split() if w.strip("-–+")]


def is_tag(w, weak=False):
    return bool(TAGS.match(w) or TAGS.match(w.split("-")[0])) or (weak and w.strip(".,") in WEAK)


def is_year(w):
    return w.isdigit() and len(w) == 4 and 1900 <= int(w) <= MAX_YEAR


def join(ws):
    s = " ".join(ws).strip(" -.,")
    return string.capwords(s) if s.islower() or s.isupper() else s


def safe(name):
    name = name.replace("/", "-").replace(":", " -")
    return re.sub(r'[?*<>|"\\]', "", name).strip(" .")


def ext(name):
    return os.path.splitext(name)[1].lower()


def stem(path):
    return os.path.splitext(os.path.basename(path))[0]


def looks_like_release(name):
    return "[" in name or dotted(name) or any(is_tag(w) for w in words(name, False))


def parse_movie(name):
    """'Blade.Runner.2049.2017.1080p...' -> 'Blade Runner 2049 (2017)'"""
    ws = words(name, dotted(name))
    end = next((i for i, w in enumerate(ws) if is_tag(w)), len(ws))
    years = [i for i in range(1, end) if is_year(ws[i])]
    if years:
        return f"{join(ws[:years[-1]])} ({ws[years[-1]]})"
    return join(ws[:end]) if 0 < end < len(ws) else None


def parse_show(name):
    """'Good Omens 2019 S01-S03 Complete 1080p' -> ('Good Omens', '2019')"""
    m = EPISODE.search(name)
    ws = words(name[:m.start()] if m else name, dotted(name))
    end = len(ws)
    for i, (w, nxt) in enumerate(zip(ws, ws[1:] + [""])):
        # "Show Series 1", but not "A Series of Unfortunate Events"
        series = w.lower() == "series" and (not nxt or nxt.isdigit() or SEASON.match(nxt))
        if series or SEASON.match(w) or w.lower() in ("season", "seasons") or is_tag(w, weak=True):
            end = i
            break
    show, rest = ws[:end], ws[end:]
    if len(show) > 1 and is_year(show[-1]):
        return join(show[:-1]), show[-1]
    return join(show), next((w for w in itertools.takewhile(lambda w: not is_tag(w), rest) if is_year(w)), None)


def parse_episode(name):
    """'Show.S01E09.Humanity.1080p...' -> (1, [9], 'Humanity')"""
    if not (m := EPISODE.search(name)):
        return None
    s, e1, e2, xs, xe = m.groups()  # S01E02(-E03) or 1x02
    season, eps = (int(s), [int(e) for e in (e1, e2) if e]) if s else (int(xs), [int(xe)])
    rest = words(name[m.end():], dotted(name))
    title = join(itertools.takewhile(lambda w: not is_tag(w, weak=True), rest))
    return season, eps, "" if GENERIC.match(title) else title


def squash(s):
    return re.sub(r"^the\b|[^a-z0-9]", "", s.lower())


def similar(a, b):
    return difflib.SequenceMatcher(None, squash(a), squash(b)).ratio()


def tvmaze(show, year):
    """-> (show name, premiere year, {(season, episode): title}, whether the name is a sure match), or None."""
    def premiered(s):
        return (s.get("premiered") or "")[:4]

    def rank(s):
        """0: same name, 1: same name plus a subtitle ('Arcane: League of Legends'), 2: near miss."""
        if squash(s["name"]) == squash(show):
            return 0
        if squash(re.split(r":| - ", s["name"])[0]) == squash(show):
            return 1
        # Only trust a near miss if the year agrees ('Arcane' 2021 != 'Arcanes' 2025).
        if similar(show, s["name"]) >= 0.85 and (not year or premiered(s) == year):
            return 2
        return None

    try:
        hits = fetch(f"https://api.tvmaze.com/search/shows?q={urllib.parse.quote(show)}")
        hits = [(r, premiered(s) != year, s) for h in hits if (r := rank(s := h["show"])) is not None]
        if not hits:
            return None
        r, _, s = min(hits, key=lambda h: h[:2])
        eps = fetch(f"https://api.tvmaze.com/shows/{s['id']}/episodes")
    except Exception as e:  # offline etc.: keep the release's names
        log(f"  tvmaze lookup failed for {show!r}: {e!r}")
        return None
    titles = {(e["season"], e["number"]): e["name"] for e in eps if e.get("number") and e.get("name")}
    return (show if r == 1 else s["name"]), premiered(s) or None, titles, r < 2


def episode_names(source, videos):
    """-> (torrent name, {video index: new file stem}), or None if these aren't all episodes."""
    eps = {f["index"]: parse_episode(stem(f["name"])) for f in videos}
    if not all(eps.values()):
        return None
    show, year = parse_show(source)
    if not show:
        show, year = parse_show(stem(videos[0]["name"]))
    if not show:
        return None
    titles = {}
    if found := tvmaze(show, year):
        name, premiered, looked_up, sure = found
        # If most titles the release already carries disagree, it's the wrong show,
        # unless they're just translated: then TVmaze's English ones are wanted.
        translated = sure and any(FOREIGN.search(n) for n in [source] + [stem(f["name"]) for f in videos])
        pairs = [(t, looked_up[season, nums[0]]) for season, nums, t in eps.values()
                 if t and (season, nums[0]) in looked_up]
        if pairs and not translated and 2 * sum(similar(a, b) >= 0.6 for a, b in pairs) < len(pairs):
            log(f"  tvmaze: {name!r} doesn't match the episode titles of {show!r}, ignoring it")
        else:
            show, year, titles = name, year or premiered, looked_up
    show = safe(show)

    labels, stems = {}, {}
    for i, (season, nums, title) in eps.items():
        looked_up = [titles.get((season, n)) for n in nums]
        if all(looked_up) and not GENERIC.match(looked_up[0]):
            title = safe(" & ".join(dict.fromkeys(looked_up)))
        labels[i] = f"S{season:02d}" + "-".join(f"E{n:02d}" for n in nums)
        stems[i] = labels[i] + (f" - {title}" if title else "")

    if len(videos) == 1:
        i = videos[0]["index"]
        return f"{show} {labels[i]}", {i: f"{show} {stems[i]}"}
    seasons = sorted({season for season, _, _ in eps.values()})
    span = f"S{seasons[0]:02d}" + (f"-S{seasons[-1]:02d}" if len(seasons) > 1 else "")
    return f"{show} {span}" + (f" ({year})" if year else ""), stems


def sub_suffix(sub_stem):
    """Keep '.en.forced'-style language tags from a subtitle's name."""
    parts = re.split(r"[ ._-]", sub_stem)
    keep = list(itertools.takewhile(lambda p: p.lower() in LANG, reversed(parts)))
    return "".join(f".{p}" for p in reversed(keep))


def video_for(sub, videos):
    """The video a subtitle belongs to: same folder, and named after it or the only one there."""
    same_dir = [v for v in videos if os.path.dirname(v["name"]) == os.path.dirname(sub["name"])]
    named = [v for v in same_dir if stem(sub["name"]).startswith(stem(v["name"]))]
    match = named or (same_dir if len(same_dir) == 1 else [])
    return match[0] if len(match) == 1 else None


def plan(info, files):
    """-> (new torrent name, {file index: new path}, leftover files, why not flattened)"""
    parts = [f["name"].split("/") for f in files]
    root = parts[0][0] if all(len(p) > 1 and p[0] == parts[0][0] for p in parts) else None
    wanted = [f for f in files if f["priority"] > 0]
    videos = [f for f in wanted if ext(f["name"]) in VIDEO and f["size"] >= MIN_VIDEO]
    source = root or info["name"]

    new_name, stems = None, {}
    if videos and looks_like_release(source):
        new_name, stems = episode_names(source, videos) or (parse_movie(source), {})
        if not stems and len(videos) == 1:  # a movie: name the file after it too
            if new_name := new_name or parse_movie(stem(videos[0]["name"])):
                stems = {videos[0]["index"]: new_name}

    if not root:
        why = "already flat"
    elif len(videos) != 1:
        why = f"{len(videos)} videos"
    elif any(f["name"].count("/") > 1 for f in wanted):
        why = "has wanted files in subfolders"
    else:
        why = None

    if why:
        moving, leftovers = files, []
    else:
        moving = [videos[0]] + [f for f in wanted if ext(f["name"]) in SUBS]
        leftovers = [f for f in wanted if f not in moving]

    final = {}  # where each moving file ends up, changed or not
    for f in moving:
        d, fname = os.path.split(f["name"])
        if not why:
            d = ""
        elif root:
            d = (new_name or root) + d[len(root):]
        v = video_for(f, videos) if ext(fname) in SUBS else None
        if f["index"] in stems:
            fname = stems[f["index"]] + ext(fname)
        elif v and v["index"] in stems:
            renamed = stems[v["index"]] + sub_suffix(stem(fname)) + ext(fname)
            if os.path.join(d, renamed) not in final.values():
                fname = renamed
        final[f["index"]] = os.path.join(d, fname)

    if len(set(final.values())) != len(final):
        return None, {}, [], "renames would collide"
    paths = {f["index"]: final[f["index"]] for f in moving if final[f["index"]] != f["name"]}
    if clash := next((p for p in paths.values() if os.path.exists(os.path.join(info["save_path"], p))), None):
        return None, {}, [], f"would overwrite {clash}"
    return (new_name if new_name != info["name"] else None), paths, leftovers, why


def log(msg):
    line = f"{time.strftime('%Y-%m-%d %H:%M:%S')} {msg}"
    print(line)
    if not sys.stdout.isatty():
        os.makedirs(os.path.dirname(LOG), exist_ok=True)
        with open(LOG, "a") as f:
            f.write(line + "\n")


def fetch(url, data=None):
    body = urllib.parse.urlencode(data).encode() if data else None
    req = urllib.request.Request(url, data=body, headers={"User-Agent": "qbt-flatten"})
    with urllib.request.urlopen(req, timeout=10) as r:
        return json.load(r) if data is None else r.read()


def get(path, **params):
    return fetch(f"{API}/{path}?{urllib.parse.urlencode(params)}")


def post(path, **data):
    return fetch(f"{API}/{path}", data)


def deselect(tid, files, delete_from=None):
    """Stop downloading files; with delete_from (the save path), also delete them."""
    post("torrents/filePrio", hash=tid, id="|".join(str(f["index"]) for f in files), priority=0)
    for f in files if delete_from else []:
        p = os.path.join(delete_from, f["name"])
        if os.path.isfile(p):
            os.remove(p)


def process(tid, dry_run=False, on_add=False, clean=False):
    info = get("torrents/info", hashes=tid)
    if not info:
        log(f"skip {tid[:8]}: torrent gone")
        return
    info = info[0]
    files = get("torrents/files", hash=tid)
    new_name, paths, leftovers, why = plan(info, files)
    if not new_name and not paths:
        log(f"skip {tid[:8]}: {why or 'nothing to do'}")
        return

    dry = "[dry] " if dry_run else ""
    old = {f["index"]: f for f in files}
    if new_name:
        log(f"{dry}name: {info['name']}  ->  {new_name}")
    for i, new in paths.items():
        if old[i]["priority"] > 0:
            log(f"{dry}  {old[i]['name']}  ->  {new}")
    # Extras (cover art, ad .txt, samples) would keep the old folder alive.
    tidy = on_add or clean
    if leftovers:
        log(f"{dry}  {'deselected' if tidy else 'left in folder'}: {', '.join(f['name'] for f in leftovers)}")
    if dry_run:
        return

    for i, new in paths.items():
        post("torrents/renameFile", hash=tid, oldPath=old[i]["name"], newPath=new)
    if new_name:
        post("torrents/rename", hash=tid, name=new_name)
    if leftovers and tidy:
        deselect(tid, leftovers, info["save_path"] if clean else None)
    if leftovers and clean:
        folder = os.path.join(info["save_path"], leftovers[0]["name"].split("/")[0])
        for _ in range(20):  # renames are async; wait for the folder to empty
            with contextlib.suppress(OSError):
                os.rmdir(folder)
            if not os.path.isdir(folder):
                break
            time.sleep(0.5)
        log(f"  could not remove {folder} (not empty)" if os.path.isdir(folder) else f"  removed {folder}")


def remove_junk(tid, patterns, dry_run=False):
    """Apply qBittorrent's excluded file names to an existing torrent."""
    def is_junk(name):
        return any(fnmatch.fnmatch(part.lower(), p.lower()) for part in name.split("/") for p in patterns)

    junk = [f for f in get("torrents/files", hash=tid) if f["priority"] > 0 and is_junk(f["name"])]
    if not junk:
        return
    for f in junk:
        log(f"{'[dry] ' if dry_run else ''}junk: {f['name']}")
    if dry_run:
        return
    # normpath: a trailing slash would let the pruning climb past the save path
    save = os.path.normpath(get("torrents/info", hashes=tid)[0]["save_path"])
    deselect(tid, junk, save)
    for f in junk:
        d = os.path.dirname(os.path.join(save, f["name"]))
        while d != save and os.path.isdir(d) and not os.listdir(d):
            os.rmdir(d)
            d = os.path.dirname(d)


def wait_for_metadata(tid, timeout=6 * 3600):
    """Magnets have no file list until metadata arrives."""
    end = time.time() + timeout
    while time.time() < end:
        if not get("torrents/info", hashes=tid):
            return False
        if get("torrents/files", hash=tid):
            time.sleep(3)  # let qBittorrent apply excluded-file priorities first
            return True
        time.sleep(5)
    return False


def main():
    args = sys.argv[1:]
    dry = "--dry-run" in args
    if "--junk" in args:
        patterns = [p for p in get("app/preferences")["excluded_file_names"].split("\n") if p]
        for t in get("torrents/info"):
            remove_junk(t["hash"], patterns, dry_run=dry)
    elif "--all" in args:
        for t in get("torrents/info"):
            process(t["hash"], dry_run=dry, clean="--clean" in args)
    elif args and not args[0].startswith("-"):
        if os.fork():  # return immediately so qBittorrent isn't kept waiting
            return
        os.setsid()
        if wait_for_metadata(args[0]):
            process(args[0], dry_run=dry, on_add=True)
    else:
        print(__doc__)
        sys.exit(1)


if __name__ == "__main__":
    try:
        main()
    except Exception as e:
        log(f"error: {e!r}")
        sys.exit(1)
