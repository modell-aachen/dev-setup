#!/bin/bash
# check-teams.sh <repo-root>: validate teams/teams.yaml, team dirs, plugins, overlaps and drop-in rules.
# Prints one "FAIL teams: <message>" line per problem on stderr and exits 1 if there is any.
set -eo pipefail

ROOT="$(cd "${1:?usage: check-teams.sh <repo-root>}" && pwd)"
CHEZMOI="${CHEZMOI:-chezmoi}"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
rc=0
fail() { echo "FAIL teams: $*" >&2; rc=1; }
cz() { HOME="$T/home" "$CHEZMOI" "$@"; }

: > "$T/empty.toml"
cz execute-template --source "$ROOT/home" --config "$T/empty.toml" \
  '{{ include (joinPath .chezmoi.workingTree "teams/teams.yaml") | fromYaml | toJson }}' > "$T/map.json" \
  || { fail "cannot parse teams/teams.yaml"; exit 1; }

# Types first: the loops below assume them, and teams-closure fails on a scalar requires.
if ! tys="$(jq -r '
  (.teams // {}) as $t
  | if ($t | type) != "object" then "teams must be a mapping"
    else $t | to_entries[]
      | if (.value | type) != "object" then "\(.key) must be a mapping"
        elif ((.value.dir // "") | type) != "string" then "\(.key): dir must be a string"
        elif ((.value.hidden // false) | type) != "boolean" then "\(.key): hidden must be true or false"
        elif ((.value.requires // []) | type != "array" or any(.[]; type != "string")) then "\(.key): requires must be a list of strings"
        else empty end
    end' "$T/map.json" 2>&1)"; then
  fail "teams.yaml: $(head -n 1 <<<"$tys")"; exit 1
fi
if [ -n "$tys" ]; then while IFS= read -r l; do fail "teams.yaml: $l"; done <<<"$tys"; exit 1; fi

plugin_ok() { jq -e '(.name | type == "string") and (.packages | type == "array" or type == "object")' "$1" >/dev/null 2>&1; }

if [ ! -f "$ROOT/devbox/plugin.json" ] || ! plugin_ok "$ROOT/devbox/plugin.json"; then fail "devbox: plugin.json needs name and packages"; fi

# src_targets DIR OWNER: print "target<TAB>owner<TAB>source" for every file that chezmoi applies from DIR
# (no .chezmoi* entries, no run_ scripts). target-path maps regardless of .chezmoiignore, so OS conditions do not hide a clash.
src_targets() {
  local dir="$1" owner="$2" f out tgt src
  local -a files=() tgts=()
  while IFS= read -r -d '' f; do files+=("$f"); done < <(find "$dir" -path "$dir/.chezmoi*" -prune -o -type f ! -name 'run_*' -print0)
  [ "${#files[@]}" -gt 0 ] || return 0
  if ! out="$(cz target-path --source "$dir" "${files[@]}" 2>"$T/tp.err")"; then
    fail "$owner: chezmoi target-path failed in $dir: $(head -n 1 "$T/tp.err")"
    return 0
  fi
  while IFS= read -r tgt; do tgts+=("$tgt"); done <<<"$out"
  for i in "${!files[@]}"; do printf '%s\t%s\t%s\n' "${tgts[$i]#"$T/home"/}" "$owner" "${files[$i]}"; done
}
src_targets "$ROOT/home" home > "$T/targets.tsv"

have_sc=0
if command -v shellcheck >/dev/null; then have_sc=1; else echo "NOTE: shellcheck not found, team snippets not checked" >&2; fi
FORBIDDEN=' .claude/settings.json .zshenv .zshrc .zprofile .bashrc .bash_profile .profile .config/fish/config.fish .ssh/config .gradle/init.gradle .gradle/init.gradle.kts '

# attr_scan DIR: print "<abs path><TAB><message>" for entries of a team source that can delete or widen
# files outside the team's own targets. Reports the outermost offending entry only.
attr_scan() {
  local dir="$1" f rel c x i n seen priv msg
  local -a parts
  while IFS= read -r -d '' f; do
    rel="${f#"$dir"/}"; IFS=/ read -ra parts <<<"$rel"; n="${#parts[@]}"; msg=""
    for i in "${!parts[@]}"; do
      c="${parts[$i]}"; x="$c"; seen=""; priv=""
      case "$c" in run_*) break;; .chezmoiremove*) msg="rm"; break;; .chezmoiroot*|.chezmoiexternal*) msg="ext"; break;; esac
      while :; do
        case "$x" in
          exact_*|remove_*) seen=1; x="${x#*_}";;
          private_*) priv=1; x="${x#*_}";;
          readonly_*|external_*|create_*|modify_*|encrypted_*|empty_*|executable_*|once_*|onchange_*|before_*|after_*|symlink_*) x="${x#*_}";;
          *) break;;
        esac
      done
      if [ -n "$seen" ]; then msg="rm"
      elif [ "$i" = 0 ] && [ "$x" = dot_ssh ] && [ -z "$priv" ]; then msg="ssh"; fi
      [ -z "$msg" ] || break
    done
    [ -n "$msg" ] && [ "$i" = "$((n - 1))" ] && printf '%s\t%s\n' "$f" "$msg"
  done < <(find "$dir" -mindepth 1 -print0)
  return 0
}

