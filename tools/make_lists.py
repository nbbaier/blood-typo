#!/usr/bin/env python3
"""Builds the word lists that are compiled into blood-typo.

Usage: tools/make_lists.py TYPOS_SOURCE SYMSPELL_FREQUENCY_FILE CSPELL_NODE_MODULES SCOWL_WORDS

SCOWL_WORDS is the output of `aspell -d en_US dump master` (aspell-en is built from SCOWL).

Writes lists_data.blood. The inputs and their licences are
listed in THIRD-PARTY.md.
"""
import bisect, gzip, json, pathlib, re, sys

HERE = pathlib.Path(__file__).resolve().parent.parent
# Not in the list: a misspelling list (CC BY-SA), and lists that are mostly made-up names or raw
# symbols, which would hide real misspellings.
SKIP_DICTS = {"dict-en-common-misspellings", "dict-cryptocurrencies", "dict-gaming-terms",
              "dict-fonts", "dict-lorem-ipsum", "dict-django", "dict-html-symbol-entities"}
SKIP_FILES = {"cpp.txt.gz", "cpp-legacy.txt.gz", "cpp-compound-words.txt.gz"}
# Lists of names, checked by hand. When one of their words is also on the misspelling list, the name
# wins (`ratatui`). The other lists repeat misspellings found in APIs, so there the misspelling wins.
NAME_LISTS = {"softwareTerms.txt.gz", "software-tools.txt", "networkingTerms.txt", "crates.txt.gz",
              "filetypes.txt.gz", "companies.txt", "data-science.txt", "npm.txt", "scala.txt"}
# Accepted spellings the misspelling list disagrees with, `O_WRONLY`, and what is left of `didn't`
# once it is split at the apostrophe.
ACCEPTED = {"unparseable", "requeueing", "filetimes", "wronly", "writeable", "ands", "futex", "redir", "strnlen",
            "didn", "isn", "aren", "wasn", "weren", "hasn", "hadn", "wouldn", "shouldn", "needn", "mustn", "mightn"}
SPLIT = re.compile(r"[A-Z]+(?![a-z])|[A-Z]?[a-z]+")


def ascii_word(w):
    return re.fullmatch(r"[a-z]+", w) is not None


def read_known(typos):
    known = {}
    for line in open(typos / "crates/typos-dict/assets/words.csv", encoding="utf-8"):
        typo, *fixes = line.strip().split(",")
        if ascii_word(typo) and 3 <= len(typo) < 64:
            known[typo] = fixes
    return known


def read_common(path):
    return {l.split()[0].lower() for l in open(path, encoding="utf-8-sig") if l.strip()}


def read_technical(root):
    out, names = set(ACCEPTED), set(ACCEPTED)
    for d in sorted(root.glob("@cspell/dict-*")):
        if d.name in SKIP_DICTS:
            continue
        assert "MIT" in json.loads((d / "package.json").read_text())["license"], d
        for f in sorted([*d.glob("**/*.txt"), *d.glob("**/*.txt.gz")]):
            if f.name in SKIP_FILES or "src" in f.parts:
                continue
            text = (gzip.open(f, "rt", encoding="utf-8") if f.suffix == ".gz" else open(f, encoding="utf-8")).read()
            for line in text.split("\n"):
                line = line.split("#")[0].strip()
                if line.startswith(("!", "~")):
                    continue
                for w in SPLIT.findall(line):
                    if len(w) >= 3:
                        out.add(w.lower())
                        if f.name in NAME_LISTS:
                            names.add(w.lower())
    return out, names


