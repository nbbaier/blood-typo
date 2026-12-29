#!/bin/sh
# Runs the built program in throwaway repositories and compares what it prints.
# Usage: tests/run.sh [path to blood-typo]
set -eu
cd "$(dirname "$0")/.."
bin=$(cd "$(dirname "${1:-./blood-typo}")" && pwd)/$(basename "${1:-./blood-typo}")
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
export HOME="$T/home" GIT_CONFIG_NOSYSTEM=1
unset XDG_CONFIG_HOME GIT_DIR GIT_INDEX_FILE || true
mkdir -p "$HOME"
printf '[user]\n\tname = t\n\temail = t@example.com\n[init]\n\tdefaultBranch = main\n[core]\n\texcludesFile = ~/.ignore\n[diff]\n\tmnemonicPrefix = true\n\tnoprefix = true\n[color]\n\tui = always\n' > "$HOME/.gitconfig"
echo '*.local' > "$HOME/.ignore"
failed=0
# expect NAME CODE EXPECTED-OUTPUT COMMAND...
expect() {
    name=$1 code=$2 want=$3
    shift 3
    got=$("$@" 2>"$T/stderr") && rc=0 || rc=$?
    if [ "$rc" != "$code" ] || [ "$got" != "$want" ]; then
        failed=1
        printf 'FAIL %s\n  want (%s): %s\n  got  (%s): %s\n  stderr: %s\n' "$name" "$code" "$want" "$rc" "$got" "$(cat "$T/stderr")"
    fi
}
same() { if [ "$2" != "$3" ]; then failed=1; printf 'FAIL %s\n  want: %s\n  got:  %s\n' "$1" "$2" "$3"; fi; }

mkdir "$T/repo"; cd "$T/repo"; git init -q
echo 'We recieve it' > new.txt
expect "no commits yet" 1 "new.txt:1:4  A  recieve -> receive" "$bin"
git add .
expect "no commits yet, staged" 1 "new.txt:1:4  A  recieve -> receive" "$bin" --staged
rm new.txt; git add -A

mkdir -p src "with space"
for i in 1 2 3 4 5 6 7 8 9 10; do echo "the schema and the config number"; done > src/a.txt
printf 'old seperate line, seperator\r\nsecond\r\n' > "with space/é.txt"
printf 'x = 1\n' > src/b.py
git add .; git commit -qm one
expect "nothing changed" 0 "" "$bin"
expect "nothing changed, staged" 0 "" "$bin" --staged

printf 'old seperate line, seperator\r\nsecond wierd\r\nthe scehma here\r\n' > "with space/é.txt"
expect "only changed lines, odd paths, CRLF" 1 'with space/é.txt:2:8  A  wierd -> weird
with space/é.txt:3:5  B  scehma -> schema?  (seen 1 time, "schema" 10 times)' "$bin"
expect "not staged" 0 "" "$bin" --staged
expect "from a folder" 1 '../with space/é.txt:2:8  A  wierd -> weird
../with space/é.txt:3:5  B  scehma -> schema?  (seen 1 time, "schema" 10 times)' sh -c "cd src && '$bin'"
expect "JSON" 1 '{"path":"with space/é.txt","line":2,"column":8,"type":"A","word":"wierd","corrections":["weird"]}
{"path":"with space/é.txt","line":3,"column":5,"type":"B","word":"scehma","corrections":["schema"],"seen":1,"correction_seen":10}' "$bin" --json
git add .
echo 'more recieve' >> src/a.txt; echo 'teh' > secret.local; echo 'teh end' > untracked.md
expect "staged only" 1 'with space/é.txt:2:8  A  wierd -> weird
with space/é.txt:3:5  B  scehma -> schema?  (seen 1 time, "schema" 10 times)' "$bin" --staged
expect "unstaged and untracked too, ignored files not" 1 'src/a.txt:11:6  A  recieve -> receive
untracked.md:1:1  A  teh -> the
with space/é.txt:2:8  A  wierd -> weird
with space/é.txt:3:5  B  scehma -> schema?  (seen 1 time, "schema" 10 times)' "$bin"