# repos_check ID FILE: each line is "<url> [<target>]", see teams/README.md "Repos"
repos_check() {
  local id="$1" file="$2" n=0 line u t p
  local -a f
  local seen=""
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    read -ra f <<<"$line"
    if [ "${#f[@]}" -eq 0 ] || [[ "${f[0]}" == '#'* ]]; then continue; fi
    u="${f[0]}"; t="${f[1]:-}"
    if [ "${#f[@]}" -gt 2 ]; then fail "$id: repos line $n: too many fields"; continue; fi
    if ! [[ "$u" =~ ^git@[A-Za-z0-9.-]+:[A-Za-z0-9._/-]+$ || "$u" =~ ^https://github\.com/[A-Za-z0-9._/-]+$ ]]; then fail "$id: repos line $n: bad URL $u"; continue; fi
    if [ -n "$t" ] && { ! [[ "$t" =~ ^[~]/ ]] || [[ "/$t/" == */../* ]]; }; then fail "$id: repos line $n: target must start with ~/"; continue; fi
    if [ -z "$t" ] && [[ "$u" != git@gitlab.com:orgavision/?* ]]; then fail "$id: repos line $n: a line without a target needs a git@gitlab.com:orgavision/ URL"; continue; fi
    # project.sh refuses such a path; ~/dev/<path>/source must stay a plain folder.
    p="${u#git@gitlab.com:orgavision/}"; p="${p%.git}"
    if [ -z "$t" ] && [[ "/$p/" == *//* ]]; then fail "$id: repos line $n: the path after git@gitlab.com:orgavision/ is empty or has an empty segment"; continue; fi
    if [ -z "$t" ] && [[ "/$p/" == */.* ]]; then fail "$id: repos line $n: a path segment starts with a dot"; continue; fi
    case "$seen" in *"|$u|"*) fail "$id: repos line $n: duplicate URL $u";; esac
    seen="$seen|$u|"
  done < "$file"
}

while IFS= read -r id; do
  dir="$(jq -r --arg i "$id" '.teams[$i].dir // ""' "$T/map.json")"
  [[ "$id" =~ ^[a-z0-9-]+$ ]] || fail "$id: id must match ^[a-z0-9-]+\$"
  while IFS= read -r r; do
    jq -e --arg r "$r" '.teams | has($r)' "$T/map.json" >/dev/null || fail "$id: requires unknown team $r"
  done < <(jq -r --arg i "$id" '.teams[$i].requires // [] | .[]' "$T/map.json")
  case "/$dir/" in //*|*/../*|*/./*) fail "$id: dir must be a relative path inside teams/"; continue;; esac
  if [ -z "$dir" ] || [ ! -d "$ROOT/teams/$dir" ]; then fail "$id: dir teams/$dir does not exist"; continue; fi
  if [ -f "$ROOT/teams/$dir/plugin.json" ] && ! plugin_ok "$ROOT/teams/$dir/plugin.json"; then fail "$id: plugin.json needs name and packages"
  elif [ -f "$ROOT/teams/$dir/plugin.json" ] && ! jq -e 'keys - ["name","packages"] | length == 0' "$ROOT/teams/$dir/plugin.json" >/dev/null 2>&1; then fail "$id: plugin.json may hold only name and packages"; fi
  if [ -f "$ROOT/teams/$dir/repos" ]; then repos_check "$id" "$ROOT/teams/$dir/repos"; fi
  [ -d "$ROOT/teams/$dir/home" ] || continue
  # A source state that does not parse (template error, newer .chezmoiversion) passes target-path, so read it as apply does.
  mkdir -p "$T/dest-$id"
  cz managed --include files,symlinks --source "$ROOT/teams/$dir/home" --destination "$T/dest-$id" \
    --persistent-state "$T/team-$id.boltdb" >/dev/null 2>"$T/managed.err" \
    || fail "$id: chezmoi managed failed: $(head -n 1 "$T/managed.err")"
  src_targets "$ROOT/teams/$dir/home" "teams/$dir" > "$T/team.tsv"
  cat "$T/team.tsv" >> "$T/targets.tsv"
  while IFS=$'\t' read -r f msg; do
    case "$msg" in
      rm) fail "$id: ${f#"$ROOT"/}: exact_, remove_ and .chezmoiremove are not allowed in team sources";;
      ext) fail "$id: ${f#"$ROOT"/}: .chezmoiexternal and .chezmoiroot are not allowed in team sources";;
      ssh) fail "$id: ${f#"$ROOT"/}: ~/.ssh needs private_dot_ssh";;
    esac
  done < <(attr_scan "$ROOT/teams/$dir/home")
  while IFS=$'\t' read -r tgt _ src; do
    case "$FORBIDDEN" in *" $tgt "*) fail "$id: $tgt has a drop-in alternative";; esac
    for d in .config/shell/conf.d:.sh .config/fish/conf.d:.fish .ssh/config.d: .gradle/init.d:.init.gradle.kts; do
      case "$tgt" in "${d%:*}"/*)
        [ "${tgt#"${d%:*}"/}" = "$id${d#*:}" ] || fail "$id: $tgt must be named $id${d#*:}"
        if [ "${d%:*}" = .config/shell/conf.d ] && [[ "$src" == *.sh ]] && ! bash -n "$src" 2>/dev/null; then
          fail "$id: $tgt: bash -n failed"
        fi
        if [ "${d%:*}" = .config/shell/conf.d ] && [[ "$src" == *.sh ]] && [ "$have_sc" = 1 ] && ! sc_out="$(shellcheck -s sh -S warning "$src" 2>&1)"; then
          fail "$id: $tgt: shellcheck failed"; printf '%s\n' "$sc_out" >&2
        fi;;
      esac
    done
  done < "$T/team.tsv"
done < <(jq -r '.teams // {} | keys[]' "$T/map.json")

# a hidden team is applied only through requires, so some visible team must reach it
if ! orph="$(jq -r '
  (.teams // {}) as $t
  | [$t | to_entries[] | select(.value.hidden != true) | .key] as $v
  | ({} | .r = $v) | until(.n == .r; .n = .r | .r = ((.r + [.r[] as $i | $t[$i].requires // [] | .[] | select(. as $k | $t | has($k))]) | unique)) | .r as $reach
  | $t | to_entries[] | select(.value.hidden == true and (.key | IN($reach[]) | not)) | .key' "$T/map.json" 2>&1)"; then
  fail "hidden reachability: $(head -n 1 <<<"$orph")"; exit 1
fi
if [ -n "$orph" ]; then while IFS= read -r id; do fail "$id: hidden team is required by no visible team"; done <<<"$orph"; fi

# overlap: one target reached from two source files, in two owners or in one
LC_ALL=C sort -t $'\t' -k1,1 -k2,2 -k3,3 "$T/targets.tsv" | awk -F '\t' '
  { n[$1]++; if (!(($1 SUBSEP $2) in seen)) { seen[$1, $2] = 1; o[$1] = (k[$1]++ > 0) ? o[$1] " and " $2 : $2 } }
  END { for (t in n) if (n[t] > 1) print (k[t] > 1) ? t " is managed by " o[t] : t " is mapped by two sources in " o[t] }' | LC_ALL=C sort > "$T/overlap.txt"
while IFS= read -r l; do fail "$l"; done < "$T/overlap.txt"
exit "$rc"