def read_variants(typos):
    """American and British spellings, from VarCon lines such as `A Cv: color / B C: colour`."""
    us_only, gb_only, both = {}, {}, set()
    for line in open(typos / "crates/varcon/assets/varcon.txt", encoding="latin-1"):
        line = line.split("#")[0].split("|")[0].strip()
        if ":" not in line:
            continue
        us, gb = [], []
        for part in line.split("/"):
            if ":" not in part:
                continue
            tags, word = part.split(":", 1)
            word = word.strip().lower()
            if not ascii_word(word):
                continue
            for tag in tags.split():
                kind, rare = tag[0], tag[1:]
                if kind == "A":
                    us.append((rare, word))
                if kind in "BZ":
                    gb.append((rare, word))
        main_us = [w for r, w in us if r == ""]
        main_gb = [w for r, w in gb if r == ""]
        any_us, any_gb = {w for _, w in us}, {w for _, w in gb}
        for w in any_gb - any_us:
            if main_us: us_only.setdefault(w, main_us[0])
        for w in any_us - any_gb:
            if main_gb: gb_only.setdefault(w, main_gb[0])
        both |= any_us & any_gb
    return ({w: f for w, f in us_only.items() if w not in both},
            {w: f for w, f in gb_only.items() if w not in both})


def index(words):
    """Where each two-letter prefix starts, so a lookup only searches its own bucket."""
    offsets, pos = [], [0]
    for line in words:
        pos.append(pos[-1] + len(line.encode()) + 1)
    for a in range(26):
        for b in range(26):
            offsets.append(pos[bisect.bisect_left(words, chr(97 + a) + chr(97 + b))])
    return offsets + [pos[-1]]


def filter_bits(words):
    """One bit per word in a table of 2^20, by hash. Most words of a file aren't misspelled, and a
    clear bit says so without a search. `hash_word` in lists.blood has to match."""
    table = [0] * 16384
    for w in words:
        h = 0x811C9DC5
        for c in w.encode():
            h = ((h ^ c) * 0x01000193) & 0xFFFFFFFF
        h = (h ^ (h >> 15)) & 0xFFFFF
        table[h >> 6] |= 1 << (h & 63)
    return table


def main():
    typos, freq, cspell, scowl_file = map(pathlib.Path, sys.argv[1:5])
    known, common, (tech, names) = read_known(typos), read_common(freq), read_technical(cspell)
    us, gb = read_variants(typos)
    # Capitalized entries are names, which aren't words when they are in lowercase.
    scowl = {w for l in open(scowl_file, encoding="utf-8") if ascii_word(w := l.strip()) and len(w) >= 3}
    # Some entries on the misspelling list are rare but real words (`pary`), or names.
    dropped = sorted(w for w in known if w in common or w in scowl or w in names)
    for w in dropped:
        del known[w]
    words = {w for w in common | scowl | tech | set(us) | set(us.values()) | set(gb.values())
             if ascii_word(w) and 2 <= len(w) < 64 and w not in known}
    variants = sorted([f"{w},us,{f}" for w, f in us.items()] + [f"{w},gb,{f}" for w, f in gb.items()])
    lists = {"known": sorted(",".join([k, *v]) for k, v in known.items()), "words": sorted(words), "variants": variants}
    # Sort by the word alone: `,` sorts before letters, so whole lines sort the same way.
    for name, lines in lists.items():
        assert [l.split(",")[0] for l in lines] == sorted(l.split(",")[0] for l in lines), name
    print({k: len(v) for k, v in lists.items()}, "dropped", len(dropped))
    out = ["/// Generated by tools/make_lists.py; do not edit. One entry per line, sorted.", "namespace typo", ""]
    for name, lines in lists.items():
        body = "\\n".join(lines) + "\\n"
        assert '"' not in body and "$" not in body
        out += [f"/// Byte offset of each two-letter prefix in [[{name.upper()}]].",
                f"const {name.upper()}_INDEX: [u32; 677] = [{', '.join(map(str, index(lines)))}]",
                f"const {name.upper()}: str = \"{body}\"", ""]
    out += ["/// See [[may_be_known]].", f"const KNOWN_FILTER: [u64; 16384] = [{', '.join(map(str, filter_bits(known)))}]", ""]
    (HERE / "lists_data.blood").write_text("\n".join(out), encoding="utf-8")


main()
