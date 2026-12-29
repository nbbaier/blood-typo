# blood-typo

Finds misspellings in code, docs and commit messages. Written in
[Blood](https://github.com/anomalyco/blood).

```
$ blood-typo
src/cache.go:41:12  A  recieve -> receive
README.md:8:30  B  scehma -> schema?  (seen 1 time, "schema" 58 times)
```

There are two kinds of finding:

- **A, certain:** the word is on a list of known misspellings. The check fails, and `--fix` corrects
  it if there is only one possible correction.
- **B, suspected:** the word is in no dictionary, is rare in this repo, and is one letter away from a
  word the repo uses much more. It never fails the check (unless you ask with `--strict`) and is never
  corrected for you. Only new lines are checked for these.

In commit messages, B is any word that neither the dictionary nor the repo has.

## Install

You need Blood 0.0.26 and Clang 16+ or the Xcode Command Line Tools. Then:

```sh
./install.sh          # builds, and copies to ~/.local/bin
```

## Use

| Command | What it does |
|---|---|
| `blood-typo` | checks everything you haven't committed |
| `blood-typo --staged` | checks what is staged |
| `blood-typo --message FILE` | checks a commit message |
| `blood-typo PATH...` | checks whole files and folders, for A only |
| `blood-typo --fix` | corrects A findings (goes with any of these except `--staged`) |
| `blood-typo why WORD` | says why a word is reported, or isn't |
| `blood-typo allow WORD...` | accepts words in this project |

`--strict` makes B findings fail too, and `--json` prints one JSON object per line. The exit code is 0
when nothing is certain, 1 when something is, and 2 when something went wrong.

`--fix` also corrects names in code, and only in the lines or files you check. If the same misspelled
name is used elsewhere, look at the diff before you commit.

### As git hooks

```sh
printf '#!/bin/sh\nexec blood-typo --staged\n' > .git/hooks/pre-commit
printf '#!/bin/sh\nexec blood-typo --message "$1"\n' > .git/hooks/commit-msg
chmod +x .git/hooks/pre-commit .git/hooks/commit-msg
```

`git commit --no-verify` skips them once.

## Settings

`blood-typo.toml`, at the top of the repo:

```toml
allow = ["mgitstatus"]
exclude = ["testdata/**", "*.svg"]
locale = "en-us"   # or "en-gb"; "en", the default, accepts both
```

## What it skips

- URLs, emails, hashes, encoded data and escapes such as `\n`
- anything Git ignores
- `node_modules`, `vendor`, `dist`, `build`, `target`, `fixtures`, `testdata` and similar folders
- lock files, licences, JSON, XML, HTML, CSV, SQL, SVG and other data
- files that say they are generated, files over 1 MB, and files where more than 40% of the words are
  unknown (puzzle input, another language)

A file you name on the command line is checked anyway, unless `exclude` covers it.

## What it misses

- a wrong word that is a real word (`form` for `from`)
- type B words of fewer than five letters, names in the middle of a sentence, words alone in quotes, and
  words that look coined (`nbytes`, `langp`, `lockfile`)
- grammar, and languages other than English

## How well it works

Measured on Linux with four cores. "Real" is one reader's judgement.

- Of 161 misspellings that were later fixed in cargo, fzf, express and celery, it finds 140 (87%): 128 as
  A and 12 as B.
- On 4,000 commits in eight other projects, B reported 19 words and 14 of them were real misspellings.
- A staged check takes about 10 ms when there is nothing to look up. When there is a suspect it counts words
  across the repo: about 45 ms for cargo.
- Checking 12 whole projects takes 0.5 s, against 1.7 s for [typos](https://github.com/crate-ci/typos),
  which also reads files that blood-typo skips.

If you only want type A, use typos: it is mature, and most of the known-misspelling list here is
theirs.

## Work on it

```sh
blood check && blood lint && blood test
blood build typo.main --release -o blood-typo && tests/run.sh
```

The word lists are in `lists_data.blood`, made by `tools/make_lists.py`. Where they come from and their
licenses are in [THIRD-PARTY.md](THIRD-PARTY.md); include that file if you share the built program.

## License

[MIT](LICENSE) for the code. The word lists in `lists_data.blood` keep their own licenses, listed in
[THIRD-PARTY.md](THIRD-PARTY.md).