chmod 755 src/a.txt; ln -s src/a.txt link.txt; ln -s recieve staged-link; git add staged-link
expect "fix" 0 'with space/é.txt:3:5  B  scehma -> schema?  (seen 1 time, "schema" 10 times)' "$bin" --fix
same "fix leaves old lines, CRLF and suspects alone" "$(printf 'old seperate line, seperator\r\nsecond weird\r\nthe scehma here\r\n' | od -c)" "$(od -c < "with space/é.txt")"
same "fix keeps permissions" 755 "$(stat -c %a src/a.txt 2>/dev/null || stat -f %Lp src/a.txt)"
expect "type B alone passes" 0 'with space/é.txt:3:5  B  scehma -> schema?  (seen 1 time, "schema" 10 times)' "$bin"
expect "--strict" 1 'with space/é.txt:3:5  B  scehma -> schema?  (seen 1 time, "schema" 10 times)' "$bin" --strict
expect "whole files are type A only" 1 'with space/é.txt:1:5  A  seperate -> separate
with space/é.txt:1:20  A  seperator -> separator' "$bin" "with space" . "with space"
printf 'old line\nthe scehma here\n' > "with space/é.txt"
echo 'a recieve' > src/a2.txt
expect "fix through a symlink" 0 "" sh -c "ln -s src/a2.txt l2.txt; '$bin' --fix l2.txt"
same "the symlink is still one" "src/a2.txt a receive" "$(readlink l2.txt) $(cat src/a2.txt)"
echo 'the loggin accomodate, addtional' > src/a2.txt
expect "fix only what has one correction" 1 'src/a2.txt:1:5  A  loggin -> login / logging' "$bin" --fix src/a2.txt
same "fixed the others" 'the loggin accommodate, additional' "$(cat src/a2.txt)"
rm -f l2.txt src/a2.txt link.txt untracked.md; git rm -qf staged-link

expect "why" 0 "wierd: type A. It is a known misspelling of weird." "$bin" why wierd
expect "why, by its parts" 0 "get: passes. It is in the dictionary.
Wierd: type A. It is a known misspelling of weird." "$bin" why getWierd
expect "allow" 0 "allowed scehma, Wierd in $(pwd -P)/blood-typo.toml" "$bin" allow scehma Wierd
expect "allowed words pass" 0 "" "$bin" --strict
expect "why, allowed" 0 "wierd: passes. It is on the allowed list in blood-typo.toml." "$bin" why wierd
same "the settings file" 'allow = ["scehma", "wierd"]' "$(cat blood-typo.toml)"
git add .; git commit -qm two

echo fine > "with space/é.txt"; git commit -qam three
mkdir -p skip vendor; echo teh > skip/a.md; echo teh > vendor/a.md; echo 'colour teh' > b.md
printf 'exclude = ["skip"]\nlocale = "en-us"\n' > blood-typo.toml
expect "exclude, built-in skips and locale" 1 'b.md:1:1  A  colour -> color
b.md:1:8  A  teh -> the' "$bin" .
expect "the same for changes" 1 'b.md:1:1  A  colour -> color
b.md:1:8  A  teh -> the' "$bin"
expect "a named file is always checked" 1 "vendor/a.md:1:1  A  teh -> the" "$bin" vendor/a.md
echo 'exclud = []' > blood-typo.toml
expect "bad settings" 2 "" "$bin"
rm -rf blood-typo.toml skip vendor b.md

cat > "$T/msg" <<'M'
Add utilty for the schema loggin

Fixes the mgitthing in blorptown, recieve
# Please enter teh commit message

Co-authored-by: Zblorg Qwxyz <a@example.com>
# ------------------------ >8 ------------------------
diff teh
M
expect "commit message" 1 "$T/msg:1:5  A  utilty -> utility
$T/msg:1:27  A  loggin -> login / logging
$T/msg:3:11  B  mgitthing  (not in the dictionary or this repo)
$T/msg:3:24  B  blorptown  (not in the dictionary or this repo)
$T/msg:3:35  A  recieve -> receive" "$bin" --message "$T/msg"

# As hooks, the way git runs them.
printf '#!/bin/sh\nexec "%s" --staged\n' "$bin" > .git/hooks/pre-commit
printf '#!/bin/sh\nexec "%s" --message "$1"\n' "$bin" > .git/hooks/commit-msg
chmod +x .git/hooks/*
echo 'we recieve' >> src/a.txt
expect "commit -a is stopped (git uses a temporary index)" 1 "" sh -c "git commit -qam three 2>/dev/null >/dev/null"
sed -i.bak 's/recieve/receive/' src/a.txt; rm src/a.txt.bak
expect "a misspelled message is stopped" 1 "" sh -c "git commit -qam 'thier fix' >/dev/null 2>&1"
expect "a clean commit goes through" 0 "" git commit -qam "Three"
git worktree add -q "$T/linked"
expect "a linked worktree" 1 "x.md:1:1  A  teh -> the" sh -c "cd '$T/linked' && echo teh > x.md && '$bin'"

mkdir "$T/plain"; cd "$T/plain"; echo 'teh' > a.md
expect "outside a repository, named" 1 "a.md:1:1  A  teh -> the" "$bin" .
expect "outside a repository" 2 "" "$bin"
expect "missing file" 2 "" "$bin" nope.md
expect "two modes at once" 2 "" "$bin" --staged a.md
expect "--staged --fix" 2 "" "$bin" --staged --fix
expect "unknown flag" 2 "" "$bin" --nope
[ "$failed" = 0 ] && echo "ok: everything reports what it should"
exit "$failed"
