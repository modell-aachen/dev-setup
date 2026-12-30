#!/bin/bash
set -eo pipefail
# The checks use temporary HOMEs. chezmoi and fish prefer XDG_* over HOME, and
# GitHub runners set XDG_CONFIG_HOME, so a set XDG_* bypasses the temporary HOME.
unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME XDG_CACHE_HOME

CHEZMOI="${CHEZMOI:-chezmoi}"
SRC="$PWD/home"
DASHES="$(printf '\342\200\223|\342\200\224')"

# has: grep -q that reads all input. grep -q exits at the first match, so under
# pipefail the writer can die with SIGPIPE (141) and a passing check fails.
has() { local in; in="$(cat)"; grep -q "$@" <<<"$in"; }

# mkteams: copy the working tree (uncommitted files too) into a fresh git repo $TR
# and write stdin to $TR/teams/teams.yaml. Temp dirs live under $TRB (removed by the trap).
mkteams() {
  TR="$(mktemp -d "$TRB/tree.XXXXXX")"
  # a tracked file deleted in the working tree is left out, or tar fails on it
  git ls-files -coz --exclude-standard | while IFS= read -r -d '' f; do if [ -e "$f" ]; then printf '%s\0' "$f"; fi; done \
    | tar --null -T - -cf - | tar -xf - -C "$TR"
  git -C "$TR" init -q
  mkdir -p "$TR/teams"
  cat > "$TR/teams/teams.yaml"
}

echo "== pipelines =="
# A check pipes into has, never into grep -q (CI job 18835626833)
! grep -nE '\| *grep -[a-zA-Z]*q' "$0" || { echo "FAIL: pipe into has, not grep -q" >&2; exit 1; }
seq 1 200000 | has -x 1 || { echo "FAIL: has lets the writer die with SIGPIPE" >&2; exit 1; }

# Temporary HOMEs with pre-seeded configs so chezmoi renders non-interactively:
# one with an empty personal repo URL, one with a URL set.
CT_HOME="$(mktemp -d)"
CT_HOME_URL="$(mktemp -d)"
CPT="$(mktemp -d)"
CST="$(mktemp -d)"
PCT="$(mktemp -d)"
TRB="$(mktemp -d)"
trap 'rm -rf "$CT_HOME" "$CT_HOME_URL" "$CPT" "$CST" "$PT" "$PCT" "$TRB"' EXIT
mkdir -p "$CT_HOME/.config/chezmoi" "$CT_HOME_URL/.config/chezmoi"
cat > "$CT_HOME/.config/chezmoi/chezmoi.toml" <<'EOF'
[data]
    firstname = "Max"
    lastname = "Muster"
    email = "max.muster@ariadne.io"
    personal_repo_url = ""
EOF
cat > "$CT_HOME_URL/.config/chezmoi/chezmoi.toml" <<'EOF'
[data]
    firstname = "Max"
    lastname = "Muster"
    email = "max.muster@ariadne.io"
    personal_repo_url = "git@gitlab.com:me/dotfiles.git"
EOF

echo "== render config prompt template (key = prompt text) =="
HOME="$CPT/nohome" "$CHEZMOI" execute-template --init --source "$SRC" \
  --promptString "First name=Max" --promptString "Last name=Muster" \
  --promptString "Email address=max.muster@ariadne.io" \
  < home/.chezmoi.toml.tmpl \
  | has 'personal_repo_url = ""'

echo "== name defaults from \$USER =="
# Without a --promptString value, execute-template answers with the prompt's default, else the prompt text.
ND="$(USER=max.muster HOME="$CPT/nohome" "$CHEZMOI" execute-template --init --source "$SRC" < home/.chezmoi.toml.tmpl)"
for s in 'firstname = "Max"' 'lastname = "Muster"' 'email = "max.muster@ariadne.io"'; do
  has -F "$s" <<<"$ND" || { echo "FAIL name defaults: USER=max.muster lacks $s" >&2; exit 1; }
done
ND="$(USER=root HOME="$CPT/nohome" "$CHEZMOI" execute-template --init --source "$SRC" < home/.chezmoi.toml.tmpl)"
for s in 'firstname = "First name"' 'lastname = "Last name"'; do
  has -F "$s" <<<"$ND" || { echo "FAIL name defaults: USER=root lacks $s" >&2; exit 1; }
done

echo "== onepassword command on Linux =="
# Linux reads secrets with the apt op (app integration); the Devbox op on PATH cannot.
for os in linux darwin; do
  OPC="$(HOME="$CPT/nohome" "$CHEZMOI" execute-template --init --source "$SRC" --override-data "{\"chezmoi\":{\"os\":\"$os\"}}" < home/.chezmoi.toml.tmpl)"
  if [ "$os" = linux ]; then
    has -Fx '[onepassword]' <<<"$OPC" && has -Fx '    command = "/usr/bin/op"' <<<"$OPC" || { echo "FAIL onepassword: linux lacks /usr/bin/op" >&2; exit 1; }
  else
    ! grep -q 'onepassword\|/usr/bin/op' <<<"$OPC" || { echo "FAIL onepassword: darwin renders onepassword" >&2; exit 1; }
  fi
done

echo "== teams: closure and prompt =="
mkteams <<'EOF'
teams:
  base:  {dir: base}
  alpha: {dir: grp/alpha, requires: [base]}
  beta:  {dir: grp/beta, requires: [alpha]}
  loop1: {dir: loop1, requires: [loop2]}
  loop2: {dir: loop2, requires: [loop1]}
EOF
# closure SRC PICKS: render teams-closure with the picks as config data (PICKS empty means no key)
closure() {
  local cfg="$TRB/cfg.toml"
  if [ -n "$2" ]; then printf '[data]\n  teams = %s\n' "$2" > "$cfg"; else : > "$cfg"; fi
  HOME="$CPT/nohome" "$CHEZMOI" execute-template --source "$1" --config "$cfg" '{{ includeTemplate "teams-closure" . }}'
}
chk() { jq -e "$2" <<<"$1" >/dev/null || { echo "FAIL teams closure $3: $1" >&2; exit 1; }; }
chk "$(closure "$TR" '["beta"]')" '[.teams[].id]==["base","alpha","beta"] and [.teams[].dir]==["base","grp/alpha","grp/beta"] and .unknown==[]' C1
chk "$(closure "$TR" '["loop1"]')" '[.teams[].id]==["loop1","loop2"]' C2
chk "$(closure "$TR" '["gone","base"]')" '[.teams[].id]==["base"] and .unknown==["gone"]' C3
chk "$(closure "$TR" '')" '. == {"teams":[],"unknown":[]}' C4
chk "$(closure "$PWD" '["x"]')" '.teams==[] and .unknown==["x"]' C5
# C6 to C9: dependency order. A team comes after every team it requires; ties and cycles keep id order.
TR0="$TR"
mkteams <<'EOF3'
teams:
  alpha: {dir: alpha, requires: [zulu]}
  zulu:  {dir: zulu}
  a: {dir: a, requires: [m]}
  m: {dir: m, requires: [z]}
  z: {dir: z}
  p: {dir: p}
  q: {dir: q}
  loop1: {dir: loop1, requires: [loop2]}
  loop2: {dir: loop2, requires: [loop1]}
EOF3
chk "$(closure "$TR" '["alpha"]')" '[.teams[].id]==["zulu","alpha"]' C6
chk "$(closure "$TR" '["a"]')" '[.teams[].id]==["z","m","a"]' C7
chk "$(closure "$TR" '["q","p"]')" '[.teams[].id]==["p","q"]' C8
chk "$(closure "$TR" '["loop2","loop1","p"]')" '[.teams[].id]==["p","loop1","loop2"]' C9
TR="$TR0"
PROMPTS=(--promptString "First name=Max" --promptString "Last name=Muster" --promptString "Email address=max.muster@ariadne.io")
S1="$(HOME="$CPT/nohome" "$CHEZMOI" execute-template --init --source "$TR" "${PROMPTS[@]}" --promptMultichoice "Teams=beta/base" < home/.chezmoi.toml.tmpl)"
has -F 'teams = ["beta","base"]' <<<"$S1" || { echo "FAIL teams prompt S1: $S1" >&2; exit 1; }
# S2 needs an empty mapping: the real teams.yaml has teams now
TRS="$TR"
mkteams <<<'teams: {}'
S2="$(HOME="$CPT/nohome" "$CHEZMOI" execute-template --init --source "$TR" "${PROMPTS[@]}" < home/.chezmoi.toml.tmpl)"
TR="$TRS"
has -F 'teams = []' <<<"$S2" || { echo "FAIL teams prompt S2: $S2" >&2; exit 1; }
! has -x '.*Teams.*' <<<"$S2" || { echo "FAIL teams prompt S2: prompt text in output" >&2; exit 1; }
S3H="$(mktemp -d "$TRB/home.XXXXXX")"
mkdir -p "$S3H/.config/chezmoi"
cat > "$S3H/.config/chezmoi/chezmoi.toml" <<'EOF'
[data]
    firstname = "Max"
    lastname = "Muster"
    email = "max.muster@ariadne.io"
    personal_repo_url = ""
    teams = ["gone","base"]
EOF
HOME="$S3H" "$CHEZMOI" init --source "$TR" --no-tty >/dev/null
has -F 'teams = ["gone","base"]' < "$S3H/.config/chezmoi/chezmoi.toml" || { echo "FAIL teams prompt S3: picks changed" >&2; exit 1; }

# S4: a re-prompt takes the current picks, filtered to known ids, as the default.
# execute-template --init answers an unflagged prompt with its default (chezmoi init --prompt --no-tty hangs on it).
S4C="$TRB/s4.toml"
sed 's/\["gone","base"\]/["beta","gone"]/' "$S3H/.config/chezmoi/chezmoi.toml" > "$S4C"
S4="$(HOME="$CPT/nohome" "$CHEZMOI" execute-template --init --config "$S4C" --source "$TR" "${PROMPTS[@]}" < home/.chezmoi.toml.tmpl)"
has -F 'teams = ["beta"]' <<<"$S4" || { echo "FAIL teams prompt S4: default is not the known picks: $S4" >&2; exit 1; }
# H1 to H5: hidden teams are not offered, are dropped from picks, and come in through requires.
TRH="$TR"
mkteams <<'EOF4'
teams:
  vis: {dir: vis, requires: [hid]}
  hid: {dir: hid, hidden: true}
EOF4
HERR="$TRB/h1.err"
if HOME="$CPT/nohome" "$CHEZMOI" execute-template --init --source "$TR" "${PROMPTS[@]}" --promptMultichoice "Teams=hid" < home/.chezmoi.toml.tmpl >/dev/null 2>"$HERR"; then
  echo "FAIL teams prompt H1: hidden team accepted as a choice" >&2; exit 1
fi
has -F 'hid: invalid choice' < "$HERR" || { echo "FAIL teams prompt H1: $(cat "$HERR")" >&2; exit 1; }
H2="$(HOME="$CPT/nohome" "$CHEZMOI" execute-template --init --source "$TR" "${PROMPTS[@]}" --promptMultichoice "Teams=vis" < home/.chezmoi.toml.tmpl)"
has -F 'teams = ["vis"]' <<<"$H2" || { echo "FAIL teams prompt H2: $H2" >&2; exit 1; }
chk "$(closure "$TR" '["vis"]')" '[.teams[].id]==["hid","vis"]' H3
H4C="$TRB/h4.toml"
sed 's/\["gone","base"\]/["hid","vis"]/' "$S3H/.config/chezmoi/chezmoi.toml" > "$H4C"
H4="$(HOME="$CPT/nohome" "$CHEZMOI" execute-template --init --config "$H4C" --source "$TR" "${PROMPTS[@]}" < home/.chezmoi.toml.tmpl)"
has -F 'teams = ["vis"]' <<<"$H4" || { echo "FAIL teams prompt H4: $H4" >&2; exit 1; }
mkteams <<'EOF5'
teams:
  hid: {dir: hid, hidden: true}
EOF5
H5="$(HOME="$CPT/nohome" "$CHEZMOI" execute-template --init --source "$TR" "${PROMPTS[@]}" < home/.chezmoi.toml.tmpl)"
has -F 'teams = []' <<<"$H5" || { echo "FAIL teams prompt H5: $H5" >&2; exit 1; }
TR="$TRH"
# T1, T2: the real mapping of the 7 teams
chk "$(closure "$PWD" '["im-backend"]')" '[.teams[].id]==["ariadne-devstack","ov-devstack","ov-nexus","im-backend"]' T1
TERR="$TRB/t2.err"
if HOME="$CPT/nohome" "$CHEZMOI" execute-template --init --source "$PWD" "${PROMPTS[@]}" --promptMultichoice "Teams=ov-nexus" < home/.chezmoi.toml.tmpl >/dev/null 2>"$TERR"; then
  echo "FAIL teams T2: hidden ov-nexus accepted" >&2; exit 1
fi
has -F 'invalid choice' < "$TERR" || { echo "FAIL teams T2: $(cat "$TERR")" >&2; exit 1; }
T2="$(HOME="$CPT/nohome" "$CHEZMOI" execute-template --init --source "$PWD" "${PROMPTS[@]}" --promptMultichoice "Teams=im-backend/im-frontend/ov-core-backend/ov-core-frontend" < home/.chezmoi.toml.tmpl)"
has -F 'teams = ["im-backend","im-frontend","ov-core-backend","ov-core-frontend"]' <<<"$T2" || { echo "FAIL teams T2: $T2" >&2; exit 1; }
# M1: mkteams survives a tracked file that is deleted in the working tree
MK="$(mktemp -d "$TRB/repo.XXXXXX")"
git -C "$MK" init -q && echo a > "$MK/a" && echo b > "$MK/b" && git -C "$MK" add . && git -C "$MK" -c user.name=t -c user.email=t@t commit -qm x && rm "$MK/b"
cd "$MK"
mkteams <<<'teams: {}' 2>"$TRB/mk.err"
cd - >/dev/null
{ [ ! -s "$TRB/mk.err" ] && [ -f "$TR/a" ] && [ ! -e "$TR/b" ]; } || { echo "FAIL mkteams: deleted tracked file: $(cat "$TRB/mk.err")" >&2; exit 1; }

echo "== render managed/static target files =="
for target in .gitconfig .ssh/config .ssh/known_hosts_company \
              .zshenv \
              .config/fish/conf.d/00-ariadne-path.fish \
              .local/bin/chezmoi-personal \
              .local/bin/chezmoi-setup \
              .local/bin/project.sh \
              .config/homebrew/Brewfile \
              .config/1Password/ssh/agent.toml \
              .local/share/devbox/global/default/devbox.json ; do
  echo "-- $target"
  HOME="$CT_HOME" "$CHEZMOI" cat --source "$PWD" "$CT_HOME/$target" >/dev/null
done

echo "== renamed and removed company files are removed =="
# Machines set up before the change still have the old files: fish would load both
# path files, and the git clone shim would stay.
OLDFS=("$CT_HOME/.config/fish/conf.d/00-orgavision-path.fish" "$CT_HOME/.config/fish/conf.d/10-orgavision-git.fish" "$CT_HOME/.local/bin/orgavision-clone-target")
for f in "${OLDFS[@]}"; do mkdir -p "${f%/*}" && echo old > "$f"; done
RM_OUT="$(HOME="$CT_HOME" "$CHEZMOI" apply --source "$PWD" --force --exclude scripts "${OLDFS[@]}" 2>&1)" || true
for f in "${OLDFS[@]}"; do [ ! -e "$f" ] || { echo "FAIL: apply keeps $f: $RM_OUT" >&2; exit 1; }; done
rm -rf "$CT_HOME/.config/fish" "$CT_HOME/.local/bin" "$CT_HOME/.config/chezmoi/chezmoistate.boltdb"

echo "== devbox.json merge =="
DB="$CT_HOME/.local/share/devbox/global/default/devbox.json"
COMPANY='["git@latest","git-lfs@latest","azure-cli@latest","glab@latest","graphviz@latest","jq@latest","_1password-cli@latest","gh@latest"]'
# dbcat SRC [PICKS]: render devbox.json from SRC; PICKS is a TOML array of team ids (empty: no picks)
dbcat() {
  local cfg="$TRB/db.toml"
  if [ -n "${2:-}" ]; then printf '[data]\n  teams = %s\n' "$2" > "$cfg"; else : > "$cfg"; fi
  HOME="$CT_HOME" "$CHEZMOI" cat --source "$1/home" --config "$cfg" "$DB"
}
dbfail() { echo "FAIL devbox $1: $(dbcat "${2:-$PWD}" "${3:-}")" >&2; exit 1; }
mkdir -p "$(dirname "$DB")"
CP="path:$PWD/devbox/plugin.json"
# D8 the company plugin
jq -e '.name and (.packages == '"$COMPANY"')' devbox/plugin.json >/dev/null || { echo "FAIL D8: devbox/plugin.json" >&2; exit 1; }
# D1 no file: company include, no packages
rm -f "$DB"
dbcat "$PWD" | jq -e --arg c "$CP" '.include == [$c] and .packages == [] and has("$schema") and .shell == {"init_hook":[],"scripts":{}}' >/dev/null || dbfail D1
# D2 a merged old file: old entries go, foreign include, own pins and keys stay
echo '{"include":["github:x/y"],"packages":["fzf@latest","git@latest","jq@1.7.1"],"env_from":"/x/.env"}' > "$DB"
dbcat "$PWD" | jq -e --arg c "$CP" '.include == ["github:x/y", $c] and .packages == ["fzf@latest","jq@1.7.1"] and .env_from == "/x/.env"' >/dev/null || dbfail D2
[ "$(dbcat "$PWD" | tail -c2 | od -An -tx1 | tr -d ' ')" = 7d0a ] || dbfail D6-newline  # exactly one trailing newline
echo '{"include":["github:x/y"]}' > "$DB"
dbcat "$PWD" | jq -e --arg c "$CP" '.include == ["github:x/y", $c] and .packages == []' >/dev/null || dbfail D6-noPackages
echo '{"packages":{"fzf":"latest"}}' > "$DB"
[ "$(dbcat "$PWD")" = '{"packages":{"fzf":"latest"}}' ] || dbfail D6-map
printf '{\n  // my note\n  "include": ["github:x/y"],\n  "packages": ["fzf@latest","git@latest",],\n}\n' > "$DB"
dbcat "$PWD" | jq -e --arg c "$CP" '.include == ["github:x/y", $c] and .packages == ["fzf@latest"]' >/dev/null || dbfail D6-jsonc
echo '{not json' > "$DB"
if dbcat "$PWD" >/dev/null 2>&1; then echo "invalid JSON must fail" >&2; exit 1; fi
rm "$DB"
# D9 stale path: includes of another source dir go, a foreign path: plugin stays
echo '{"include":["github:x/y","path:/old/src/devbox/plugin.json","path:/old/src/teams/grp/alpha/plugin.json","path:/home/me/own/plugin.json"],"packages":[]}' > "$DB"
dbcat "$PWD" | jq -e --arg c "$CP" '.include == ["github:x/y","path:/home/me/own/plugin.json", $c]' >/dev/null || dbfail D9
rm "$DB"
# D3 team plugins in the closure, in id order; none for a team without plugin.json
mkteams <<'EOF'
teams:
  base:  {dir: base}
  alpha: {dir: grp/alpha, requires: [base]}
  beta:  {dir: grp/beta, requires: [alpha]}
EOF
mkdir -p "$TR/teams/grp/alpha" "$TR/teams/grp/beta" "$TR/teams/base" "$TR/teams/old" "$TR/teams/moved/alpha"
echo '{"packages":["a@latest"]}' > "$TR/teams/grp/alpha/plugin.json"
echo '{"packages":["b@latest"]}' > "$TR/teams/grp/beta/plugin.json"
TC="path:$TR/devbox/plugin.json"
dbcat "$TR" '["beta"]' | jq -e --arg c "$TC" --arg a "path:$TR/teams/grp/alpha/plugin.json" --arg b "path:$TR/teams/grp/beta/plugin.json" '.include == [$c,$a,$b]' >/dev/null || dbfail D3 "$TR" '["beta"]'
# D4 a deselected team drops out, a foreign include stays
echo "{\"include\":[\"path:$TR/teams/old/plugin.json\",\"github:x/y\"],\"packages\":[]}" > "$DB"
dbcat "$TR" '[]' | jq -e --arg c "$TC" '.include == ["github:x/y", $c]' >/dev/null || dbfail D4 "$TR" '[]'
# D5 the mapping moves alpha: only the new path stays
echo "{\"include\":[\"path:$TR/teams/grp/alpha/plugin.json\"],\"packages\":[]}" > "$DB"
cp "$TR/teams/grp/alpha/plugin.json" "$TR/teams/moved/alpha/plugin.json"
sed -i.bak 's#grp/alpha#moved/alpha#' "$TR/teams/teams.yaml"
dbcat "$TR" '["alpha"]' | jq -e --arg c "$TC" --arg a "path:$TR/teams/moved/alpha/plugin.json" '.include == [$c,$a]' >/dev/null || dbfail D5 "$TR" '["alpha"]'
rm "$DB"
# D7 install-tools reruns when a plugin.json changes
itrender() { printf '[data]\n  teams = ["alpha"]\n' > "$TRB/it.toml"; HOME="$CPT/nohome" "$CHEZMOI" execute-template --source "$TR/home" --config "$TRB/it.toml" < home/run_onchange_install-tools.sh.tmpl; }
H0="$(itrender)"
echo '{"packages":["c@latest"]}' > "$TR/devbox/plugin.json"
H1="$(itrender)"
echo '{"packages":["d@latest"]}' > "$TR/teams/moved/alpha/plugin.json"
H2="$(itrender)"
[ "$H0" != "$H1" ] && [ "$H1" != "$H2" ] || { echo "FAIL D7: install-tools hash ignores plugin.json" >&2; exit 1; }

echo "== ssh config: includes and known_hosts =="
SSH_CFG="$(HOME="$CT_HOME" "$CHEZMOI" cat --source "$PWD" "$CT_HOME/.ssh/config")"
[ "$(sed -n 1p <<<"$SSH_CFG")" = 'Include ~/.ssh/config.d/*' ]
[ "$(sed -n 2p <<<"$SSH_CFG")" = 'Include ~/.orbstack/ssh/config' ]
grep -qx '    UserKnownHostsFile ~/.ssh/known_hosts ~/.ssh/known_hosts_company' <<<"$SSH_CFG"

echo "== gitconfig: gh credential helper without PATH =="
# brew bundle runs git with PATH=/usr/bin:/bin:..., where a bare `gh` helper
# (as gh auth setup-git writes it to ~/.config/git/config) is not found.
GH_BIN="$CT_HOME/.local/share/devbox/global/default/.devbox/nix/profile/default/bin"
mkdir -p "$GH_BIN" "$CT_HOME/.config/git"
printf '#!/bin/sh\necho username=stub\necho password=from-devbox-gh\n' > "$GH_BIN/gh"
chmod +x "$GH_BIN/gh"
printf '[credential "https://github.com"]\n\thelper =\n\thelper = !gh auth git-credential\n' > "$CT_HOME/.config/git/config"
HOME="$CT_HOME" "$CHEZMOI" cat --source "$PWD" "$CT_HOME/.gitconfig" > "$CT_HOME/.gitconfig"
printf 'protocol=https\nhost=github.com\n\n' \
  | env -i HOME="$CT_HOME" PATH=/usr/bin:/bin GIT_TERMINAL_PROMPT=0 GIT_CONFIG_NOSYSTEM=1 \
      "$(command -v git)" credential fill 2>&1 \
  | has -x 'password=from-devbox-gh'
rm -rf "$CT_HOME/.gitconfig" "$CT_HOME/.config/git" "$CT_HOME/.local/share/devbox/global/default/.devbox"

echo "== Homebrew and Devbox tools without an interactive shell =="
# brew bundle, IDEs, scripts and git filters run without an interactive shell
# and with PATH=/usr/bin:/bin. They need git-lfs and the other Devbox tools.
DBX_BIN="$CT_HOME/.local/share/devbox/global/default/.devbox/nix/profile/default/bin"
mkdir -p "$DBX_BIN" "$CT_HOME/repo" "$CT_HOME/.config/fish/conf.d" "$CT_HOME/.local/bin"
printf '#!/bin/sh\necho "$1" >> "%s"\n[ "$1" = filter-process ] && exit 1\nexec cat\n' "$CT_HOME/lfs-calls" > "$DBX_BIN/git-lfs"
chmod +x "$DBX_BIN/git-lfs"
HOME="$CT_HOME" "$CHEZMOI" cat --source "$PWD" "$CT_HOME/.gitconfig" > "$CT_HOME/.gitconfig"
cleanenv() { env -i HOME="$CT_HOME" PATH=/usr/bin:/bin GIT_CONFIG_NOSYSTEM=1 "$@"; }
lfsgit() { cleanenv "$(command -v git)" -C "$CT_HOME/repo" "$@" >/dev/null 2>&1 || true; }
lfsgit init -q
echo '*.bin filter=lfs' > "$CT_HOME/repo/.gitattributes"
echo data > "$CT_HOME/repo/a.bin"
lfsgit add a.bin
# The stub fails the filter-process handshake. Without the process line, git
# runs the clean and smudge lines.
HOME="$CT_HOME" "$CHEZMOI" cat --source "$PWD" "$CT_HOME/.gitconfig" | grep -v '^ *process = ' > "$CT_HOME/.gitconfig"
lfsgit add a.bin
lfsgit cat-file --filters :a.bin
[ "$(cat "$CT_HOME/lfs-calls" 2>/dev/null)" = "$(printf 'filter-process\nclean\nsmudge')" ] \
  || { echo "FAIL: git-lfs filters do not reach the Devbox git-lfs" >&2; exit 1; }
for f in home/dot_zshenv home/dot_config/fish/conf.d/00-ariadne-path.fish home/run_onchange_ensure-bash-path.sh.tmpl; do
  grep -qF '/opt/homebrew/bin/brew shellenv' "$f" || { echo "FAIL: $f lacks brew shellenv" >&2; exit 1; }
done
WANT=("$DBX_BIN")
[ -x /opt/homebrew/bin/brew ] && WANT+=(/opt/homebrew/bin)
# infront NAME CMD...: CMD prints PATH one entry per line; each WANT entry comes
# before /usr/bin. PATH starts with the entries behind /usr/bin, as path_helper
# (macOS login shells) leaves them.
infront() {
  local name="$1" out d n u; shift
  out="$(env -i HOME="$CT_HOME" PATH="/usr/bin:/bin:/opt/homebrew/bin:$DBX_BIN" "$@" 2>/dev/null)"
  u="$(grep -m1 -nxF /usr/bin <<<"$out" | cut -d: -f1)"
  for d in "${WANT[@]}"; do
    n="$(grep -m1 -nxF "$d" <<<"$out" | cut -d: -f1)"
    [ -n "$n" ] && [ "$n" -lt "${u:-999}" ] || { echo "FAIL: $name puts $d behind /usr/bin or drops it" >&2; exit 1; }
  done
}
# A stub devbox, so the interactive blocks run too.
printf '#!/bin/sh\n' > "$CT_HOME/.local/bin/devbox"
chmod +x "$CT_HOME/.local/bin/devbox"
HOME="$CT_HOME" "$CHEZMOI" execute-template --source "$SRC" < home/run_onchange_ensure-bash-path.sh.tmpl > "$CPT/bash-path.sh"
HOME="$CT_HOME" bash "$CPT/bash-path.sh"
infront bash "$(command -v bash)" -c '. "$HOME/.bashrc"; tr : "\n" <<<"$PATH"'
if command -v zsh >/dev/null; then
  HOME="$CT_HOME" "$CHEZMOI" cat --source "$PWD" "$CT_HOME/.zshenv" > "$CT_HOME/.zshenv"
  infront zsh "$(command -v zsh)" -c 'print -l $path'
  # path_helper runs after .zshenv. Only a prompt runs the fix, hence stdin.
  if [ -x /usr/libexec/path_helper ]; then
    infront "login zsh" sh -c 'echo "print -l \$path" | "$0" -li' "$(command -v zsh)"
  fi
fi
if command -v fish >/dev/null; then
  HOME="$CT_HOME" "$CHEZMOI" cat --source "$PWD" "$CT_HOME/.config/fish/conf.d/00-ariadne-path.fish" \
    > "$CT_HOME/.config/fish/conf.d/00-ariadne-path.fish"
  infront fish "$(command -v fish)" -c 'printf "%s\n" $PATH'
  infront "interactive fish" "$(command -v fish)" -ic 'printf "%s\n" $PATH'
fi
rm -rf "$CT_HOME/.gitconfig" "$CT_HOME/repo" "$CT_HOME/lfs-calls" "$CT_HOME/.bashrc" "$CT_HOME/.zshenv" \
  "$CT_HOME/.local/bin" "$CT_HOME/.config/fish" "$CT_HOME/.local/share/fish" "$CT_HOME/.local/share/devbox/global/default/.devbox"

echo "== shell drop-ins =="
# Teams drop POSIX sh snippets into ~/.config/shell/conf.d. bash and zsh load
# them after the PATH lines, so snippets see the Devbox tools.
for f in home/dot_zshenv home/run_onchange_ensure-bash-path.sh.tmpl; do
  grep -qF '.config/shell/conf.d/*.sh' "$f" || { echo "FAIL: $f lacks the shell drop-in loader" >&2; exit 1; }
done
DROP="$CT_HOME/.config/shell/conf.d"
HOME="$CT_HOME" "$CHEZMOI" execute-template --source "$SRC" < home/run_onchange_ensure-bash-path.sh.tmpl > "$CPT/bash-path.sh"
rm -f "$CT_HOME/.bashrc"
HOME="$CT_HOME" bash "$CPT/bash-path.sh"
HOME="$CT_HOME" "$CHEZMOI" cat --source "$PWD" "$CT_HOME/.zshenv" > "$CT_HOME/.zshenv"
# bash itself warns about the missing terminal; that is not snippet output.
dropbash() { env -i LC_ALL=C HOME="$CT_HOME" PATH=/usr/bin:/bin "$(command -v bash)" --rcfile "$CT_HOME/.bashrc" -ic "$1" </dev/null 2>&1 | grep -v -e 'no job control' -e 'terminal process group' -e 'Inappropriate ioctl' || true; }
dropzsh() { env -i HOME="$CT_HOME" ZDOTDIR="$CT_HOME" PATH=/usr/bin:/bin "$(command -v zsh)" -c "$1" </dev/null 2>&1; }
# L4: no conf.d directory, no output.
[ -z "$(dropbash true)" ] || { echo "FAIL: bash prints output without conf.d" >&2; exit 1; }
if command -v zsh >/dev/null; then
  [ -z "$(dropzsh true)" ] || { echo "FAIL: zsh prints output without conf.d" >&2; exit 1; }
fi
mkdir -p "$DROP"
[ -z "$(dropbash true)" ] || { echo "FAIL: bash prints output with an empty conf.d" >&2; exit 1; }
# L2: name order, and the Devbox bin is on PATH inside a snippet.
cat > "$DROP/a.sh" <<'EOF'
export TEAMSNIP="${TEAMSNIP}:a"
case ":$PATH:" in *":$HOME/.local/share/devbox/global/default/.devbox/nix/profile/default/bin:"*) export TEAMPATH=yes ;; *) export TEAMPATH=no ;; esac
EOF
echo 'export TEAMSNIP="${TEAMSNIP}:b"' > "$DROP/b.sh"
[ "$(dropbash 'printf %s "$TEAMSNIP $TEAMPATH"')" = ":a:b yes" ] \
  || { echo "FAIL: bash does not load conf.d snippets in order after PATH" >&2; exit 1; }
# L3: zsh loads them in a non-interactive shell too.
if command -v zsh >/dev/null; then
  [ "$(dropzsh 'printf %s "$TEAMSNIP $TEAMPATH"')" = ":a:b yes" ] \
    || { echo "FAIL: zsh does not load conf.d snippets in order after PATH" >&2; exit 1; }
fi
# L5: a POSIX glob without a match is silent in zsh (snippets are sourced in sh emulation)
if command -v zsh >/dev/null; then
  echo 'for f in /nonexistent/*; do :; done' > "$DROP/c.sh"
  [ -z "$(dropzsh true)" ] || { echo "FAIL: zsh prints output for an unmatched glob in a snippet: $(dropzsh true)" >&2; exit 1; }
fi
rm -rf "$CT_HOME/.config/shell" "$CT_HOME/.bashrc" "$CT_HOME/.zshenv" "$CT_HOME/.local"

echo "== Devbox init hooks in interactive shells =="
# Interactive shells run `devbox global shellenv --init-hook`, so plugin init
# hooks (direnv, completions, aliases) load. Like devbox, the stub prints fish
# syntax when SHELL names fish. Its failing last line must not stop the shell.
mkdir -p "$CT_HOME/.local/bin" "$CT_HOME/.config/fish/conf.d"
cat > "$CT_HOME/.local/bin/devbox" <<'EOF'
#!/bin/sh
[ "$*" = "global shellenv --init-hook" ] || exit 0
case "${SHELL##*/}" in fish) echo 'set -gx DEVBOX_HOOK fish' ;; *) echo 'export DEVBOX_HOOK=posix' ;; esac
echo false
exit 1
EOF
chmod +x "$CT_HOME/.local/bin/devbox"
HOME="$CT_HOME" bash "$CPT/bash-path.sh"
HOME="$CT_HOME" "$CHEZMOI" cat --source "$PWD" "$CT_HOME/.zshenv" > "$CT_HOME/.zshenv"
hookfail() { echo "FAIL init hook: $1" >&2; exit 1; }
[ "$(dropbash 'printf %s "$DEVBOX_HOOK"')" = posix ] || hookfail "interactive bash: $(dropbash 'printf %s "$DEVBOX_HOOK"')"
[ -z "$(env -i HOME="$CT_HOME" PATH=/usr/bin:/bin "$(command -v bash)" -c '. "$HOME/.bashrc"; printf %s "$DEVBOX_HOOK"')" ] \
  || hookfail "non-interactive bash runs it"
if command -v zsh >/dev/null; then
  # stderr stays out: Ubuntu's /etc/zsh/zshrc runs compinit, which complains on runners with group-writable fpath directories.
  hookzsh() { env -i HOME="$CT_HOME" ZDOTDIR="$CT_HOME" PATH=/usr/bin:/bin "$(command -v zsh)" -ic "$1" </dev/null 2>/dev/null; }
  [ "$(hookzsh 'printf %s "$DEVBOX_HOOK"')" = posix ] || hookfail "interactive zsh: $(hookzsh 'printf %s "$DEVBOX_HOOK"')"
  [ -z "$(dropzsh 'printf %s "$DEVBOX_HOOK"')" ] || hookfail "non-interactive zsh runs it"
  # The git clone shim moved to the personal repo: no git function from the company files.
  [ "$(hookzsh 'whence -w git')" != "git: function" ] || hookfail "interactive zsh defines a git function"
fi
[ "$(dropbash 'type -t git')" != function ] || hookfail "interactive bash defines a git function"
if command -v fish >/dev/null; then
  HOME="$CT_HOME" "$CHEZMOI" cat --source "$PWD" "$CT_HOME/.config/fish/conf.d/00-ariadne-path.fish" \
    > "$CT_HOME/.config/fish/conf.d/00-ariadne-path.fish"
  # Personal conf.d files such as atuin.fish sort after 00-ariadne-path.fish and need the hook's environment.
  echo 'set -g SEEN $DEVBOX_HOOK' > "$CT_HOME/.config/fish/conf.d/atuin.fish"
  # SHELL=/bin/zsh: fish started from zsh still gets fish syntax.
  hookfish() { env -i HOME="$CT_HOME" PATH=/usr/bin:/bin SHELL=/bin/zsh "$(command -v fish)" "$@" </dev/null 2>/dev/null; }
  [ "$(hookfish -ic 'printf %s "$SEEN"')" = fish ] || hookfail "interactive fish: $(hookfish -ic 'printf %s "$SEEN"')"
  # Child processes (refresh-global, devbox shell) need an absolute SHELL that names fish.
  FS='sh -c '\''test -x "$SHELL" && printf %s "${SHELL##*/}"'\'
  [ "$(hookfish -ic "$FS")" = fish ] || hookfail "interactive fish exports SHELL=$(hookfish -ic 'printf %s $SHELL')"
  [ -z "$(hookfish -c 'printf %s "$DEVBOX_HOOK"')" ] || hookfail "non-interactive fish runs it"
fi
rm -rf "$CT_HOME/.bashrc" "$CT_HOME/.zshenv" "$CT_HOME/.local" "$CT_HOME/.config/fish"

echo "== render + check shell scripts =="
for tmpl in \
  home/run_once_install-devbox.sh.tmpl \
  home/run_onchange_install-tools.sh.tmpl \
  home/run_after_apply-personal.sh.tmpl \
  home/run_after_install-personal-tools.sh.tmpl \
  home/run_onchange_ensure-bash-path.sh.tmpl \
  home/run_after_00-ssh-access.sh.tmpl ; do
  echo "-- $tmpl"
  for h in "$CT_HOME" "$CT_HOME_URL"; do
    HOME="$h" "$CHEZMOI" execute-template --source "$SRC" < "$tmpl" > "$CPT/rendered.sh"
    bash -n "$CPT/rendered.sh"
    if command -v shellcheck >/dev/null; then shellcheck -S warning "$CPT/rendered.sh" || true; fi
  done
done

echo "== install-tools on Linux =="
IT="$CPT/it"; mkdir -p "$IT/bin"
HOME="$CT_HOME" "$CHEZMOI" execute-template --source "$SRC" < home/run_onchange_install-tools.sh.tmpl > "$IT/run.sh"
# Stubs log "name args" to $IL and never run the real command. dpkg -s knows only $IT_PKGS.
cat > "$IT/stub" <<'STUB'
#!/bin/bash
n=$(basename "$0"); echo "$n $*" >> "$IL"; cat >/dev/null
case "$n $1" in
  "uname -m") echo x86_64 ;;
  uname*) echo Linux ;;
  "dpkg --print-architecture") echo amd64 ;;
  "dpkg -s") shift; for p in "$@"; do [[ " $IT_PKGS " == *" $p "* ]] || exit 1; done ;;
esac
exit 0
STUB
for n in uname sudo dpkg curl devbox snap id lsb_release docker; do cp "$IT/stub" "$IT/bin/$n"; chmod +x "$IT/bin/$n"; done
itfail() { echo "FAIL install-tools: $*" >&2; exit 1; }
# it <installed packages> [claude]: fresh HOME and log, docker on PATH,
# ~/.local/bin/claude if asked, run the script
it() {
  rm -rf "$IT/h"; mkdir -p "$IT/h/.local/bin"; : > "$IT/log"
  [ -z "${2:-}" ] || cp "$IT/stub" "$IT/h/.local/bin/claude"
  rc=0; HOME="$IT/h" PATH="$IT/bin:/usr/bin:/bin" IL="$IT/log" IT_PKGS="$1" bash "$IT/run.sh" >"$IT/out" 2>&1 </dev/null || rc=$?
  [ "$rc" = 0 ] || itfail "exit $rc: $(cat "$IT/out")"
}
INSTALL='sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-compose-plugin'
ENABLE='sudo systemctl enable --now docker.service containerd.service'
# I1 docker on PATH without the docker-ce packages (docker.io, snap): official install
it ""; grep -qxF "$INSTALL" "$IT/log" && grep -qxF "$ENABLE" "$IT/log" || itfail "I1 docker.io"
it "docker-ce"; grep -qxF "$INSTALL" "$IT/log" || itfail "I1 compose plugin missing"
# I2 packages present: no install, services still enabled
it "docker-ce docker-compose-plugin"
! grep -qF 'apt-get install -y docker-ce' "$IT/log" && grep -qxF "$ENABLE" "$IT/log" || itfail "I2 packages present"
# I3 Claude Code: native installer only while claude is missing
it ""; grep -qxF 'curl -fsSL https://claude.ai/install.sh' "$IT/log" || itfail "I3 claude missing"
it "" claude; ! grep -qF 'claude.ai/install.sh' "$IT/log" || itfail "I3 claude present"
# I4 1Password: debsig-verify policy and keyring next to the apt repo
it ""; grep -qxF 'sudo tee /etc/debsig/policies/AC2D62742012EA22/1password.pol' "$IT/log" \
  && grep -qxF 'sudo gpg --yes --dearmor --output /usr/share/debsig/keyrings/AC2D62742012EA22/debsig.gpg' "$IT/log" || itfail "I4 1password debsig"
echo "install-tools OK"

echo "== known_hosts & agent.toml =="
ssh-keygen -l -f home/private_dot_ssh/known_hosts_company >/dev/null
python3 -c "import tomllib, sys; c = tomllib.load(open('home/dot_config/1Password/ssh/agent.toml','rb')); sys.exit(0 if [k['vault'] for k in c['ssh-keys']] == ['Employee'] else 'agent.toml: vault is not Employee')"

echo "== shell-config syntax (best effort) =="
if command -v zsh >/dev/null; then zsh -n home/dot_zshenv && echo "zsh -n OK"; fi
if command -v fish >/dev/null; then
  fish -n home/dot_config/fish/conf.d/00-ariadne-path.fish
  echo "fish -n OK"
fi
bash -n home/dot_local/bin/executable_project.sh && echo "bash -n (project.sh) OK"
if command -v shellcheck >/dev/null; then shellcheck -S warning home/dot_local/bin/executable_project.sh; fi

echo "== project.sh =="
PJ="$PWD/home/dot_local/bin/executable_project.sh"
PJT="$(mktemp -d "$TRB/pj.XXXXXX")"
pjfail() { echo "FAIL project.sh: $*" >&2; exit 1; }
# Stub git: logs its args, prints $PJ_BRANCH for rev-parse, fails on "fail", a clone creates <target>/.git.
# PJ_IDEA=dir: the clone has .idea as a symlink to $PJ_OUT. PJ_IDEA=name: .idea/.name links to $PJ_OUT/victim.
mkdir -p "$PJT/bin"
cat > "$PJT/bin/git" <<'EOF'
#!/bin/sh
echo "git $*" >> "$PJ_LOG"
{ for a; do printf '[%s]' "$a"; done; echo; } >> "$PJ_LOG.args"
case "$*" in
  *rev-parse*) [ "$PJ_BRANCH" != unborn ] || exit 1; echo "$PJ_BRANCH" ;;
  *fail*) exit 1 ;;
  clone*) for a; do last="$a"; done; mkdir -p "$last/.git"
    case "$PJ_IDEA" in
      dir) ln -s "$PJ_OUT" "$last/.idea" ;;
      name) mkdir "$last/.idea" && ln -s "$PJ_OUT/victim" "$last/.idea/.name" ;;
    esac ;;
esac
EOF
chmod +x "$PJT/bin/git"
# pj HOME ARGS...: exit code on stdout, git calls in $PJT/log, stderr in $PJT/err
pj() { local h="$1"; shift; : > "$PJT/log"; : > "$PJT/log.args"; rc=0; HOME="$h" PATH="$PJT/bin:$PATH" PJ_LOG="$PJT/log" PJ_BRANCH="${PJ_BRANCH:-main}" PJ_IDEA="${PJ_IDEA:-}" PJ_OUT="${PJ_OUT:-}" bash "$PJ" "$@" >/dev/null 2>"$PJT/err" || rc=$?; echo "$rc"; }
# P1 usage errors: no argument, an absolute path, a segment starting with a dot
for a in none /abs a/../b a/.hidden .git; do
  if [ "$a" = none ]; then rc1="$(pj "$PJT/h1")"; else rc1="$(pj "$PJT/h1" "$a")"; fi
  [ "$rc1" = 1 ] && grep -q '^Usage: project.sh <path>' "$PJT/err" && [ ! -s "$PJT/log" ] || pjfail "P1 usage for $a: $(cat "$PJT/err")"
done
# P2 fresh clone to ~/dev/<path>/source (HOME with a space), .idea/.name holds the last segment
H2="$PJT/h 2"; D2="$H2/dev/core/backend-team/backend/source"
[ "$(pj "$H2" core/backend-team/backend)" = 0 ] || pjfail "P2 exit: $(cat "$PJT/err")"
[ "$(cat "$PJT/log")" = "git clone git@gitlab.com:orgavision/core/backend-team/backend $D2" ] || pjfail "P2 calls: $(cat "$PJT/log")"
# One argument per bracket: an unquoted clone target splits at the space in HOME.
[ "$(cat "$PJT/log.args")" = "[clone][git@gitlab.com:orgavision/core/backend-team/backend][$D2]" ] || pjfail "P2 clone arguments: $(cat "$PJT/log.args")"
[ "$(cat "$D2/.idea/.name")" = backend ] || pjfail "P2 .idea/.name: $(cat "$D2/.idea/.name")"
# P3 existing clone on main: pull, no clone
[ "$(pj "$H2" core/backend-team/backend)" = 0 ] && grep -qxF "git -C $D2 pull" "$PJT/log" && ! grep -q 'clone' "$PJT/log" || pjfail "P3 pull on main: $(cat "$PJT/log")"
[ "$(PJ_BRANCH=master pj "$H2" core/backend-team/backend)" = 0 ] && grep -qxF "git -C $D2 pull" "$PJT/log" || pjfail "P3 pull on master: $(cat "$PJT/log")"
# P4 another branch: no pull
[ "$(PJ_BRANCH=feature/x pj "$H2" core/backend-team/backend)" = 0 ] && ! grep -q 'pull\|clone' "$PJT/log" || pjfail "P4 no pull on a branch: $(cat "$PJT/log")"
# P5 a folder without .git is moved aside to source-XXXXX, then cloned
mkdir -p "$PJT/h5/dev/x/source" && echo keep > "$PJT/h5/dev/x/source/f"
[ "$(pj "$PJT/h5" x)" = 0 ] && grep -qxF "git clone git@gitlab.com:orgavision/x $PJT/h5/dev/x/source" "$PJT/log" || pjfail "P5 clone: $(cat "$PJT/log")"
MV5=("$PJT"/h5/dev/x/source-?????)
[ "${#MV5[@]}" = 1 ] && [ "$(cat "${MV5[0]}/f" 2>/dev/null)" = keep ] || pjfail "P5 moved folder: $(ls "$PJT/h5/dev/x")"
# P6 a failing clone or pull exits non-zero
[ "$(pj "$PJT/h6" x/fail)" != 0 ] || pjfail "P6 failing clone exits 0"
mkdir -p "$PJT/h6/dev/x/fail/source/.git"
[ "$(pj "$PJT/h6" x/fail)" != 0 ] && grep -q ' pull$' "$PJT/log" || pjfail "P6 failing pull exits 0: $(cat "$PJT/log")"
# P7 a clone with .idea as a symlink: nothing written through it, a note on stderr, exit 0
mkdir -p "$PJT/out7"
[ "$(PJ_IDEA=dir PJ_OUT="$PJT/out7" pj "$PJT/h7" x)" = 0 ] && [ ! -e "$PJT/out7/.name" ] && grep -q 'symlink' "$PJT/err" \
  || pjfail "P7 .idea symlink: $(ls -A "$PJT/out7") $(cat "$PJT/err")"
# P8 a clone with .idea/.name as a symlink: its target stays unchanged
mkdir -p "$PJT/out8" && echo keep > "$PJT/out8/victim"
[ "$(PJ_IDEA=name PJ_OUT="$PJT/out8" pj "$PJT/h8" x)" = 0 ] && [ "$(cat "$PJT/out8/victim")" = keep ] && grep -q 'symlink' "$PJT/err" \
  || pjfail "P8 .idea/.name symlink: $(cat "$PJT/out8/victim") $(cat "$PJT/err")"
# P9 rev-parse fails (unborn HEAD): non-zero, the repo is named, .idea/.name not written
mkdir -p "$PJT/h9/dev/x/source/.git"
[ "$(PJ_BRANCH=unborn pj "$PJT/h9" x)" != 0 ] && grep -qF "$PJT/h9/dev/x/source" "$PJT/err" && [ ! -e "$PJT/h9/dev/x/source/.idea" ] \
  || pjfail "P9 rev-parse failure: $(cat "$PJT/err")"
echo "project.sh OK"

echo "== chezmoi-personal =="
CP="$PWD/home/dot_local/bin/executable_chezmoi-personal"
cpfail() { echo "FAIL chezmoi-personal: $*" >&2; exit 1; }
cprc() { rc=0; "$@" >"$CPT/out" 2>"$CPT/err" || rc=$?; echo "$rc"; }
mkdir -p "$CPT/darwin" "$CPT/linux" "$CPT/plugin" "$CPT/home/.config/chezmoi"
printf '#!/bin/sh\necho Darwin\n' > "$CPT/darwin/uname"
printf '#!/bin/sh\necho Linux\n' > "$CPT/linux/uname"
chmod +x "$CPT/darwin/uname" "$CPT/linux/uname"
ln -s "$CP" "$CPT/plugin/chezmoi-personal"
printf '[data]\n    personal_repo_url = "/elsewhere"\n' > "$CPT/home/.config/chezmoi/chezmoi.toml"
TOML_SUM="$(cksum < "$CPT/home/.config/chezmoi/chezmoi.toml")"
export GIT_AUTHOR_NAME=lint GIT_AUTHOR_EMAIL=lint@example.invalid
export GIT_COMMITTER_NAME=lint GIT_COMMITTER_EMAIL=lint@example.invalid
export GIT_CONFIG_GLOBAL=/dev/null
# T1 no subcommand, T2 unknown subcommand, T3 --help, T4 init without dir
[ "$(cprc "$CP")" = 2 ] && grep -q init "$CPT/err" || cpfail "T1 no subcommand"
[ "$(cprc "$CP" frobnicate)" = 2 ] || cpfail "T2 unknown subcommand"
[ "$(cprc "$CP" --help)" = 0 ] && grep -q init "$CPT/out" || cpfail "T3 --help"
[ "$(cprc "$CP" init)" = 2 ] || cpfail "T4 init without dir"
# T4b init -h/--help: usage on stdout, exit 0, nothing created. Other -x: exit 2.
for h in -h --help; do
  [ "$(cd "$CPT" && cprc "$CP" init "$h")" = 0 ] && grep -q 'Usage' "$CPT/out" && [ ! -s "$CPT/err" ] && [ ! -e "$CPT/$h" ] || cpfail "T4b init $h"
done
[ "$(cprc "$CP" init -x)" = 2 ] && grep -q 'Usage' "$CPT/err" && [ ! -s "$CPT/out" ] || cpfail "T4b init -x"
# T5 directory with only a hidden file is not empty
mkdir "$CPT/busy" && : > "$CPT/busy/.DS_Store"
[ "$(cprc "$CP" init "$CPT/busy")" = 1 ] || cpfail "T5 exit"
[ "$(ls -A "$CPT/busy")" = .DS_Store ] || cpfail "T5 directory changed"
# T6 target is a file
echo keep > "$CPT/afile"
[ "$(cprc "$CP" init "$CPT/afile")" = 1 ] && [ "$(cat "$CPT/afile")" = keep ] || cpfail "T6 file target"
# T7 macOS, missing directory with a space, HOME with an existing chezmoi.toml
M="$CPT/mac/My Repos/dotfiles"
[ "$(HOME="$CPT/home" PATH="$CPT/darwin:$PATH" cprc "$CP" init "$M")" = 0 ] || cpfail "T7 exit: $(cat "$CPT/err")"
[ "$(cat "$M/.chezmoiroot")" = home ] && [ -f "$M/home/.keep" ] && [ ! -s "$M/home/.keep" ] || cpfail "T7 chezmoiroot/home"
jq -e '. == {"packages": []}' "$M/personal-packages.json" >/dev/null || cpfail "T7 personal-packages.json"
[ -f "$M/Brewfile.personal" ] && ! grep -qvE '^(#|$)' "$M/Brewfile.personal" || cpfail "T7 Brewfile.personal"
[ "$(git -C "$M" rev-list --count HEAD)" = 1 ] && [ "$(git -C "$M" branch --show-current)" = main ] || cpfail "T7 git"
[ "$(git -C "$M" log -1 --format=%s)" = "Personal dotfiles skeleton" ] && [ -z "$(git -C "$M" status --porcelain)" ] || cpfail "T7 commit"
MABS="$(cd "$M" && pwd -P)"
for s in "$MABS" personal_repo_url "chezmoi apply" docs/customizing.md; do grep -qF "$s" "$CPT/out" || cpfail "T7 output lacks $s"; done
# T8 Linux: no Brewfile.personal
L="$CPT/linux-repo"
[ "$(PATH="$CPT/linux:$PATH" cprc "$CP" init "$L")" = 0 ] && [ ! -e "$L/Brewfile.personal" ] && [ -f "$L/personal-packages.json" ] || cpfail "T8 linux"
# T9 relative path prints an absolute path
mkdir "$CPT/rel" && (cd "$CPT/rel" && PATH="$CPT/linux:$PATH" "$CP" init sub/repo > "$CPT/out") || cpfail "T9 exit"
grep -qF "$(cd "$CPT/rel/sub/repo" && pwd -P)" "$CPT/out" || cpfail "T9 path not absolute"
# T10 chezmoi.toml untouched
[ "$(cksum < "$CPT/home/.config/chezmoi/chezmoi.toml")" = "$TOML_SUM" ] || cpfail "T10 chezmoi.toml changed"
# T11 the skeleton is a valid, empty personal source
: > "$CPT/empty.toml"
[ -z "$("$CHEZMOI" managed --config "$CPT/empty.toml" --persistent-state "$CPT/s.boltdb" --source "$L")" ] || cpfail "T11 managed not empty"
# T12 plugin call
HOME="$CPT/home" PATH="$CPT/plugin:$CPT/linux:$PATH" "$CHEZMOI" personal init "$CPT/plugin-repo" >/dev/null && [ -f "$CPT/plugin-repo/.chezmoiroot" ] || cpfail "T12 plugin"
# T13 syntax and shellcheck
sh -n "$CP" || cpfail "T13 sh -n"
if command -v shellcheck >/dev/null; then shellcheck -S warning "$CP" || cpfail "T13 shellcheck"; fi
echo "chezmoi-personal OK"

echo "== personal tool lists =="
PT="$(mktemp -d)"
ptfail() { echo "FAIL personal tools: $*" >&2; exit 1; }
HOME="$CT_HOME" "$CHEZMOI" execute-template --source "$SRC" < home/run_after_install-personal-tools.sh.tmpl > "$PT/run.sh"
if command -v shellcheck >/dev/null; then shellcheck -S warning "$PT/run.sh" || ptfail "shellcheck"; fi
mkdir -p "$PT/mac" "$PT/linux" "$PT/home"
for b in mac linux; do
  printf '#!/bin/sh\necho "devbox $*" >> "$PT_LOG"\n' > "$PT/$b/devbox"
  printf '#!/bin/sh\necho "brew $*" >> "$PT_LOG"\n[ -z "${BREW_FAIL:-}" ]\n' > "$PT/$b/brew"
done
printf '#!/bin/sh\necho Darwin\n' > "$PT/mac/uname"
printf '#!/bin/sh\necho Linux\n' > "$PT/linux/uname"
chmod +x "$PT"/mac/* "$PT"/linux/*
export PT_LOG="$PT/log"
ptrun() { : > "$PT_LOG"; rc=0; HOME="$PT/home" XDG_STATE_HOME= PATH="$PT/$1:$PATH" bash "$PT/run.sh" >/dev/null 2>&1 || rc=$?; echo "$rc"; }
STATE="$PT/home/.local/state/orgavision-dev/personal-tools.sha256"
CLONE="$PT/home/.local/share/orgavision-dev/personal"
# P1 no clone
[ "$(ptrun mac)" = 0 ] && [ ! -s "$PT_LOG" ] && [ ! -e "$STATE" ] || ptfail "P1 no clone"
# P2 first run on macOS
mkdir -p "$CLONE"
echo '{"packages":["fzf@latest","ripgrep@latest"]}' > "$CLONE/personal-packages.json"
echo 'cask "raycast"' > "$CLONE/Brewfile.personal"
[ "$(ptrun mac)" = 0 ] || ptfail "P2 exit"
grep -qx 'devbox global add fzf@latest' "$PT_LOG" && grep -qx 'devbox global add ripgrep@latest' "$PT_LOG" || ptfail "P2 devbox calls"
grep -qx "brew bundle install --file $CLONE/Brewfile.personal" "$PT_LOG" && [ -s "$STATE" ] || ptfail "P2 brew call or state"
# P3 nothing changed: no devbox or brew call at all
[ "$(ptrun mac)" = 0 ] && [ ! -s "$PT_LOG" ] || ptfail "P3 rerun without change"
# P4 Brewfile.personal changed
echo 'cask "signal"' >> "$CLONE/Brewfile.personal"
[ "$(ptrun mac)" = 0 ] && grep -q '^brew bundle install' "$PT_LOG" || ptfail "P4 Brewfile change"
# P5 a failing brew keeps the old hash
OLD="$(cat "$STATE")"
echo 'cask "thaw"' >> "$CLONE/Brewfile.personal"
[ "$(BREW_FAIL=1 ptrun mac)" != 0 ] && [ "$(cat "$STATE")" = "$OLD" ] || ptfail "P5 failure handling"
# P6 Linux: no brew, Brewfile changes trigger nothing
rm -f "$STATE"
[ "$(ptrun linux)" = 0 ] && grep -q '^devbox global add' "$PT_LOG" && ! grep -q '^brew' "$PT_LOG" || ptfail "P6 linux first run"
echo 'cask "arc"' >> "$CLONE/Brewfile.personal"
[ "$(ptrun linux)" = 0 ] && [ ! -s "$PT_LOG" ] || ptfail "P6 linux Brewfile change"
# P7 install-tools no longer handles personal lists
! grep -nE 'PERSONAL_DIR|personal-packages\.json|Brewfile\.personal' home/run_onchange_install-tools.sh.tmpl || ptfail "P7 install-tools"
# P8 tools-only clone (no .chezmoiroot) is pulled, new package installs
PO="$PT/origin"; PH2="$PT/home2"; PC2="$PH2/.local/share/orgavision-dev/personal"
mkdir "$PO" && git -C "$PO" init -q -b main
echo '{"packages":["fzf@latest"]}' > "$PO/personal-packages.json"
git -C "$PO" add -A && git -C "$PO" commit -q -m one
mkdir -p "$PH2/.local/share/orgavision-dev" && git clone -q "$PO" "$PC2"
echo '{"packages":["fzf@latest","bat@latest"]}' > "$PO/personal-packages.json"
git -C "$PO" commit -q -am two
: > "$PT_LOG"; HOME="$PH2" XDG_STATE_HOME= PATH="$PT/linux:$PATH" bash "$PT/run.sh" >/dev/null 2>&1 || ptfail "P8 exit"
grep -qx 'devbox global add bat@latest' "$PT_LOG" || ptfail "P8 tools-only clone not pulled"
# P9 clone with .chezmoiroot is left to run_after_apply-personal: not pulled here
PH3="$PT/home3"; PC3="$PH3/.local/share/orgavision-dev/personal"
echo home > "$PO/.chezmoiroot" && git -C "$PO" add -A && git -C "$PO" commit -q -m root
mkdir -p "$PH3/.local/share/orgavision-dev" && git clone -q "$PO" "$PC3"
git -C "$PO" commit -q --allow-empty -m three
: > "$PT_LOG"; HOME="$PH3" XDG_STATE_HOME= PATH="$PT/linux:$PATH" bash "$PT/run.sh" >/dev/null 2>&1 || ptfail "P9 exit"
[ "$(git -C "$PC3" rev-parse HEAD)" != "$(git -C "$PO" rev-parse HEAD)" ] || ptfail "P9 clone with .chezmoiroot was pulled"
echo "personal tool lists OK"
echo "== personal clone =="
pcfail() { echo "FAIL personal clone: $*" >&2; exit 1; }
# Render run_after_apply-personal with a given personal_repo_url to $PCT/<name>.sh.
pcrender() {
  mkdir -p "$PCT/cfg-$1/.config/chezmoi"
  printf '[data]\n    firstname = "Max"\n    lastname = "Muster"\n    email = "max.muster@ariadne.io"\n    personal_repo_url = "%s"\n' "$2" \
    > "$PCT/cfg-$1/.config/chezmoi/chezmoi.toml"
  HOME="$PCT/cfg-$1" "$CHEZMOI" execute-template --source "$SRC" < home/run_after_apply-personal.sh.tmpl > "$PCT/$1.sh"
}
# Run a rendered script with HOME=$2. Prints the exit code. Output goes to $PCT/out.
pcrun() { rc=0; HOME="$2" bash "$PCT/$1.sh" > "$PCT/out" 2>&1 < /dev/null || rc=$?; echo "$rc"; }
PCO="$PCT/origin"; mkdir "$PCO" && git -C "$PCO" init -q -b main
echo x > "$PCO/README" && git -C "$PCO" add -A
git -C "$PCO" -c user.name=lint -c user.email=lint@example.invalid commit -q -m one
REL=.local/share/orgavision-dev/personal
pcrender empty ""
pcrender local "$PCO"
pcrender missing "$PCT/missing"
# PC1 empty URL: no clone
[ "$(pcrun empty "$PCT/h1")" = 0 ] && [ ! -e "$PCT/h1/$REL" ] || pcfail "PC1 empty URL"
# PC2 first apply clones (origin has no .chezmoiroot, so the script ends after the clone)
[ "$(pcrun local "$PCT/h2")" = 0 ] && [ "$(git -C "$PCT/h2/$REL" rev-parse HEAD)" = "$(git -C "$PCO" rev-parse HEAD)" ] || pcfail "PC2 clone"
# PC3 clone present: no second clone, no NOTE
touch "$PCT/h2/$REL/untracked"
[ "$(pcrun local "$PCT/h2")" = 0 ] && [ -e "$PCT/h2/$REL/untracked" ] && ! grep -q 'NOTE: cannot clone' "$PCT/out" || pcfail "PC3 existing clone"
# PC4 unreachable URL: NOTE, exit 0, no clone directory
[ "$(pcrun missing "$PCT/h4")" = 0 ] && [ ! -e "$PCT/h4/$REL" ] || pcfail "PC4 exit or leftover"
grep -qF "NOTE: cannot clone the personal repo $PCT/missing. Run \"chezmoi setup ssh\", then \"chezmoi apply\"." "$PCT/out" || pcfail "PC4 NOTE text"
# PC5 non-git directory at the clone path: NOTE, exit 0, content stays
mkdir -p "$PCT/h5/$REL" && touch "$PCT/h5/$REL/keep"
[ "$(pcrun local "$PCT/h5")" = 0 ] && [ -e "$PCT/h5/$REL/keep" ] && grep -q 'NOTE: cannot clone' "$PCT/out" || pcfail "PC5 non-git directory"
# PC6 no git and no devbox on PATH: NOTE, exit 0
mkdir -p "$PCT/nogit"; rc=0
HOME="$PCT/h6" PATH="$PCT/nogit" /bin/bash "$PCT/local.sh" > "$PCT/out" 2>&1 < /dev/null || rc=$?
[ "$rc" = 0 ] && [ ! -e "$PCT/h6/$REL" ] && grep -q 'NOTE: cannot clone' "$PCT/out" || pcfail "PC6 git missing"
grep -qxF "NOTE: cannot clone the personal repo $PCO: git not found. Open a new shell, then run \"chezmoi apply\"." "$PCT/out" || pcfail "PC6 NOTE text"
# PC7 no prompt, no hang
for o in BatchMode=yes ConnectTimeout=10 StrictHostKeyChecking=accept-new; do grep -qF -- "-o $o" "$PCT/local.sh" || pcfail "PC7 lacks $o"; done
# PC8 the external and the run_before gate are gone
[ ! -e home/.chezmoiexternal.toml.tmpl ] && [ ! -e home/run_before_clone-personal.sh.tmpl ] || pcfail "PC8 old clone path still present"
# PC9 name order: SSH setup, then clone and apply, then tool lists, then teams
[ "$(ls home | LC_ALL=C sort | grep '^run_after_' | tr '\n' ' ')" = "run_after_00-ssh-access.sh.tmpl run_after_apply-personal.sh.tmpl run_after_install-personal-tools.sh.tmpl run_after_teams.sh.tmpl " ] || pcfail "PC9 run_after order"
# PC10 devbox only in ~/.local/bin: the fallback finds it and git
mkdir -p "$PCT/h10/.local/bin" "$PCT/gitdir"; ln -sf "$(command -v git)" "$PCT/gitdir/git"
printf '#!/bin/bash\necho "export PATH=\\"%s:\\$PATH\\""\n' "$PCT/gitdir" > "$PCT/h10/.local/bin/devbox"
chmod +x "$PCT/h10/.local/bin/devbox"; rc=0
HOME="$PCT/h10" PATH="$PCT/nogit" /bin/bash "$PCT/local.sh" > "$PCT/out" 2>&1 < /dev/null || rc=$?
[ "$rc" = 0 ] && [ "$(git -C "$PCT/h10/$REL" rev-parse HEAD)" = "$(git -C "$PCO" rev-parse HEAD)" ] && ! grep -q 'NOTE' "$PCT/out" || pcfail "PC10 devbox in ~/.local/bin"
# PC11/PC12 the personal repo against selected teams: beta manages a target, so the clone must not
mkteams <<'EOF2'
teams:
  base:  {dir: base}
  alpha: {dir: grp/alpha, requires: [base]}
  beta:  {dir: grp/beta, requires: [alpha]}
EOF2
mkdir -p "$TR/teams/grp/beta/home/dot_config/shell/conf.d"; echo x > "$TR/teams/grp/beta/home/dot_config/shell/conf.d/beta.sh"
PCP="$PCT/pc11-personal"; mkdir -p "$PCP/home/dot_config/shell/conf.d"; echo home > "$PCP/.chezmoiroot"
echo y > "$PCP/home/dot_config/shell/conf.d/beta.sh"; git -C "$PCP" init -q -b main && git -C "$PCP" add -A
git -C "$PCP" -c user.name=lint -c user.email=lint@example.invalid commit -q -m one
for picks in '["beta"]' '[]'; do
  n=pc11-$([ "$picks" = '[]' ] && echo none || echo beta)
  mkdir -p "$PCT/cfg-$n/.config/chezmoi"
  printf '[data]\n    firstname = "Max"\n    lastname = "Muster"\n    email = "max.muster@ariadne.io"\n    personal_repo_url = ""\n    teams = %s\n' "$picks" > "$PCT/cfg-$n/.config/chezmoi/chezmoi.toml"
  HOME="$PCT/cfg-$n" "$CHEZMOI" execute-template --source "$TR/home" < home/run_after_apply-personal.sh.tmpl > "$PCT/$n.sh"
  mkdir -p "$PCT/h-$n/.local/share/orgavision-dev"; cp -R "$PCP" "$PCT/h-$n/$REL"
  rc=0; HOME="$PCT/h-$n" CHEZMOI_EXECUTABLE="$(command -v "$CHEZMOI")" CHEZMOI_SOURCE_DIR="$TR/home" bash "$PCT/$n.sh" > "$PCT/out" 2>&1 < /dev/null || rc=$?
  eval "rc_$([ "$picks" = '[]' ] && echo none || echo beta)=$rc"; cp "$PCT/out" "$PCT/out-$n"
done
[ "$rc_beta" = 1 ] && grep -qF '.config/shell/conf.d/beta.sh (team beta)' "$PCT/out-pc11-beta" || pcfail "PC11 team overlap: rc=$rc_beta $(cat "$PCT/out-pc11-beta")"
! grep -q 'ERROR' "$PCT/out-pc11-none" || pcfail "PC12 unselected team flagged: $(cat "$PCT/out-pc11-none")"
# PC13 a team source chezmoi cannot read: NOTE, no overlap check for it, the personal repo still applies
echo 99.0.0 > "$TR/teams/grp/beta/home/.chezmoiversion"
n=pc13; mkdir -p "$PCT/cfg-$n/.config/chezmoi"
printf '[data]\n    firstname = "Max"\n    lastname = "Muster"\n    email = "max.muster@ariadne.io"\n    personal_repo_url = ""\n    teams = ["beta"]\n' > "$PCT/cfg-$n/.config/chezmoi/chezmoi.toml"
HOME="$PCT/cfg-$n" "$CHEZMOI" execute-template --source "$TR/home" < home/run_after_apply-personal.sh.tmpl > "$PCT/$n.sh"
mkdir -p "$PCT/h-$n/.local/share/orgavision-dev"; cp -R "$PCP" "$PCT/h-$n/$REL"
rc=0; HOME="$PCT/h-$n" CHEZMOI_EXECUTABLE="$(command -v "$CHEZMOI")" CHEZMOI_SOURCE_DIR="$TR/home" bash "$PCT/$n.sh" > "$PCT/out" 2>&1 < /dev/null || rc=$?
[ "$rc" = 0 ] && grep -qxF 'NOTE: team beta: chezmoi managed failed, its files are not checked for overlap' "$PCT/out" \
  && [ -f "$PCT/h-$n/.config/shell/conf.d/beta.sh" ] || pcfail "PC13 broken team stops the personal repo: rc=$rc $(cat "$PCT/out")"
echo "personal clone OK"

echo "== run_after_teams =="
RT="$(mktemp -d "$TRB/rt.XXXXXX")"
rtfail() { echo "FAIL run_after_teams: $*" >&2; exit 1; }
mkteams <<'EOF'
teams:
  base:  {dir: base}
  alpha: {dir: grp/alpha, requires: [base]}
  beta:  {dir: grp/beta, requires: [alpha]}
EOF
mkdir -p "$TR/teams/base/home" "$TR/teams/grp/alpha" "$TR/teams/grp/beta/home"
touch "$TR/teams/base/home/dot_baserc" "$TR/teams/grp/alpha/plugin.json" "$TR/teams/grp/beta/home/dot_betarc"
echo 'brew "jq"' > "$TR/teams/grp/beta/Brewfile"
# rtrender SRC PICKS NAME: render run_after_teams to $RT/NAME.sh
rtrender() {
  printf '[data]\n  teams = %s\n' "$2" > "$RT/$3.toml"
  HOME="$CPT/nohome" "$CHEZMOI" execute-template --source "$1" --config "$RT/$3.toml" < home/run_after_teams.sh.tmpl > "$RT/$3.sh"
  if command -v shellcheck >/dev/null; then shellcheck -S warning "$RT/$3.sh" || rtfail "shellcheck $3"; fi
}
mkdir -p "$RT/mac" "$RT/linux"
printf '#!/bin/sh\necho "chezmoi $*" >> "$RT_LOG"\ncase "$*" in *"/$STUB_FAIL_ID/home"*) exit 1;; esac\n' > "$RT/chezmoi-stub"
printf '#!/bin/sh\necho "brew $*" >> "$RT_LOG"\n' > "$RT/mac/brew"
printf '#!/bin/sh\necho Darwin\n' > "$RT/mac/uname"
printf '#!/bin/sh\necho Linux\n' > "$RT/linux/uname"
chmod +x "$RT/chezmoi-stub" "$RT"/mac/* "$RT"/linux/*
export RT_LOG="$RT/log"
# rtrun SCRIPT OS HOME: exit code on stdout, output in $RT/out and $RT/err
rtrun() { : > "$RT_LOG"; rc=0; HOME="$3" XDG_STATE_HOME= CHEZMOI_EXECUTABLE="$RT/chezmoi-stub" PATH="$RT/$2:$PATH" bash "$RT/$1.sh" > "$RT/out" 2> "$RT/err" || rc=$?; echo "$rc"; }
rtrender "$TR" '["beta"]' r1
RS=.local/state/orgavision-dev
# R1 first run on macOS: base, alpha has no home, beta; one brew bundle
[ "$(rtrun r1 mac "$RT/h1")" = 0 ] || rtfail "R1 exit"
[ "$(grep -c '^chezmoi' "$RT_LOG")" = 2 ] || rtfail "R1 chezmoi call count: $(cat "$RT_LOG")"
[ "$(grep '^chezmoi' "$RT_LOG" | head -1)" = "chezmoi apply --source $TR/teams/base/home --persistent-state $RT/h1/.config/chezmoi/chezmoistate-team-base.boltdb" ] || rtfail "R1 base call: $(cat "$RT_LOG")"
[ "$(grep '^chezmoi' "$RT_LOG" | tail -1)" = "chezmoi apply --source $TR/teams/grp/beta/home --persistent-state $RT/h1/.config/chezmoi/chezmoistate-team-beta.boltdb" ] || rtfail "R1 beta call: $(cat "$RT_LOG")"
[ "$(grep -c '^brew' "$RT_LOG")" = 1 ] && grep -qx "brew bundle install --file $TR/teams/grp/beta/Brewfile" "$RT_LOG" || rtfail "R1 brew: $(cat "$RT_LOG")"
has -x 'Teams: base, alpha, beta' < "$RT/out" || rtfail "R1 Teams line: $(cat "$RT/out")"
# R1b second run: no Teams line, no brew
[ "$(rtrun r1 mac "$RT/h1")" = 0 ] && ! grep -q '^Teams:' "$RT/out" && ! grep -q '^brew' "$RT_LOG" || rtfail "R1b rerun"
# R2 base fails: beta still applied, exit 1, beta hash stored
[ "$(STUB_FAIL_ID=base rtrun r1 mac "$RT/h2")" = 1 ] || rtfail "R2 exit"
grep -q 'teams/grp/beta/home' "$RT_LOG" || rtfail "R2 beta skipped"
has -x 'ERROR: teams failed: base. Fix them, then run chezmoi apply again.' < "$RT/err" || rtfail "R2 ERROR text: $(cat "$RT/err")"
[ -s "$RT/h2/$RS/team-beta-brewfile.sha256" ] || rtfail "R2 beta hash missing"
# R3 unknown pick
rtrender "$TR" '["gone"]' r3
[ "$(rtrun r3 mac "$RT/h3")" = 0 ] && [ ! -s "$RT_LOG" ] || rtfail "R3 exit or calls"
has -x 'NOTE: unknown team gone skipped (not in teams/teams.yaml).' < "$RT/out" || rtfail "R3 NOTE: $(cat "$RT/out")"
# R4 real repo, no picks: silent no-op
rtrender "$PWD" '[]' r4
[ "$(rtrun r4 mac "$RT/h4")" = 0 ] && [ ! -s "$RT_LOG" ] && [ ! -s "$RT/out" ] && [ ! -s "$RT/err" ] || rtfail "R4 not silent"
# R6 the script puts the Devbox and ~/.local/bin dirs on PATH before the team loop
grep -qxF 'export PATH="$HOME/.local/bin:$HOME/.local/share/devbox/global/default/.devbox/nix/profile/default/bin:$PATH"' "$RT/r1.sh" || rtfail "R6 PATH export"
# R5 Linux: chezmoi yes, brew no
[ "$(rtrun r1 linux "$RT/h5")" = 0 ] && grep -q '^chezmoi' "$RT_LOG" && ! grep -q '^brew' "$RT_LOG" || rtfail "R5 linux"
# clone step: stub git logs its args and GIT_TERMINAL_PROMPT, creates the target, fails on "fail" URLs
printf '#!/bin/sh\nfor a; do last="$a"; done\necho "git $* GIT_TERMINAL_PROMPT=$GIT_TERMINAL_PROMPT" >> "$RT_LOG"\ncase "$*" in *fail*) exit 1;; esac\nmkdir -p "$last"\n' > "$RT/mac/git"
cp "$RT/mac/git" "$RT/linux/git"; chmod +x "$RT/mac/git" "$RT/linux/git"
# rthome NAME: test HOME with project.sh
rthome() { mkdir -p "$RT/$1/.local/bin"; install -m 755 home/dot_local/bin/executable_project.sh "$RT/$1/.local/bin/project.sh"; }
printf '%s\n' '# comment' '' 'git@gitlab.com:orgavision/x/a.git' 'https://github.com/modell-aachen/Q.git ~/q/Q' > "$TR/teams/grp/beta/repos"
rthome hc1
[ "$(rtrun r1 mac "$RT/hc1")" = 0 ] || rtfail "C1 exit: $(cat "$RT/err")"
# C1 a line without a target goes through project.sh, a line with a target through git clone
grep -qxF "git clone git@gitlab.com:orgavision/x/a $RT/hc1/dev/x/a/source GIT_TERMINAL_PROMPT=0" "$RT_LOG" \
  && grep -qxF "git clone -- https://github.com/modell-aachen/Q.git $RT/hc1/q/Q GIT_TERMINAL_PROMPT=0" "$RT_LOG" || rtfail "C1 clone calls: $(cat "$RT_LOG")"
[ "$(cat "$RT/hc1/dev/x/a/source/.idea/.name" 2>/dev/null)" = a ] || rtfail "C1 project.sh did not write .idea/.name"
# C2 rerun: hash stored, a repo the user deleted stays deleted
[ -s "$RT/hc1/$RS/team-beta-repos.sha256" ] || rtfail "C1 repos hash missing"
rm -rf "$RT/hc1/q/Q"
[ "$(rtrun r1 mac "$RT/hc1")" = 0 ] && ! grep -q '^git' "$RT_LOG" || rtfail "C2 deleted repo recloned: $(cat "$RT_LOG")"
# C3 existing targets (empty dir, file) are skipped
rthome hc3; mkdir -p "$RT/hc3/dev/x/a/source" "$RT/hc3/q"; : > "$RT/hc3/q/Q"
[ "$(rtrun r1 mac "$RT/hc3")" = 0 ] && ! grep -q '^git' "$RT_LOG" || rtfail "C3 existing target cloned: $(cat "$RT_LOG")"
# C4 failing line: exit 1, no hash, retry clones only the fixed repo
rthome hc4
printf '%s\n' 'git@gitlab.com:orgavision/x/a.git' 'git@gitlab.com:orgavision/x/fail-b.git' > "$TR/teams/grp/beta/repos"
[ "$(rtrun r1 linux "$RT/hc4")" = 1 ] || rtfail "C4 exit"
has -x 'ERROR: teams failed: beta. Fix them, then run chezmoi apply again.' < "$RT/err" && grep -q 'beta.*git@gitlab.com:orgavision/x/fail-b.git' "$RT/err" || rtfail "C4 stderr: $(cat "$RT/err")"
[ ! -e "$RT/hc4/$RS/team-beta-repos.sha256" ] || rtfail "C4 hash stored"
printf '%s\n' 'git@gitlab.com:orgavision/x/a.git' 'git@gitlab.com:orgavision/x/b.git' > "$TR/teams/grp/beta/repos"
[ "$(rtrun r1 linux "$RT/hc4")" = 0 ] && [ "$(grep -c '^git' "$RT_LOG")" = 1 ] && grep -q "orgavision/x/b $RT/hc4/dev/x/b/source" "$RT_LOG" || rtfail "C4 retry: $(cat "$RT_LOG")"
# C5 failing https URL hints at gh auth login
rthome hc5
echo 'https://github.com/modell-aachen/fail.git ~/f' > "$TR/teams/grp/beta/repos"
[ "$(rtrun r1 mac "$RT/hc5")" = 1 ] && grep -q 'gh auth login' "$RT/err" || rtfail "C5 gh hint: $(cat "$RT/err")"
# C6 no target and not a git@gitlab.com:orgavision/ URL: the line and the team fail
rthome hc6
echo 'git@gitlab.com:other/x.git' > "$TR/teams/grp/beta/repos"
[ "$(rtrun r1 mac "$RT/hc6")" = 1 ] && grep -qxF 'beta: no target for git@gitlab.com:other/x.git' "$RT/err" && ! grep -q '^git' "$RT_LOG" || rtfail "C6 no target: $(cat "$RT/err")"
rm "$TR/teams/grp/beta/repos"
echo "run_after_teams OK"

echo "== team ov-nexus =="
NX="$PWD/teams/ov/nexus/home"
nxfail() { echo "FAIL team ov-nexus: $*" >&2; exit 1; }
NXB="$TRB/nx"; mkdir -p "$NXB/bin" "$NXB/badbin"; : > "$NXB/cfg.toml"
# stub op: prints the secret named by the op:// argument, anywhere in "$@"; logs the calls
cat > "$NXB/bin/op" <<'STUB'
#!/bin/bash
echo "op $*" >> "${NX_LOG:-/dev/null}"
case "$*" in
  *op://*/username*) printf '%s' "${NX_USER:-stub-user}" ;;
  *op://*/password*) printf '%s' "${NX_PASS:-stub-pass}" ;;
  *"account list"*) echo '[{"url":"modac.1password.eu","email":"a@b.c","user_uuid":"u","account_uuid":"acc"}]' ;;
  *signin*) echo stub-session ;;
  *"--version"*) echo 2.30.0 ;;
esac
STUB
printf '#!/bin/sh\nexit 1\n' > "$NXB/badbin/op"
chmod +x "$NXB/bin/op" "$NXB/badbin/op"
nxcz() { local h="$1"; shift; PATH="$NXB/bin:$PATH" "$CHEZMOI" --source "$NX" --destination "$h" --config "$NXB/cfg.toml" --cache "$NXB/cache" --persistent-state "$h.state" "$@"; }
SETX="$NX/dot_m2/private_settings.xml.tmpl"
nxcz "$NXB/h0" execute-template < "$NX/dot_m2/private_settings.xml.tmpl" > "$NXB/settings.xml" || nxfail "N1 render"
python3 -c 'import sys,xml.etree.ElementTree as E; E.parse(sys.argv[1])' "$NXB/settings.xml" || nxfail "N1 xml"
for s in '<username>stub-user</username>' '<password>stub-pass</password>' nexus.corp.ariadne.io '!thirdparty'; do
  grep -qF -- "$s" "$NXB/settings.xml" || nxfail "N1 missing $s"
done
# N1b: XML special characters in the password are escaped
NX_PASS='a&b<c' nxcz "$NXB/h0" execute-template < "$NX/dot_m2/private_settings.xml.tmpl" > "$NXB/settings2.xml" || nxfail "N1b render"
grep -qF '<password>a&amp;b&lt;c</password>' "$NXB/settings2.xml" || nxfail "N1b escape"
python3 -c 'import sys,xml.etree.ElementTree as E; E.parse(sys.argv[1])' "$NXB/settings2.xml" || nxfail "N1b xml"
# GNU stat -f prints filesystem info and exits 1, so try -c first
nxmode() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }
# N2: apply gives mode 600 on settings.xml
H="$NXB/h1"; mkdir -p "$H/.gradle"
printf 'jooqLicenseKey=k\nnexusPkgReaderPassword=old\n' > "$H/.gradle/gradle.properties"; chmod 644 "$H/.gradle/gradle.properties"
NX_LOG="$NXB/op.log" nxcz "$H" apply --force >/dev/null || nxfail "N2 apply"
[ "$(nxmode "$H/.m2/settings.xml")" = 600 ] || nxfail "N2 mode"
[ "$(nxmode "$H/.gradle/gradle.properties")" = 600 ] || nxfail "N3 mode"
# N3: keys replaced, each once
[ "$(cat "$H/.gradle/gradle.properties")" = "jooqLicenseKey=k
nexusPkgReaderUsername=stub-user
nexusPkgReaderPassword=stub-pass" ] || nxfail "N3: $(cat "$H/.gradle/gradle.properties")"
# N4: missing file gets the 2 keys
H="$NXB/h2"; mkdir -p "$H"
nxcz "$H" apply --force >/dev/null || nxfail "N4 apply"
[ "$(cat "$H/.gradle/gradle.properties")" = "nexusPkgReaderUsername=stub-user
nexusPkgReaderPassword=stub-pass" ] || nxfail "N4: $(cat "$H/.gradle/gradle.properties")"
[ "$(nxmode "$H/.gradle/gradle.properties")" = 600 ] || nxfail "N4 mode"
# N5: failing op fails the render
if PATH="$NXB/badbin:$PATH" "$CHEZMOI" --source "$NX" --destination "$NXB/h3" --config "$NXB/cfg.toml" --cache "$NXB/cache" execute-template < "$NX/dot_m2/private_settings.xml.tmpl" >/dev/null 2>&1; then nxfail "N5 op failure passed"; fi
# N6: check-teams.sh passes without op on PATH
mkteams <<<'teams:
  base: {dir: base, requires: [ov-nexus]}
  ov-nexus: {dir: ov/nexus, hidden: true}'
mkdir -p "$TR/teams/base/home"
CHEZMOI="$(command -v "$CHEZMOI")" PATH="$(dirname "$(command -v "$CHEZMOI")"):$(dirname "$(command -v python3)"):/usr/bin:/bin:$(dirname "$(command -v shellcheck)")" ./check-teams.sh "$TR" || nxfail "N6 check-teams"
echo "team ov-nexus OK"

echo "== chezmoi-setup =="
CS="$PWD/home/dot_local/bin/executable_chezmoi-setup"
csfail() { echo "FAIL chezmoi-setup: $*" >&2; exit 1; }
unset XDG_STATE_HOME CHEZMOI_SETUP_INTERACTIVE
SH="$CST/home"; SD="$CST/state"; SL="$CST/log"; mkdir -p "$CST/bin" "$CST/plugin"
# Stubs log "name args" to $SL and answer from $SD: <key>.<call>.out/.rc, else <key>.out/.rc.
# Keys: ssh.<host>, else the command name. uname and devbox do not log.
cat > "$CST/stub" <<'STUB'
#!/bin/bash
n=$(basename "$0")
extra=""
[ "$n" = ssh-add ] && extra=" SSH_AUTH_SOCK=${SSH_AUTH_SOCK:-}"
echo "$n$extra $*" >> "$SL"
# K12 hook: gh reports a stored login only while GITHUB_TOKEN is set
[ -n "${STUB_GH_NEEDS_NO_TOKEN:-}" ] && [ "$n $1 $2" = "gh auth status" ] && { [ -n "${GITHUB_TOKEN:-}" ] && exit 0 || exit 1; }
k=$n
case "$n" in
  ssh) for a in "$@"; do case $a in git@*) k=ssh.${a#git@} ;; esac; done ;;
esac
i=$(( $(cat "$SD/c.$k" 2>/dev/null || echo 0) + 1 )); echo "$i" > "$SD/c.$k"
for f in "$k.$i" "$k"; do
  if [ -e "$SD/$f.out" ] || [ -e "$SD/$f.rc" ]; then
    [ -e "$SD/$f.out" ] && cat "$SD/$f.out"
    [ -e "$SD/$f.rc" ] && exit "$(cat "$SD/$f.rc")"
    exit 0
  fi
done
exit 0
STUB
for n in open 1password ssh-add ssh op glab gh; do cp "$CST/stub" "$CST/bin/$n"; chmod +x "$CST/bin/$n"; done
mkdir -p "$CST/linuxop" "$CST/App.app"; cp "$CST/stub" "$CST/linuxop/op-linux"; chmod +x "$CST/linuxop/op-linux"
export CHEZMOI_SETUP_MAC_APP="$CST/App.app"
printf '#!/bin/sh\ncat "$SD/uname" 2>/dev/null || echo Darwin\n' > "$CST/bin/uname"
printf '#!/bin/sh\nexit 0\n' > "$CST/bin/devbox"
chmod +x "$CST/bin/uname" "$CST/bin/devbox"
ln -s "$CS" "$CST/plugin/chezmoi-setup"
GL_OK='Welcome to GitLab, @x!'
GH_OK="Hi x! You've successfully authenticated, but GitHub does not provide shell access."
LINE='v1 modac.1password.eu Employee gitlab.com=SSH-Key Gitlab github.com=SSH-Key Github'
MARKER="$SH/.local/state/orgavision-dev/ssh-access.ok"
# sreset: fresh HOME, empty log, both hosts ok, agent reachable
sreset() {
  rm -rf "$SD" "$SH"; mkdir -p "$SD" "$SH"; : > "$SL"
  echo "$GL_OK" > "$SD/ssh.gitlab.com.out"
  echo "$GH_OK" > "$SD/ssh.github.com.out"; echo 1 > "$SD/ssh.github.com.rc"
}
# sr <stdin text> <cmd...>: stdin from a file (never the terminal), stubs only on PATH
sr() {
  rc=0; printf '%b' "$1" > "$CST/in"; shift
  HOME="$SH" PATH="$CST/bin:/usr/bin:/bin" SL="$SL" SD="$SD" "$@" <"$CST/in" >"$CST/out" 2>"$CST/err" || rc=$?
  echo "$rc"
}
SI="env CHEZMOI_SETUP_INTERACTIVE=1"
# S1 help and usage errors
sreset
[ "$(sr '' "$CS" --help)" = 0 ] && grep -q ssh "$CST/out" || csfail "S1 --help"
[ "$(sr '' "$CS")" = 2 ] || csfail "S1 no subcommand"
[ "$(sr '' "$CS" ssh --bogus)" = 2 ] || csfail "S1 unknown option"
[ ! -s "$SL" ] || csfail "S1 stub called"
# S2 both ok: marker, no op/glab/gh
sreset
[ "$(sr '' "$CS" ssh)" = 0 ] || csfail "S2 exit: $(cat "$CST/err")"
[ "$(cat "$MARKER")" = "$LINE" ] || csfail "S2 marker"
! grep -qE '^(op|glab|gh) ' "$SL" || csfail "S2 called op/glab/gh"
# S3 ssh options
grep -q '^ssh -T -o BatchMode=yes -o ConnectTimeout=10 git@gitlab.com' "$SL" || csfail "S3 ssh options"
# S4 agent socket on Darwin and Linux
grep -q '^ssh-add SSH_AUTH_SOCK=.*Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock ' "$SL" || csfail "S4 darwin socket"
sreset; echo Linux > "$SD/uname"
[ "$(sr '' "$CS" ssh)" = 0 ] || csfail "S4 linux exit"
grep -q '^ssh-add SSH_AUTH_SOCK=.*/\.1password/agent\.sock ' "$SL" || csfail "S4 linux socket"
! grep -q 'Library/Group' "$SL" || csfail "S4 linux has darwin socket"
# S5 offline: exit 1, no marker, no op
sreset; echo 'ssh: Could not resolve hostname gitlab.com' > "$SD/ssh.gitlab.com.out"; echo 255 > "$SD/ssh.gitlab.com.rc"
[ "$(sr '' "$CS" ssh)" = 1 ] && [ ! -e "$MARKER" ] && ! grep -q '^op ' "$SL" || csfail "S5 offline"
grep -q 'Could not resolve' "$CST/err" || csfail "S5 output not shown"
# S6 not approved: wait, retest, no key creation
sreset
printf 'sign_and_send_pubkey: signing failed ... agent refused operation\nPermission denied (publickey).\n' > "$SD/ssh.gitlab.com.1.out"; echo 255 > "$SD/ssh.gitlab.com.1.rc"
echo "$GL_OK" > "$SD/ssh.gitlab.com.2.out"; echo 0 > "$SD/ssh.gitlab.com.2.rc"
rm "$SD/ssh.gitlab.com.out"
[ "$(sr '\n' $SI "$CS" ssh)" = 0 ] && ! grep -q '^op ' "$SL" || csfail "S6 exit: $(cat "$CST/err")"
[ "$(grep -c '^ssh .*git@gitlab.com' "$SL")" = 2 ] || csfail "S6 gitlab tests"
# S7 agent waits: app opened once, then flow continues
sreset; echo 2 > "$SD/ssh-add.1.rc"; echo 1 > "$SD/ssh-add.2.rc"
[ "$(sr '\n' $SI "$CS" ssh)" = 0 ] || csfail "S7 exit: $(cat "$CST/err")"
[ "$(grep -c '^open -a 1Password' "$SL")" = 1 ] || csfail "S7 open count"
# S8 no terminal: exit 1 at once, no open
sreset; echo 2 > "$SD/ssh-add.rc"
[ "$(sr '' "$CS" ssh)" = 1 ] && ! grep -q '^open ' "$SL" && ! grep -q '^ssh ' "$SL" || csfail "S8 no terminal"
# S9 app missing: Darwin and Linux, message names the install script
sreset; echo 2 > "$SD/ssh-add.rc"
[ "$(sr '\n' $SI env "CHEZMOI_SETUP_MAC_APP=$CST/missing.app" "$CS" ssh)" = 1 ] && grep -q 'install-tools' "$CST/err" && ! grep -q '^open ' "$SL" || csfail "S9 darwin"
sreset; echo 2 > "$SD/ssh-add.rc"; echo Linux > "$SD/uname"; mv "$CST/bin/1password" "$CST/1password.off"
rc9="$(sr '\n' $SI "$CS" ssh)"; mv "$CST/1password.off" "$CST/bin/1password"
[ "$rc9" = 1 ] && grep -q 'install-tools' "$CST/err" || csfail "S9 linux"
# S10 --if-needed
sreset; mkdir -p "$(dirname "$MARKER")"; echo "$LINE" > "$MARKER"
[ "$(sr '' "$CS" ssh --if-needed)" = 0 ] && [ ! -s "$SL" ] || csfail "S10 current marker"
echo "v0 old" > "$MARKER"
[ "$(sr '' "$CS" ssh --if-needed)" = 3 ] && [ ! -s "$SL" ] || csfail "S10 stale marker"
rm "$MARKER"
[ "$(sr '' "$CS" ssh --if-needed)" = 3 ] && [ ! -s "$SL" ] || csfail "S10 missing marker"
[ "$(sr '' $SI "$CS" ssh --if-needed)" = 0 ] && [ "$(cat "$MARKER")" = "$LINE" ] || csfail "S10 interactive flow"
# S11 plugin form
sreset
[ "$(sr '' env "PATH=$CST/plugin:$CST/bin:/usr/bin:/bin" "$(command -v "$CHEZMOI")" setup ssh)" = 0 ] && [ "$(cat "$MARKER")" = "$LINE" ] || csfail "S11 plugin: $(cat "$CST/err")"
# K tests: fix_host. op answers per call: 1 account list, 2 item get, then create/read.
PK='ssh-ed25519 AAAATESTBODY key@host'
kdeny() { # kdeny <host> <n>...: tests n are denied
  h=$1; shift
  for n in "$@"; do echo 'Permission denied (publickey).' > "$SD/ssh.$h.$n.out"; echo 255 > "$SD/ssh.$h.$n.rc"; done
}
kok() { # kok <host> <n>: test n succeeds
  if [ "$1" = gitlab.com ]; then echo "$GL_OK" > "$SD/ssh.$1.$2.out"; echo 0 > "$SD/ssh.$1.$2.rc"
  else echo "$GH_OK" > "$SD/ssh.$1.$2.out"; echo 1 > "$SD/ssh.$1.$2.rc"; fi
}
kbase() { # kbase: gitlab denied twice then ok; op list ok
  sreset; rm "$SD/ssh.gitlab.com.out"
  kdeny gitlab.com 1 2; kok gitlab.com 3
  echo 'modac.1password.eu' > "$SD/op.1.out"
}
lnum() { grep -nE "$1" "$SL" | head -1 | cut -d: -f1 || true; }
# K1 gitlab rejected, no item
kbase; echo 1 > "$SD/op.2.rc"; echo "\"x\" isn't an item" > "$SD/op.2.out"; echo "$PK" > "$SD/op.4.out"; echo 1 > "$SD/glab.1.rc"
[ "$(sr '' $SI "$CS" ssh)" = 0 ] || csfail "K1 exit: $(cat "$CST/err")"
a=$(lnum '^op item create --category SSH Key --ssh-generate-key ed25519 --title SSH-Key Gitlab --vault Employee --account modac.1password.eu$')
b=$(lnum '^op read op://Employee/SSH-Key Gitlab/public key --account modac.1password.eu$')
c=$(lnum '^glab auth login --hostname gitlab.com$')
d=$(lnum '^glab ssh-key add /[^ ]+ --title SSH-Key Gitlab$')
e=$(lnum '^op item get SSH-Key Gitlab --vault Employee --account modac.1password.eu')
[ -n "$a" ] && [ -n "$b" ] && [ -n "$c" ] && [ -n "$d" ] && [ "$e" -lt "$c" ] && [ "$c" -lt "$a" ] && [ "$a" -lt "$b" ] && [ "$b" -lt "$d" ] || csfail "K1 order ($e $c $a $b $d)"
[ "$(grep -c '^ssh .*git@gitlab.com' "$SL")" = 3 ] || csfail "K1 gitlab tests"
! grep -q '^gh ' "$SL" && [ "$(cat "$MARKER")" = "$LINE" ] || csfail "K1 gh or marker"
# K2 item exists
kbase; echo "$PK" > "$SD/op.3.out"
[ "$(sr '' $SI "$CS" ssh)" = 0 ] || csfail "K2 exit: $(cat "$CST/err")"
! grep -q '^op item create' "$SL" && grep -q '^glab ssh-key add ' "$SL" || csfail "K2"
# K3 key already listed
kbase; echo "$PK" > "$SD/op.3.out"; echo "ssh-ed25519 AAAATESTBODY other" > "$SD/glab.2.out"
[ "$(sr '' $SI "$CS" ssh)" = 0 ] && ! grep -q '^glab ssh-key add' "$SL" || csfail "K3"
# K4 github rejected (mirror of K1)
sreset; rm "$SD/ssh.github.com.out"; kdeny github.com 1 2; kok github.com 3
echo 'modac.1password.eu' > "$SD/op.1.out"; echo 1 > "$SD/op.2.rc"; echo "\"x\" isn't an item" > "$SD/op.2.out"; echo "$PK" > "$SD/op.4.out"; echo 1 > "$SD/gh.1.rc"
[ "$(sr '' $SI "$CS" ssh)" = 0 ] || csfail "K4 exit: $(cat "$CST/err")"
grep -q '^op item create --category SSH Key --ssh-generate-key ed25519 --title SSH-Key Github --vault Employee --account modac.1password.eu$' "$SL" || csfail "K4 create"
grep -q '^gh auth login --hostname github.com --web --git-protocol ssh --skip-ssh-key --scopes admin:public_key$' "$SL" || csfail "K4 login"
grep -qE '^gh ssh-key add /[^ ]+ --title SSH-Key Github$' "$SL" && ! grep -q '^glab ' "$SL" || csfail "K4 add"
c=$(lnum '^gh auth login '); a=$(lnum '^op item create ')
[ -n "$c" ] && [ -n "$a" ] && [ "$c" -lt "$a" ] || csfail "K4 login before create"
# K5 gh scope
sreset; rm "$SD/ssh.github.com.out"; kdeny github.com 1 2; kok github.com 3
echo 'modac.1password.eu' > "$SD/op.1.out"; echo "$PK" > "$SD/op.3.out"
echo 1 > "$SD/gh.3.rc"; echo "missing required scope admin:public_key" > "$SD/gh.3.out"
[ "$(sr '' $SI "$CS" ssh)" = 0 ] || csfail "K5 exit: $(cat "$CST/err")"
a=$(lnum '^gh ssh-key add '); b=$(lnum '^gh auth refresh --hostname github.com --scopes admin:public_key$')
n=$(grep -c '^gh ssh-key add ' "$SL")
[ "$n" = 2 ] && [ -n "$b" ] && [ "$a" -lt "$b" ] || csfail "K5 refresh/retry"
# K6 op not ready
kbase; echo 'other.1password.eu' > "$SD/op.1.out"; echo 'modac.1password.eu' > "$SD/op.2.out"; echo "$PK" > "$SD/op.4.out"
[ "$(sr '\n' $SI "$CS" ssh)" = 0 ] || csfail "K6 interactive: $(cat "$CST/err")"
kbase; echo 'other.1password.eu' > "$SD/op.1.out"
[ "$(sr '' "$CS" ssh)" = 1 ] && ! grep -q '^op item' "$SL" || csfail "K6 not interactive"
# K7 still rejected after upload
kbase; rm "$SD/ssh.gitlab.com.3.out" "$SD/ssh.gitlab.com.3.rc"; kdeny gitlab.com 3; kok gitlab.com 4
echo "$PK" > "$SD/op.3.out"
[ "$(sr '\n\n' $SI "$CS" ssh)" = 0 ] && [ "$(grep -c '^ssh .*git@gitlab.com' "$SL")" = 4 ] || csfail "K7: $(cat "$CST/err")"
# K8 no private key leaves op
! grep -qE 'private key|--reveal' "$SL" || csfail "K8"
# K9 item get succeeds and the second ssh test is ok (locked 1Password)
sreset; rm "$SD/ssh.gitlab.com.out"; kdeny gitlab.com 1; kok gitlab.com 2
echo 'modac.1password.eu' > "$SD/op.1.out"
[ "$(sr '' $SI "$CS" ssh)" = 0 ] && ! grep -q '^op item create' "$SL" && ! grep -q '^glab ' "$SL" || csfail "K9"
g=$(lnum '^op item get '); t=$(grep -nE '^ssh .*git@gitlab.com' "$SL" | sed -n 2p | cut -d: -f1)
[ -n "$g" ] && [ -n "$t" ] && [ "$g" -lt "$t" ] || csfail "K9 item get before second ssh test"
# K11 item get fails for another reason: no key is created
kbase; echo 1 > "$SD/op.2.rc"; echo "network error" > "$SD/op.2.out"
[ "$(sr '' $SI "$CS" ssh)" = 1 ] && ! grep -q '^op item create' "$SL" && grep -q skipped "$CST/err" || csfail "K11"
# K11b a loose "not found" no longer means "no item": no key is created
kbase; echo 1 > "$SD/op.2.rc"; echo "vault not found" > "$SD/op.2.out"
[ "$(sr '' $SI "$CS" ssh)" = 1 ] && ! grep -q '^op item create' "$SL" && grep -q skipped "$CST/err" || csfail "K11b"
# K12 GITHUB_TOKEN set: gh calls run without it, so the login happens
sreset; rm "$SD/ssh.github.com.out"; kdeny github.com 1 2; kok github.com 3
echo 'modac.1password.eu' > "$SD/op.1.out"; echo "$PK" > "$SD/op.3.out"
[ "$(sr '' env GITHUB_TOKEN=x STUB_GH_NEEDS_NO_TOKEN=1 $SI "$CS" ssh)" = 0 ] && grep -q '^gh auth login ' "$SL" || csfail "K12: $(cat "$CST/err")"
# K10 interactive wait with EOF on stdin
sreset; printf 'agent refused operation\nPermission denied (publickey).\n' > "$SD/ssh.gitlab.com.out"
[ "$(sr '' $SI "$CS" ssh)" = 1 ] && grep -q skipped "$CST/err" && grep -q 'next "chezmoi apply" asks again' "$CST/err" || csfail "K10"
# K10b every wait prompt offers Ctrl-D to skip; none still promises Ctrl-C
grep -qF 'Press Enter to check again, Ctrl-D to skip the SSH setup: ' "$CS" && ! grep -q 'Ctrl-C' "$CS" || csfail "K10b prompt"
# K13a retest after "no item" is unapproved: no key is created
kbase; echo 1 > "$SD/op.2.rc"; echo "\"x\" isn't an item" > "$SD/op.2.out"
rm "$SD/ssh.gitlab.com.2.out" "$SD/ssh.gitlab.com.2.rc"; printf 'agent refused operation\nPermission denied (publickey).\n' > "$SD/ssh.gitlab.com.2.out"; echo 255 > "$SD/ssh.gitlab.com.2.rc"
[ "$(sr '' $SI "$CS" ssh)" = 1 ] && ! grep -q '^op item create' "$SL" || csfail "K13a"
# K13b retest after "no item" is offline: no key is created
kbase; echo 1 > "$SD/op.2.rc"; echo "\"x\" isn't an item" > "$SD/op.2.out"
echo 'ssh: Could not resolve hostname gitlab.com' > "$SD/ssh.gitlab.com.2.out"; echo 255 > "$SD/ssh.gitlab.com.2.rc"
[ "$(sr '\n' $SI "$CS" ssh)" = 1 ] && ! grep -q '^op item create' "$SL" && grep -q 'Could not resolve' "$CST/err" || csfail "K13b"
# K14 Linux uses the op at CHEZMOI_SETUP_LINUX_OP when it exists, else the one on PATH
kbase; echo Linux > "$SD/uname"; echo 'modac.1password.eu' > "$SD/op-linux.1.out"; echo "$PK" > "$SD/op-linux.3.out"
[ "$(sr '' $SI env "CHEZMOI_SETUP_LINUX_OP=$CST/linuxop/op-linux" "$CS" ssh)" = 0 ] && grep -q '^op-linux account list' "$SL" && ! grep -q '^op ' "$SL" || csfail "K14 linux op: $(cat "$CST/err")"
kbase; echo Linux > "$SD/uname"; echo "$PK" > "$SD/op.3.out"
[ "$(sr '' $SI env "CHEZMOI_SETUP_LINUX_OP=$CST/linuxop/missing" "$CS" ssh)" = 0 ] && grep -q '^op account list' "$SL" || csfail "K14 fallback"
kbase; echo "$PK" > "$SD/op.3.out"; echo 'modac.1password.eu' > "$SD/op-linux.1.out"
[ "$(sr '' $SI env "CHEZMOI_SETUP_LINUX_OP=$CST/linuxop/op-linux" "$CS" ssh)" = 0 ] && ! grep -q '^op-linux' "$SL" || csfail "K14 darwin ignores linux op"
# U tests: update. Logging stubs for brew (own dir, to hide it from PATH), devbox, sudo and apt-get.
mkdir -p "$CST/up" "$CST/upbrew"; cp "$CST/stub" "$CST/upbrew/brew"
for n in devbox sudo apt-get; do cp "$CST/stub" "$CST/up/$n"; done
chmod +x "$CST/upbrew/brew" "$CST/up/"*
UPATH="PATH=$CST/upbrew:$CST/up:$CST/bin:/usr/bin:/bin"
# U1 help lists update; unknown option
sreset
[ "$(sr '' "$CS" --help)" = 0 ] && grep -q '^  update' "$CST/out" || csfail "U1 --help"
[ "$(sr '' env "$UPATH" "$CS" update --bogus)" = 2 ] && [ ! -s "$SL" ] || csfail "U1 unknown option"
# U2 Darwin: brew update, brew upgrade, devbox global update
sreset
[ "$(sr '' env "$UPATH" "$CS" update)" = 0 ] && [ "$(cat "$SL")" = "$(printf 'brew update\nbrew upgrade\ndevbox global update')" ] || csfail "U2 darwin: $(cat "$SL")"
# U3 Linux: apt-get through sudo, then devbox; no brew
sreset; echo Linux > "$SD/uname"
[ "$(sr '' env "$UPATH" "$CS" update)" = 0 ] && [ "$(cat "$SL")" = "$(printf 'sudo apt-get update\nsudo apt-get upgrade\ndevbox global update')" ] || csfail "U3 linux: $(cat "$SL")"
# U4 brew not on PATH: the one at CHEZMOI_SETUP_BREW
sreset
[ "$(sr '' env "PATH=$CST/up:$CST/bin:/usr/bin:/bin" "CHEZMOI_SETUP_BREW=$CST/upbrew/brew" "$CS" update)" = 0 ] && [ "$(cat "$SL")" = "$(printf 'brew update\nbrew upgrade\ndevbox global update')" ] || csfail "U4 brew fallback: $(cat "$SL")"
# U5 a failed brew upgrade still runs devbox, then exits 1
sreset; echo 1 > "$SD/brew.2.rc"
[ "$(sr '' env "$UPATH" "$CS" update)" = 1 ] && grep -qx 'devbox global update' "$SL" || csfail "U5 failure: $(cat "$SL")"
# T tests: teams. The chezmoi stub answers "data" from $SD/chezmoi.1.out; jq is the real one.
ln -s "$(command -v jq)" "$CST/bin/jq"; cp "$CST/stub" "$CST/bin/chezmoi"; chmod +x "$CST/bin/chezmoi"
TDATA='{"firstname":"Max","lastname":"Muster","email":"max.muster@ariadne.io","personal_repo_url":"","teams":["alpha"]}'
# T1 help lists teams; unknown option exits 2 without calling chezmoi
sreset
[ "$(sr '' "$CS" --help)" = 0 ] && grep -q '^  teams' "$CST/out" || csfail "T1 --help"
[ "$(sr '' "$CS" teams --bogus)" = 2 ] && [ ! -s "$SL" ] || csfail "T1 unknown option: $(cat "$SL")"
# T2 no terminal: exit 2, no chezmoi call
sreset
[ "$(sr '' "$CS" teams)" = 2 ] && [ ! -s "$SL" ] || csfail "T2 no terminal: $(cat "$SL")"
# T3 terminal: read the data, init with the kept values, apply
sreset; echo "$TDATA" > "$SD/chezmoi.1.out"
[ "$(sr '' $SI "$CS" teams)" = 0 ] || csfail "T3 exit: $(cat "$CST/err")"
T3WANT="$(printf '%s\n' 'chezmoi data --format json' \
  'chezmoi init --prompt --promptString First name=Max --promptString Last name=Muster --promptString Email address=max.muster@ariadne.io --promptString URL of your personal dotfiles repo (leave empty to skip)=' \
  'chezmoi apply')"
[ "$(cat "$SL")" = "$T3WANT" ] || csfail "T3 log: $(cat "$SL")"
# T3b the test hook adds the multichoice answer; a failing init skips apply and sets the exit code
sreset; echo "$TDATA" > "$SD/chezmoi.1.out"
[ "$(sr '' $SI env CHEZMOI_SETUP_TEAMS_ANSWER=a/c "$CS" teams)" = 0 ] && grep -qF -- '--promptMultichoice Teams=a/c' "$SL" || csfail "T3b hook: $(cat "$SL")"
sreset; echo "$TDATA" > "$SD/chezmoi.1.out"; echo 7 > "$SD/chezmoi.2.rc"
[ "$(sr '' $SI "$CS" teams)" = 7 ] && ! grep -q '^chezmoi apply' "$SL" || csfail "T3b failing init: $(cat "$SL")"
# T3c without jq the values would be empty and init would erase them: stop before init
mkdir -p "$CST/nojq"; ln -sf "$CST/bin/chezmoi" "$CST/nojq/chezmoi"
sreset; echo "$TDATA" > "$SD/chezmoi.1.out"
[ "$(sr '' $SI env "PATH=$CST/nojq" "$CS" teams)" = 1 ] && grep -qF 'jq not found. Run chezmoi apply first' "$CST/err" && ! grep -q '^chezmoi init' "$SL" || csfail "T3c no jq: $(cat "$CST/err") $(cat "$SL")"
# T3d no kept name or email in the config (no config yet): stop before init
for k in firstname email; do
  sreset; jq -c --arg k "$k" '.[$k]=""' <<<"$TDATA" > "$SD/chezmoi.1.out"
  [ "$(sr '' $SI "$CS" teams)" = 1 ] && grep -qF "no $k in the chezmoi config" "$CST/err" && ! grep -q '^chezmoi init' "$SL" || csfail "T3d empty $k: $(cat "$CST/err") $(cat "$SL")"
done
# T4 real chezmoi: the same flags keep the four values, a gone id is replaced by the answer
mkteams <<'EOF'
teams:
  base:  {dir: base}
  alpha: {dir: grp/alpha, requires: [base]}
EOF
T4H="$(mktemp -d "$TRB/t4.XXXXXX")"; mkdir -p "$T4H/.config/chezmoi"
cat > "$T4H/.config/chezmoi/chezmoi.toml" <<'EOF'
[data]
    firstname = "Max"
    lastname = "Muster"
    email = "max.muster@ariadne.io"
    personal_repo_url = ""
    teams = ["gone","alpha"]
EOF
HOME="$T4H" "$CHEZMOI" init --source "$TR" --no-tty --prompt \
  --promptString "First name=Max" --promptString "Last name=Muster" --promptString "Email address=max.muster@ariadne.io" \
  --promptString "URL of your personal dotfiles repo (leave empty to skip)=" --promptMultichoice "Teams=base" >"$CST/out" 2>&1 \
  || csfail "T4 init: $(cat "$CST/out")"
for kv in 'firstname = "Max"' 'lastname = "Muster"' 'email = "max.muster@ariadne.io"' 'personal_repo_url = ""' 'teams = ["base"]'; do
  grep -qF "$kv" "$T4H/.config/chezmoi/chezmoi.toml" || csfail "T4 config lacks $kv: $(cat "$T4H/.config/chezmoi/chezmoi.toml")"
done
# S13 Linux install installs the apt 1password-cli next to the desktop app
grep -q 'apt-get install -y 1password 1password-cli' home/run_onchange_install-tools.sh.tmpl || csfail "S13 1password-cli"
# S12 syntax and shellcheck
bash -n "$CS" || csfail "S12 bash -n"
if command -v shellcheck >/dev/null; then shellcheck -S warning "$CS" || csfail "S12 shellcheck"; fi
echo "chezmoi-setup OK"

echo "== team ov-core-backend =="
OVT=teams/ov/core-backend
ovfail() { echo "FAIL team ov-core-backend: $*" >&2; exit 1; }
OVD="$(mktemp -d "$TRB/ov.XXXXXX")"; mkdir -p "$OVD/bin" "$OVD/nobin"
# stub git: "clones" the fixture $OV_FIXTURE as gradle-util.gitlab-ci.yml into the last argument and logs the call
printf '#!/bin/sh\nfor a; do last="$a"; done\necho "git $*" >> "$OV_LOG"\nmkdir -p "$last"\ncp "$OV_FIXTURE" "$last/gradle-util.gitlab-ci.yml"\n' > "$OVD/bin/git"
# stub claude: logs its arguments
printf '#!/bin/sh\necho "claude $*" >> "$OV_LOG"\n' > "$OVD/bin/claude"
chmod +x "$OVD/bin/git" "$OVD/bin/claude"
export OV_LOG="$OVD/log" OV_FIXTURE="$OVD/fixture.yml"
printf 'before:\n  script:\n    - cat > "$D/platform-cohesion.init.gradle.kts" <<'"'KOTLIN'"'\n      // line one\n      plugins {\n        id("x")\n      }\n      KOTLIN\n    - echo after\n' > "$OV_FIXTURE"
# B1 body with 6 spaces removed lands in the new name, the old name goes
mkdir -p "$OVD/h1/.gradle/init.d"; : > "$OVD/h1/.gradle/init.d/platform-cohesion.init.gradle.kts"
: > "$OV_LOG"
out="$(HOME="$OVD/h1" PATH="$OVD/bin:$PATH" sh "$OVT/home/run_onchange_gradle-init.sh" 2>&1)" || ovfail "B1 exit: $out"
[ -z "$out" ] || ovfail "B1 output: $out"
[ "$(cat "$OVD/h1/.gradle/init.d/ov-core-backend.init.gradle.kts")" = "$(printf '// line one\nplugins {\n  id("x")\n}')" ] || ovfail "B1 body: $(cat "$OVD/h1/.gradle/init.d/ov-core-backend.init.gradle.kts")"
[ ! -e "$OVD/h1/.gradle/init.d/platform-cohesion.init.gradle.kts" ] || ovfail "B1 old file stays"
grep -qF 'git@gitlab.com:orgavision/core/ci-templates.git' "$OV_LOG" || ovfail "B1 clone URL: $(cat "$OV_LOG")"
# B2 no marker: exit 1, old file stays
printf 'nothing here\n' > "$OV_FIXTURE"
mkdir -p "$OVD/h2/.gradle/init.d"; : > "$OVD/h2/.gradle/init.d/platform-cohesion.init.gradle.kts"
if HOME="$OVD/h2" PATH="$OVD/bin:$PATH" sh "$OVT/home/run_onchange_gradle-init.sh" >/dev/null 2>&1; then ovfail "B2 exit 0"; fi
[ -e "$OVD/h2/.gradle/init.d/platform-cohesion.init.gradle.kts" ] && [ ! -e "$OVD/h2/.gradle/init.d/ov-core-backend.init.gradle.kts" ] || ovfail "B2 files changed"
# B3 claude plugin: marketplace, install, autoUpdate true, other keys kept
mkdir -p "$OVD/h3/.claude"
printf '{"theme":"dark","extraKnownMarketplaces":{"orgavision":{"source":{"source":"git"}},"other":{"x":1}}}\n' > "$OVD/h3/.claude/settings.json"
: > "$OV_LOG"
out="$(HOME="$OVD/h3" CLAUDE_CONFIG_DIR= PATH="$OVD/bin:$PATH" sh "$OVT/home/run_onchange_claude-plugins.sh" 2>&1)" || ovfail "B3 exit: $out"
[ -z "$out" ] || ovfail "B3 output: $out"
[ "$(cat "$OV_LOG")" = "$(printf 'claude plugin marketplace add git@gitlab.com:orgavision/dev/claude-plugins.git\nclaude plugin install core-be@orgavision')" ] || ovfail "B3 claude calls: $(cat "$OV_LOG")"
[ "$(jq -c . "$OVD/h3/.claude/settings.json")" = '{"theme":"dark","extraKnownMarketplaces":{"orgavision":{"source":{"source":"git"},"autoUpdate":true},"other":{"x":1}}}' ] || ovfail "B3 settings: $(cat "$OVD/h3/.claude/settings.json")"
# B4 no claude: NOTE, exit 0 (PATH has only the tools the script needs, no claude)
mkdir -p "$OVD/h4"
out="$(HOME="$OVD/h4" PATH="$OVD/nobin:/usr/bin:/bin" sh "$OVT/home/run_onchange_claude-plugins.sh" 2>&1)" || ovfail "B4 exit: $out"
case "$out" in "NOTE: claude is not on PATH, skipped the Claude Code plugins. After installing it, run: sh ~/.local/share/chezmoi/teams/ov/core-backend/home/run_onchange_claude-plugins.sh") ;; *) ovfail "B4 NOTE: $out";; esac
# B4b no jq: own NOTE naming jq and the rerun command, exit 0, no claude call
mkdir -p "$OVD/h4b" "$OVD/jqless"; ln -sf "$OVD/bin/claude" "$OVD/jqless/claude"
for c in sh dirname mktemp cat rm; do ln -sf "$(command -v $c)" "$OVD/jqless/$c"; done
: > "$OV_LOG"
out="$(HOME="$OVD/h4b" PATH="$OVD/jqless" sh "$OVT/home/run_onchange_claude-plugins.sh" 2>&1)" || ovfail "B4b exit: $out"
case "$out" in "NOTE: jq is not on PATH, skipped the Claude Code plugins. After installing it, run: sh ~/.local/share/chezmoi/teams/ov/core-backend/home/run_onchange_claude-plugins.sh") ;; *) ovfail "B4b NOTE: $out";; esac
! grep -q claude "$OV_LOG" || ovfail "B4b claude called"
# B6 missing settings.json: NOTE on stderr, exit 0
mkdir -p "$OVD/h6"
out="$(HOME="$OVD/h6" CLAUDE_CONFIG_DIR= PATH="$OVD/bin:$PATH" sh "$OVT/home/run_onchange_claude-plugins.sh" 2>&1 >/dev/null)" || ovfail "B6 exit: $out"
case "$out" in NOTE:*settings.json*) ;; *) ovfail "B6 NOTE: $out";; esac
[ ! -e "$OVD/h6/.claude/settings.json" ] || ovfail "B6 created settings.json"
# B7 settings.json without the orgavision entry: NOTE on stderr, exit 0, file unchanged
mkdir -p "$OVD/h7/.claude"
printf '{"theme":"dark"}\n' > "$OVD/h7/.claude/settings.json"
out="$(HOME="$OVD/h7" CLAUDE_CONFIG_DIR= PATH="$OVD/bin:$PATH" sh "$OVT/home/run_onchange_claude-plugins.sh" 2>&1 >/dev/null)" || ovfail "B7 exit: $out"
case "$out" in NOTE:*orgavision*) ;; *) ovfail "B7 NOTE: $out";; esac
[ "$(cat "$OVD/h7/.claude/settings.json")" = '{"theme":"dark"}' ] || ovfail "B7 file changed"
# B8 a failing marketplace add does not stop the plugin install
mkdir -p "$OVD/bin8" "$OVD/h8/.claude"
printf '#!/bin/sh\necho "claude $*" >> "$OV_LOG"\ncase "$*" in *"marketplace add"*) exit 1;; esac\n' > "$OVD/bin8/claude"; chmod +x "$OVD/bin8/claude"
printf '{"extraKnownMarketplaces":{"orgavision":{}}}\n' > "$OVD/h8/.claude/settings.json"
: > "$OV_LOG"
out="$(HOME="$OVD/h8" CLAUDE_CONFIG_DIR= PATH="$OVD/bin8:$OVD/bin:$PATH" sh "$OVT/home/run_onchange_claude-plugins.sh" 2>&1)" || ovfail "B8 exit: $out"
grep -qxF 'claude plugin install core-be@orgavision' "$OV_LOG" || ovfail "B8 no install: $(cat "$OV_LOG")"
# B5 repos: exactly the 4 core backend repos, and check-teams accepts them
[ "$(grep -v '^#' "$OVT/repos" | grep -v '^$')" = "$(printf 'git@gitlab.com:orgavision/core/backend-team/backend.git\ngit@gitlab.com:orgavision/core/backend-team/auth-proxy.git\ngit@gitlab.com:orgavision/core/backend-team/keycloak.git\ngit@gitlab.com:orgavision/core/operations-team/operations.git')" ] || ovfail "B5 repos: $(cat "$OVT/repos")"
! grep -rq orgavision1 "$OVT" || ovfail "B5 orgavision1 present"
mkteams <<<'teams:
  ov-core-backend: {dir: ov/core-backend}'
CHEZMOI="$CHEZMOI" ./check-teams.sh "$TR" || ovfail "B5 check-teams"
echo "team ov-core-backend OK"

echo "== run_after_00-ssh-access =="
RA="$CST/ra"; mkdir -p "$RA/home/.local/bin"
HOME="$CT_HOME" "$CHEZMOI" execute-template --source "$SRC" < home/run_after_00-ssh-access.sh.tmpl > "$RA/run.sh"
NOTE='NOTE: SSH access to GitLab/GitHub is not set up yet; run "chezmoi setup ssh".'
# ra <stub exit code>: run the rendered script with a stub chezmoi-setup that logs its args
ra() {
  printf '#!/bin/sh\necho "$*" >> "%s/args"\nexit %s\n' "$RA" "$1" > "$RA/home/.local/bin/chezmoi-setup"
  chmod +x "$RA/home/.local/bin/chezmoi-setup"; rm -f "$RA/args"
  rc=0; HOME="$RA/home" bash "$RA/run.sh" >"$RA/out" 2>&1 || rc=$?
}
rafail() { echo "FAIL run_after: $*" >&2; exit 1; }
ra 0; [ "$rc" = 0 ] && [ ! -s "$RA/out" ] || rafail "R1 marker current"
ra 3; [ "$rc" = 0 ] && grep -qF "$NOTE" "$RA/out" || rafail "R2 not interactive"
ra 1; [ "$rc" = 0 ] && grep -qF "$NOTE" "$RA/out" || rafail "R3 setup fails"
[ "$(cat "$RA/args")" = "ssh --if-needed" ] || rafail "R4 args: $(cat "$RA/args")"
echo "run_after OK"

echo "== gh and github.com host keys =="
jq -e '.packages | index("gh@latest")' devbox/plugin.json >/dev/null
HK="$(ssh-keygen -l -f home/private_dot_ssh/known_hosts_company)"
for fp in 'SHA256:+DiY3wvvV6TuJJhbpZisF/zLDA0zPMSvHdkr4UvCOqU' 'SHA256:p2QAMXNIC1TJYWeIOttrVc98/R1BUFWu3/LiyKgUfQM' 'SHA256:uNiVztksCsDhcc0u9e8BujQXVUpKZIDTMczCvj3tD2s'; do
  grep -F "$fp" <<<"$HK" | has 'github.com' || { echo "FAIL H1: no github.com key $fp" >&2; exit 1; }
done

echo "== teams: CI checks =="
./check-teams.sh "$PWD" 2>"$TRB/k1.err" || { echo "FAIL teams K1: real repo: $(cat "$TRB/k1.err")" >&2; exit 1; }
[ ! -s "$TRB/k1.err" ] || { echo "FAIL teams K1: stderr not empty: $(cat "$TRB/k1.err")" >&2; exit 1; }
MAP='teams:
  base:  {dir: base}
  alpha: {dir: grp/alpha, requires: [base]}'
# kt MESSAGE SETUP [MAP]: build a fixture, run SETUP in $TR, expect exit 1 and the MESSAGE line on stderr
kt() {
  mkteams <<<"${3:-$MAP}"
  mkdir -p "$TR/teams/base/home" "$TR/teams/grp/alpha/home"
  ( cd "$TR" && eval "$2" )
  if CHEZMOI="$CHEZMOI" ./check-teams.sh "$TR" 2>"$TRB/kt.err"; then echo "FAIL teams: exit 0, wanted '$1'" >&2; exit 1; fi
  grep -qxF "FAIL teams: $1" "$TRB/kt.err" || { echo "FAIL teams: missing '$1' in: $(cat "$TRB/kt.err")" >&2; exit 1; }
}
kt_ok() {
  mkteams <<<"${2:-$MAP}"
  mkdir -p "$TR/teams/base/home" "$TR/teams/grp/alpha/home"
  ( cd "$TR" && eval "$1" )
  CHEZMOI="$CHEZMOI" ./check-teams.sh "$TR" || { echo "FAIL teams: unexpected failure for $1" >&2; exit 1; }
}
kt 'base: dir teams/base does not exist' 'rm -r teams/base'
kt 'alpha: requires unknown team nope' ':' 'teams:
  alpha: {dir: grp/alpha, requires: [nope]}'
kt 'Bad_Id: id must match ^[a-z0-9-]+$' ':' 'teams:
  Bad_Id: {dir: base}'
kt '.m2/settings.xml is managed by teams/base and teams/grp/alpha' \
  'mkdir -p teams/base/home/dot_m2 teams/grp/alpha/home/dot_m2; touch teams/base/home/dot_m2/settings.xml teams/grp/alpha/home/dot_m2/settings.xml
   printf "%s\n" "{{ if ne .chezmoi.os \"darwin\" }}" ".m2" "{{ end }}" > teams/base/home/.chezmoiignore'
kt '.gitconfig is managed by home and teams/grp/alpha' 'touch teams/grp/alpha/home/dot_gitconfig'
for d in dot_config/shell/conf.d:.config/shell/conf.d:alpha.sh dot_config/fish/conf.d:.config/fish/conf.d:alpha.fish private_dot_ssh/config.d:.ssh/config.d:alpha dot_gradle/init.d:.gradle/init.d:alpha.init.gradle.kts; do
  IFS=: read -r sd td want <<<"$d"
  kt "alpha: $td/other.sh must be named $want" "mkdir -p teams/grp/alpha/home/$sd; touch teams/grp/alpha/home/$sd/other.sh"
done
kt 'alpha: .config/shell/conf.d/alpha2.sh must be named alpha.sh' 'mkdir -p teams/grp/alpha/home/dot_config/shell/conf.d; touch teams/grp/alpha/home/dot_config/shell/conf.d/alpha2.sh'
kt '.x is mapped by two sources in teams/grp/alpha' 'touch teams/grp/alpha/home/dot_x teams/grp/alpha/home/private_dot_x'
kt 'Bad Id: id must match ^[a-z0-9-]+$' ':' 'teams:
  "Bad Id": {dir: base}'
kt 'alpha: dir must be a relative path inside teams/' ':' 'teams:
  alpha: {dir: ../..}'
kt 'alpha: dir must be a relative path inside teams/' ':' 'teams:
  alpha: {dir: /tmp}'
# a CHEZMOI that fails on target-path gives a FAIL line, not a silent exit
printf '#!/bin/sh\n[ "$1" = target-path ] && { echo boom >&2; exit 3; }\nexec %s "$@"\n' "$(command -v "$CHEZMOI")" > "$TRB/czfail"; chmod +x "$TRB/czfail"
mkteams <<<"$MAP"; mkdir -p "$TR/teams/base/home"
if CHEZMOI="$TRB/czfail" ./check-teams.sh "$TR" 2>"$TRB/kt.err"; then echo "FAIL teams: target-path failure passed" >&2; exit 1; fi
grep -q '^FAIL teams: home: chezmoi target-path failed' "$TRB/kt.err" || { echo "FAIL teams: no FAIL line on target-path error: $(cat "$TRB/kt.err")" >&2; exit 1; }
kt_ok 'mkdir -p teams/grp/alpha/home/dot_config/shell/conf.d; echo "echo ok" > teams/grp/alpha/home/dot_config/shell/conf.d/alpha.sh'
kt 'alpha: .zshrc has a drop-in alternative' 'touch teams/grp/alpha/home/dot_zshrc'
if command -v shellcheck >/dev/null; then
  kt 'alpha: .config/shell/conf.d/alpha.sh: shellcheck failed' \
    'mkdir -p teams/grp/alpha/home/dot_config/shell/conf.d; echo "[ \"\$HOME\" == x ] && echo y" > teams/grp/alpha/home/dot_config/shell/conf.d/alpha.sh'
fi
kt 'alpha: .config/shell/conf.d/alpha.sh: bash -n failed' \
  'mkdir -p teams/grp/alpha/home/dot_config/shell/conf.d; echo "if then" > teams/grp/alpha/home/dot_config/shell/conf.d/alpha.sh'
kt 'alpha: plugin.json needs name and packages' 'echo "{\"name\":\"alpha\"}" > teams/grp/alpha/plugin.json'
kt_ok 'echo "{\"name\":\"x\",\"packages\":{\"k3d@latest\":{\"platforms\":[\"x86_64-linux\",\"aarch64-linux\"]}}}" > teams/grp/alpha/plugin.json'
kt 'alpha: plugin.json needs name and packages' 'echo "{\"name\":\"x\",\"packages\":\"k3d\"}" > teams/grp/alpha/plugin.json'
kt 'alpha: plugin.json may hold only name and packages' 'echo "{\"name\":\"x\",\"version\":\"0.0.1\",\"packages\":[]}" > teams/grp/alpha/plugin.json'
kt 'devbox: plugin.json needs name and packages' 'echo "{" > devbox/plugin.json'
# repos files: line grammar "<url> [<target>]"
kt 'alpha: repos line 1: bad URL http://x/y' 'echo http://x/y > teams/grp/alpha/repos'
kt 'alpha: repos line 1: target must start with ~/' 'echo "git@gitlab.com:orgavision/a.git /tmp/x" > teams/grp/alpha/repos'
kt 'alpha: repos line 1: target must start with ~/' 'echo "git@gitlab.com:orgavision/a.git ~/a/../b" > teams/grp/alpha/repos'
kt 'alpha: repos line 2: duplicate URL git@gitlab.com:orgavision/a.git' 'printf "%s\n" git@gitlab.com:orgavision/a.git git@gitlab.com:orgavision/a.git > teams/grp/alpha/repos'
kt 'alpha: repos line 1: too many fields' 'echo "git@gitlab.com:orgavision/a.git ~/a b" > teams/grp/alpha/repos'
kt 'alpha: repos line 2: a line without a target needs a git@gitlab.com:orgavision/ URL' 'printf "%s\n" git@gitlab.com:orgavision/a.git git@github.com:modell-aachen/x.git > teams/grp/alpha/repos'
kt 'alpha: repos line 1: a path segment starts with a dot' 'echo git@gitlab.com:orgavision/x/.hidden.git > teams/grp/alpha/repos'
kt 'alpha: repos line 1: the path after git@gitlab.com:orgavision/ is empty or has an empty segment' 'echo git@gitlab.com:orgavision/.git > teams/grp/alpha/repos'
kt 'alpha: repos line 1: the path after git@gitlab.com:orgavision/ is empty or has an empty segment' 'echo git@gitlab.com:orgavision//x > teams/grp/alpha/repos'
kt_ok 'printf "%s\n" "# comment" "" git@gitlab.com:orgavision/a.git "https://github.com/modell-aachen/QwikiContrib.git ~/qwiki-repos/QwikiContrib" > teams/grp/alpha/repos'
kt 'devbox: plugin.json needs name and packages' 'rm devbox/plugin.json'
# F4 mapping types: a scalar requires fails CI instead of passing silently
kt 'teams.yaml: alpha: requires must be a list of strings' ':' 'teams:
  base: {dir: base}
  alpha: {dir: grp/alpha, requires: base}'
kt 'teams.yaml: alpha: dir must be a string' ':' 'teams:
  alpha: {dir: [x]}'
kt 'teams.yaml: alpha must be a mapping' ':' 'teams:
  alpha: base'
kt 'teams.yaml: teams must be a mapping' ':' 'teams: [base]'
# hidden: type, and a hidden team needs a visible team above it
kt 'teams.yaml: alpha: hidden must be true or false' ':' 'teams:
  alpha: {dir: grp/alpha, hidden: "yes"}'
kt 'alpha: hidden team is required by no visible team' ':' 'teams:
  base: {dir: base}
  alpha: {dir: grp/alpha, hidden: true}'
kt_ok 'mkdir -p teams/grp/x/home' 'teams:
  base: {dir: base, requires: [alpha]}
  alpha: {dir: grp/alpha, requires: [x]}
  x: {dir: grp/x, hidden: true}'
# a hidden orphan next to a visible team that has requires on another hidden team
kt 'alpha: hidden team is required by no visible team' 'mkdir -p teams/grp/x/home' 'teams:
  base: {dir: base, requires: [x]}
  x: {dir: grp/x, hidden: true}
  alpha: {dir: grp/alpha, hidden: true}'
# F5 a team source must not delete files outside its own targets
EXD='teams/grp/alpha/home'
kt "alpha: $EXD/dot_config/fish/exact_conf.d: exact_, remove_ and .chezmoiremove are not allowed in team sources" \
  "mkdir -p $EXD/dot_config/fish/exact_conf.d; touch $EXD/dot_config/fish/exact_conf.d/alpha.fish"
kt "alpha: $EXD/remove_dot_zshrc: exact_, remove_ and .chezmoiremove are not allowed in team sources" "touch $EXD/remove_dot_zshrc"
kt "alpha: $EXD/.chezmoiremove: exact_, remove_ and .chezmoiremove are not allowed in team sources" "echo .zshrc > $EXD/.chezmoiremove"
kt "alpha: $EXD/dot_config/.chezmoiremove: exact_, remove_ and .chezmoiremove are not allowed in team sources" "mkdir -p $EXD/dot_config; echo x > $EXD/dot_config/.chezmoiremove"
EXTMSG='.chezmoiexternal and .chezmoiroot are not allowed in team sources'
kt "alpha: $EXD/.chezmoiroot: $EXTMSG" "echo sub > $EXD/.chezmoiroot"
kt "alpha: $EXD/.chezmoiexternal.toml: $EXTMSG" "echo > $EXD/.chezmoiexternal.toml"
kt "alpha: $EXD/dot_config/.chezmoiexternal.toml.tmpl: $EXTMSG" "mkdir -p $EXD/dot_config; echo > $EXD/dot_config/.chezmoiexternal.toml.tmpl"
kt "alpha: $EXD/.chezmoiexternals: $EXTMSG" "mkdir -p $EXD/.chezmoiexternals; echo > $EXD/.chezmoiexternals/x.toml"
kt_ok "mkdir -p $EXD/dot_config/dot_exact_x; touch $EXD/dot_config/dot_exact_x/f"
# F6 ~/.ssh from a team needs private_
kt "alpha: $EXD/dot_ssh: ~/.ssh needs private_dot_ssh" "mkdir -p $EXD/dot_ssh/config.d; touch $EXD/dot_ssh/config.d/alpha"
# F9 the shared Claude settings file is not a team target
kt 'alpha: .claude/settings.json has a drop-in alternative' "mkdir -p $EXD/dot_claude; touch $EXD/dot_claude/settings.json"
# F2 a team source that chezmoi cannot read fails CI (chezmoi managed), target-path alone passes it
mkteams <<<"$MAP"; mkdir -p "$TR/teams/base/home" "$TR/teams/grp/alpha/home"; echo 99.0.0 > "$TR/teams/grp/alpha/home/.chezmoiversion"
if CHEZMOI="$CHEZMOI" ./check-teams.sh "$TR" 2>"$TRB/kt.err"; then echo "FAIL teams: broken team source passed" >&2; exit 1; fi
grep -q '^FAIL teams: alpha: chezmoi managed failed: ' "$TRB/kt.err" || { echo "FAIL teams: no 'chezmoi managed failed' line: $(cat "$TRB/kt.err")" >&2; exit 1; }
shellcheck check-teams.sh

echo "== team repos files =="
# R1: each team lists exactly the repos of the content table in the design
trepos() { grep -vE '^[[:space:]]*(#|$)' "teams/$1/repos" | tr '\n' ' '; }
G=git@gitlab.com:orgavision
want_repos() { # DIR PATH...
  d=$1; shift; w=""; for r in "$@"; do w="$w$G/$r.git "; done
  [ "$(trepos "$d")" = "$w" ] || { echo "FAIL repos: teams/$d/repos is '$(trepos "$d")', wanted '$w'" >&2; exit 1; }
}
want_repos ov/devstack dev/dev-stack
want_repos ov/core-frontend core/backend-team/backend core/frontend-team/frontend shared/frontend/components shared/frontend/app-icons
want_repos im/backend issue-management/backend issue-management/rest-api-definition issue-management/backend-team/orgavision-rest-api-definition issue-management/e2e-tests
want_repos im/frontend issue-management/frontend shared/frontend/components issue-management/e2e-tests issue-management/rest-api-definition shared/frontend/app-icons
[ "$(trepos ariadne/devstack)" = "git@github.com:modell-aachen/QwikiContrib.git ~/qwiki-repos/QwikiContrib " ] || { echo "FAIL repos: ariadne/devstack must clone QwikiContrib to ~/qwiki-repos/QwikiContrib" >&2; exit 1; }
for d in ov/devstack ov/core-frontend im/backend im/frontend ariadne/devstack; do
  [ -f "teams/$d/README.md" ] || { echo "FAIL repos: teams/$d/README.md missing" >&2; exit 1; }
done
! grep -rqi orgavision1 teams/ || { echo "FAIL repos: teams/ mentions orgavision1" >&2; exit 1; }
# R2: the ariadne-devstack plugin lists the cluster tools, k3d on Linux only
jq -e '.packages as $p | ["kubectl@latest","kubernetes-helm@latest","kubie@latest","sops@latest","yq-go@latest"] | all(. as $k | $p | has($k)) and ($p | has("k3d@latest")) and ($p["k3d@latest"].platforms == ["x86_64-linux","aarch64-linux"])' teams/ariadne/devstack/plugin.json >/dev/null || { echo "FAIL repos: ariadne/devstack plugin.json lacks the cluster tools" >&2; exit 1; }
# R3: REPOS_DIRECTORY drop-ins default to ~/qwiki-repos and keep a personal value
grep -q 'REPOS_DIRECTORY' teams/ariadne/devstack/home/dot_config/shell/conf.d/ariadne-devstack.sh && grep -q 'REPOS_DIRECTORY' teams/ariadne/devstack/home/dot_config/fish/conf.d/ariadne-devstack.fish || { echo "FAIL repos: REPOS_DIRECTORY drop-ins missing" >&2; exit 1; }

echo "== docs =="
docfail() { echo "FAIL docs: $*" >&2; exit 1; }
! grep -rnE '^[[:space:]]*#.*docs/customizing\.md' home/ || docfail "home/ comments still reference docs/customizing.md"
! grep -n 'customizing.md#' docs/migration.md || docfail "migration.md links into customizing.md sections"
grep -q 'docs/contributing.md' README.md && grep -q 'docs/customizing.md' README.md || docfail "README lacks a doc link"
for s in 'devbox/plugin.json' 'home/dot_config/homebrew/Brewfile' './lint.sh' 'snap'; do
  grep -qF "$s" docs/contributing.md || docfail "contributing.md lacks $s"
done
grep -qF '`project.sh <path>`' docs/migration.md && grep -qF '~/.local/bin/project.sh' docs/migration.md && grep -qF '~/.zshenv' docs/migration.md || docfail "migration.md lacks project.sh or PATH details"
! grep -qF 'pulling an already-cloned repo' docs/migration.md || docfail "migration.md still says project.sh does not pull"
! grep -rnE 'clone-target|orgavision-git|clone` shim|clone target shim' README.md docs teams plugins home --exclude=.chezmoiremove || docfail "a file still names the git clone shim"
awk '/^```/{n++; next} n==1' docs/customizing.md | has '^chezmoi personal init ' || docfail "customizing.md must start with chezmoi personal init"
! grep -nE 'home/\.chezmoidata|lint\.sh|snap |run_onchange_install-tools|dot_config/homebrew/Brewfile' docs/customizing.md || docfail "customizing.md has company-repo content"
for s in '## Create your personal repo' '## Layout' '## Use cases' '## Apply your changes' 'sequenceDiagram' 'chezmoistate-personal.boltdb' 'personal-tools.sha256' 'git remote set-url'; do
  grep -qF "$s" docs/customizing.md || docfail "customizing.md lacks $s"
done
# Team rules: M1 teams/CLAUDE.md imports the README, M2 the README names the rules, M3 README names the team setup
[ "$(cat teams/CLAUDE.md 2>/dev/null)" = "@README.md" ] || docfail "M1: teams/CLAUDE.md must be exactly @README.md"
for s in 'teams/teams.yaml' 'requires' 'chezmoi setup teams' 'check-teams.sh' '~/.config/shell/conf.d/<id>.sh' '~/.config/fish/conf.d/<id>.fish' '~/.ssh/config.d/<id>' '~/.gradle/init.d/<id>.init.gradle.kts' 'POSIX'; do
  grep -qF -- "$s" teams/README.md || docfail "M2: teams/README.md lacks $s"
done
grep -qE 'silent|no output' teams/README.md || docfail "M2: teams/README.md lacks silent or no output"
grep -qF 'project.sh <path>' teams/README.md || docfail "M2: teams/README.md lacks the project.sh rule for lines without a target"
grep -qiE 'removes only .*Devbox packages' teams/README.md || docfail "M2: teams/README.md lacks the deselection rule"
grep -qF "sh emulation" teams/README.md && ! grep -qF "without sh emulation" teams/README.md || docfail "M2: teams/README.md must say the zsh loader sources snippets in sh emulation"
grep -qF 'chezmoi setup teams' README.md || docfail "M3: README.md lacks chezmoi setup teams"
grep -qF 'checkbox picker' README.md && grep -qF 'Enter' README.md && grep -qF 'teams/README.md' README.md || docfail "M3: README.md lacks the team picker line"
! grep -rqF 'separated by `/`' README.md docs teams || docfail "M3: a doc still says answer with ids separated by /"
# F7 setup teams runs the apply itself and reads the mapping from the checkout; F1/F10/F5/F9 rules are documented
grep -qF 'runs `chezmoi apply` itself' teams/README.md || docfail "M4: teams/README.md says setup teams does not apply"
grep -qF 'merged and `chezmoi update` ran' teams/README.md || docfail "M4: teams/README.md lacks the update-before-pick rule"
grep -qF 'Required teams are applied first' teams/README.md || docfail "M5: teams/README.md lacks the requires order"
grep -qF 'exact_' teams/README.md && grep -qF '.chezmoiremove' teams/README.md || docfail "M6: teams/README.md lacks the exact_, remove_ rule"
grep -qF '.chezmoiexternal' teams/README.md && grep -qF '.chezmoiroot' teams/README.md || docfail "M6: teams/README.md lacks the external and root rule"
grep -qF '.claude/settings.json' teams/README.md || docfail "M6: teams/README.md lacks the forbidden settings.json"
for f in README.md docs/*.md; do
  for l in $(grep -oE '\]\([^)#:]+\.md' "$f" | sed 's/^](//'); do
    [ -f "$(dirname "$f")/$l" ] || docfail "$f links to missing $l"
  done
done
for f in docs/customizing.md docs/contributing.md docs/chezmoi-tutorial.md; do
  grep -qF '](https://www.chezmoi.io/)' "$f" || docfail "$f lacks a link to the chezmoi documentation"
done
# README: setup steps only, links at the end
for s in '^## Setup' 'get.chezmoi.io)" -- -b ~/.local/bin init --apply' 'personal_repo_url' 'chezmoi apply' 'chezmoi update' 'chezmoi setup ssh' '^## Further reading'; do
  grep -q -- "$s" README.md || docfail "README lacks $s"
done
for d in docs/chezmoi-tutorial.md docs/customizing.md docs/contributing.md docs/migration.md; do
  sed -n '/^## Further reading/,$p' README.md | has -F "$d" || docfail "README Further reading lacks $d"
done
for h in '^## Layout' '^## Customizing' '^## Personal repo' '^## Migrating'; do
  ! grep -q "$h" README.md || docfail "README still has a section matching $h"
done
grep -q '^## Repo layout' docs/contributing.md || docfail "contributing.md lacks the repo layout"
! grep -n '@orgavision' README.md docs/*.md | grep -vF 'orgavision-migration@orgavision-dev' || docfail "docs still name the company @orgavision (use Ariadne)"
! grep -q 'Add your public SSH key' README.md || docfail "README still has the manual key upload"
grep -qF 'chezmoi-setup' docs/contributing.md && grep -qF 'run_after_00-ssh-access' docs/contributing.md || docfail "contributing.md lacks the ssh setup files"
sed -n '/^##### 1\. Switch SSH/,/^##### 2\./p' docs/migration.md | has -F 'chezmoi setup ssh' || docfail "migration.md section 1 lacks chezmoi setup ssh"
# Manual steps sit under one heading; the guided commands point to them
grep -q '^## Manual migration$' docs/migration.md || docfail "migration.md lacks ## Manual migration"
grep -q '^### Part 1: Migrate a laptop' docs/migration.md && grep -q '^### Part 2: Convert' docs/migration.md || docfail "migration.md Part 1 and Part 2 are not under Manual migration"
GUIDED="$(sed -n '/^## Guided migration with Claude/,/^## Manual migration/p' docs/migration.md)"
grep -F '/orgavision-migration:machine' <<<"$GUIDED" | has -F '(#part-1-migrate-a-laptop-that-ran-the-old-setup)' || docfail "guided machine item lacks the link to Part 1"
grep -F '/orgavision-migration:repo' <<<"$GUIDED" | has -F '(#part-2-convert-a-projects-orgavisiondev-script-to-devbox)' || docfail "guided repo item lacks the link to Part 2"
! grep -nE 'chezmoiexternal|clone-personal|stops before cloning|tests SSH access' README.md docs/*.md || docfail "docs still describe the run_before clone gate"
grep -qF 'run_after_apply-personal.sh.tmpl' docs/contributing.md || docfail "contributing.md lacks the prompted-data example"
sed -n '/^sequenceDiagram/,/^```/p' docs/customizing.md | has -F 'run_after_00-ssh-access' || docfail "customizing.md diagram lacks the SSH step"
sed -n '/^sequenceDiagram/,/^```/p' docs/customizing.md | has -E '^ *A->>K: .*clone' || docfail "customizing.md diagram: the clone must start at run_after_apply-personal"
# Tutorial: updates, files changed by other tools, where personal settings go
for s in '## Stay up to date' 'chezmoi update' 'chezmoi setup update' 'chezmoi git pull -- --ff-only' '## Files changed by other tools' 'chezmoi status' 'chezmoi diff' 'chezmoi apply --force' 'chezmoistate-personal.boltdb' '~/.config/git/config' '~/.ssh/config.d/' 'flowchart' 'customizing.md' 'contributing.md'; do
  grep -qF -- "$s" docs/chezmoi-tutorial.md || docfail "chezmoi-tutorial.md lacks $s"
done
! grep -nE "$DASHES" docs/chezmoi-tutorial.md || docfail "chezmoi-tutorial.md has an em or en dash"
# SSH agent: the 1Password settings that decide how often approval prompts appear
for s in 'Ask approval for each new' 'Remember key approval' 'Until 1Password quits' 'For a set amount of time' \
  'Display key names when authorizing connections' 'Approve for all applications' 'Lock after the device is idle for' 'sequenceDiagram'; do
  grep -qF -- "$s" docs/ssh-agent.md || docfail "ssh-agent.md lacks $s"
done
! grep -nE "$DASHES" docs/ssh-agent.md || docfail "ssh-agent.md has an em or en dash"
# Option: key files in ~/.ssh. The export must name the account, vault and titles chezmoi-setup uses.
SETUP=home/dot_local/bin/executable_chezmoi-setup
setupval() { sed -n "s/^$1=\"\(.*\)\"\$/\1/p" "$SETUP"; }
KEYOPT="$(sed -n '/^## Option: key files in ~\/\.ssh$/,/^## /p' docs/ssh-agent.md)"
[ -n "$KEYOPT" ] || docfail "ssh-agent.md lacks ## Option: key files in ~/.ssh"
for t in "$(setupval TITLE_GITLAB)" "$(setupval TITLE_GITHUB)"; do
  [ -n "$t" ] && grep -qF "op://$(setupval VAULT)/$t/private key?ssh-format=openssh" <<<"$KEYOPT" || docfail "ssh-agent.md key option lacks the export of $t"
done
[ "$(grep -cF -- "--account $(setupval ACCOUNT)" <<<"$KEYOPT")" -eq 2 ] || docfail "ssh-agent.md key option: both exports need --account $(setupval ACCOUNT)"
[ "$(grep -cE '^ +IdentityAgent none$' <<<"$KEYOPT")" -eq 2 ] || docfail "ssh-agent.md key option needs IdentityAgent none for gitlab.com and github.com"
grep -qF '~/.ssh/config.d/' <<<"$KEYOPT" || docfail "ssh-agent.md key option lacks ~/.ssh/config.d/"
sed -n '/^7\. Follow the SSH setup/,/^8\. /p' README.md | has -F '](docs/ssh-agent.md)' || docfail "README step 7 lacks the ssh-agent.md link"
sed -n '/^## Further reading/,$p' README.md | has -F 'docs/ssh-agent.md' || docfail "README Further reading lacks docs/ssh-agent.md"
sed -n '/^##### 1\. Switch SSH/,/^##### 2\./p' docs/migration.md | has -F '](ssh-agent.md)' || docfail "migration.md section 1 lacks the ssh-agent.md link"
# T8 the migration docs point at the teams
for t in ov-devstack:ov/devstack ov-nexus:ov/nexus ariadne-devstack:ariadne/devstack ov-core-backend:ov/core-backend ov-core-frontend:ov/core-frontend im-backend:im/backend im-frontend:im/frontend; do
  grep -qF "\`${t%%:*}\`" docs/migration.md || docfail "migration.md lacks team ${t%%:*}"
  if [ -f "teams/${t#*:}/repos" ]; then grep -qF "teams/${t#*:}/repos" docs/migration.md || docfail "migration.md lacks teams/${t#*:}/repos"
  else ! grep -qF "teams/${t#*:}/repos" docs/migration.md || docfail "migration.md names teams/${t#*:}/repos, which does not exist"; fi
done
grep -qF 'chezmoi setup teams' docs/migration.md || docfail "migration.md lacks chezmoi setup teams"
! grep -qF 'is not managed yet; leave it in place' docs/migration.md || docfail "migration.md still says settings.xml is not managed"
MSK=plugins/orgavision-migration/skills/machine
! grep -qE 'settings\.xml.*stay, not managed yet' $MSK/SKILL.md || docfail "SKILL.md still says settings.xml is not managed"
sed -n '/^## Step 8/,$p' $MSK/SKILL.md | has -F 'chezmoi setup teams' || docfail "SKILL.md step 8 lacks chezmoi setup teams"
for t in ov-core-backend ov-core-frontend im-backend im-frontend; do
  sed -n '/^## Step 8/,$p' $MSK/SKILL.md | has -F "\`$t\`" || docfail "SKILL.md step 8 lacks $t"
done
! grep -qF "<path>.git\` in the final report. Other lines" $MSK/inventory.md || docfail "inventory.md still turns every project.sh line into a clone line"
grep -F '.m2/settings.xml' $MSK/inventory.md | has -F 'ov-nexus' || docfail "inventory.md settings.xml row lacks ov-nexus"
echo "docs OK"

echo "== migration plugin =="
mpfail() { echo "FAIL migration plugin: $*" >&2; exit 1; }
MPD=plugins/orgavision-migration
jq -e '.name == "orgavision-dev" and .owner.name == "Ariadne" and (.plugins | length) == 1' .claude-plugin/marketplace.json >/dev/null || mpfail "marketplace name, owner or entry count"
jq -e '.name == "orgavision-migration" and .version == "0.1.0" and .author.name == "Ariadne" and (.description | length) > 0' "$MPD/.claude-plugin/plugin.json" >/dev/null || mpfail "plugin.json fields"
[ "$(jq -r '.plugins[0].name' .claude-plugin/marketplace.json)" = orgavision-migration ] || mpfail "entry name differs from plugin.json"
[ "$(jq -r '.plugins[0].source' .claude-plugin/marketplace.json)" = "./$MPD" ] && [ -d "$MPD" ] || mpfail "entry source"
if command -v claude >/dev/null 2>&1; then
  claude plugin validate --strict . >/dev/null 2>&1 || mpfail "claude plugin validate --strict ."
  claude plugin validate --strict "$MPD" >/dev/null 2>&1 || mpfail "claude plugin validate --strict $MPD"
else
  echo "skip: claude not on PATH, plugin validate not run"
fi
! grep -rnE "$DASHES" .claude-plugin "$MPD" || mpfail "em or en dash in plugin files"
MS="$MPD/skills/machine"
for f in SKILL.md inventory.md pitfalls.md; do [ -s "$MS/$f" ] || mpfail "machine: $f missing"; done
for s in 'name: machine' 'disable-model-invocation: true' 'argument-hint: "[old-folder] [--branch <name>]"' '$ARGUMENTS' '~/.orgavision.dev' \
  '${CLAUDE_SKILL_DIR}/inventory.md' '${CLAUDE_SKILL_DIR}/pitfalls.md' 'modac.1password.eu' 'Employee' \
  'remote get-url origin' 'chezmoi personal init' \
  '## Step 1: Inventory' '## Step 2: Backup' '## Step 3: 1Password' '## Step 4: Personal repo' \
  '## Step 5: Switch' '## Step 6: Verify' '## Step 7: Clean up' '## Step 8: Final report' '## Re-entry'; do
  grep -qF -- "$s" "$MS/SKILL.md" || mpfail "machine SKILL.md lacks $s"
done
# M1 shared rules R1 to R3, verbatim, each on its own line
for r in 'Print every command that changes something in one code block, then stop. The user runs it. Never run it yourself.' \
  'Never read a secret file: private SSH keys, .ovpn files, .env and local.env files, token files. Name it instead.' \
  'End with the final report: every inventory item with its target, its status and the reason.'; do
  grep -qxF -- "$r" "$MS/SKILL.md" || mpfail "machine SKILL.md lacks rule line: $r"
done
# M2 allowed-tools is exactly the pre-approved read-only list: one line, nothing added
[ "$(grep '^allowed-tools:' "$MS/SKILL.md")" = 'allowed-tools: Bash(ls:*), Bash(readlink:*), Bash(stat:*), Bash(git status:*), Bash(git log:*), Bash(git config --get:*), Bash(git remote get-url:*), Bash(chezmoi diff:*), Bash(chezmoi status:*), Bash(chezmoi managed:*), Bash(ssh-keygen -lf:*), Bash(ssh-add -l:*), Bash(op account list:*), Bash(op item list:*), Bash(op document list:*), Bash(devbox search:*)' ] || mpfail "machine allowed-tools differs from the pre-approved list"
# M3 every chezmoi-managed file is listed in inventory.md
MANAGED_SECTION="$(awk '/^## Files the company setup manages/{f=1;next} /^## /{f=0} f' "$MS/inventory.md")"
HOME="$CT_HOME" "$CHEZMOI" managed --include files --source "$SRC" --persistent-state "$CT_HOME/mp.boltdb" | while IFS= read -r t; do
  grep -qF "~/$t" <<<"$MANAGED_SECTION" || mpfail "inventory.md does not list ~/$t"
done
# M4 inventory kinds
for s in 'id_*' '.ovpn' '.orgavision.dev.config' 'Brewfile.personal' 'core.hooksPath' '.bartib' 'dot_config/git/config' 'private_dot_ssh/private_config.d/'; do
  grep -qF -- "$s" "$MS/inventory.md" || mpfail "inventory.md lacks $s"
done
# M5 pitfalls
for s in 'fisher remove' 'BARTIB_FILE' '-newermt' 'agent' '# BEGIN: .orgavision.dev-path' 'chezmoi diff' 'trailing slash'; do
  grep -qF -- "$s" "$MS/pitfalls.md" || mpfail "pitfalls.md lacks $s"
done
# M6 symlinked old folder: resolve before the backup
sed -n '/^## Step 1: Inventory/,/^## Step 3/p' "$MS/SKILL.md" | has -F 'readlink' || mpfail "machine steps 1-2 do not resolve the symlink"
# M7 re-entry: every step names its done-check
[ "$(sed -n '/^## Re-entry/,/^## /p' "$MS/SKILL.md" | grep -cE '^[0-9]+\. ')" -ge 7 ] || mpfail "machine re-entry lacks per-step checks"
# M8 unknown items get the four alternatives
grep -E 'anything else' "$MS/inventory.md" | grep -F 'personal repo' | grep -F '1Password' | grep -F 'OneDrive' | has -F 'drop' || mpfail "inventory.md: unknown items lack the four alternatives"
# M9 clean-up removes only CHECKOUT, and only after a check for local work, in the skill and in the manual guide
! grep -rnE 'rm -rf "?(~|\$HOME)/dev/dev/orgavision\.dev([^/]|$)' "$MS" docs/migration.md || mpfail "machine skill or migration.md deletes the parent of CHECKOUT"
for s in 'git -C CHECKOUT status --short --ignored' 'git -C CHECKOUT log --branches --not --remotes' 'git -C CHECKOUT worktree list' 'keep it as a working copy'; do
  grep -qF -- "$s" "$MS/SKILL.md" || mpfail "machine SKILL.md lacks $s"
done
for s in 'git -C ~/dev/dev/orgavision.dev/source status --short --ignored' 'git -C ~/dev/dev/orgavision.dev/source log --branches --not --remotes'; do
  grep -qF -- "$s" docs/migration.md || mpfail "migration.md lacks $s"
done
! grep -nE 'get\.chezmoi\.io\)" -- init' "$MS/SKILL.md" docs/migration.md || mpfail "chezmoi installer without -b ~/.local/bin installs into ./bin"
# M10 secret values inside non-secret files stay out of the chat and PERSONAL; unknown files count as secret
for s in 'Show only the variable name, store the value in 1Password and write an `op read` reference into PERSONAL.' 'through MASK' \
  'An unknown file counts as a secret file until the user says otherwise.' 'Read every file through MASK before it goes into PERSONAL.'; do
  grep -qF -- "$s" "$MS/SKILL.md" || mpfail "machine SKILL.md lacks $s"
done
# M13 a quoted ~ does not expand: values are $HOME paths
! grep -rnF '"~/' "$MPD/skills" || mpfail "a skill file puts ~ inside double quotes"
! grep -nE '^\| (ONEDRIVE|CHECKOUT|PERSONAL|BACKUP) \|.*~/' "$MS/SKILL.md" || mpfail "machine Values table uses ~ in place of \$HOME"
grep -qF 'Inside quotes, write `$HOME`, never `~`.' "$MS/SKILL.md" || mpfail "machine SKILL.md lacks the \$HOME rule"
# M14 no recursive rm on ~/.ssh: it follows the symlink into OLD
! grep -rnE 'rm -[a-z]*r[a-z]* "?(~|\$HOME)/\.ssh' "$MS" || mpfail "machine skill files hold a recursive rm on ~/.ssh"
# M15 the OneDrive folder stays while another machine of the user still uses it
sed -n '/^## Step 7: Clean up/,/^## Step 8/p' "$MS/SKILL.md" | has -F 'another machine' || mpfail "machine step 7 does not ask about other machines"
grep -E '^7\. Clean up:' "$MS/SKILL.md" | has -F 'keeps REAL' || mpfail "machine re-entry check 7 does not accept a kept REAL"
# M16 old aliases are removed; the chezmoi-personal hint to apply is ignored; the BEGIN block sed names existing files only
for s in "'/^alias <name>=/d'" 'Run: chezmoi apply' 'macOS `sed` stops at a missing file'; do
  grep -qF -- "$s" "$MS/SKILL.md" || mpfail "machine SKILL.md lacks $s"
done
# M11 printed blocks use heredocs, which fish cannot run
grep -qF 'never in fish' "$MS/SKILL.md" || mpfail "machine SKILL.md does not keep the blocks out of fish"
# M12 optional --branch reaches the clone and chezmoi init; the time tracking copy never overwrites
for s in 'git clone --depth 1 --branch BRANCH COMPANY_URL' 'init --branch BRANCH COMPANY_URL' 'cp -an "REAL/.bartib"'; do
  grep -qF -- "$s" "$MS/SKILL.md" || mpfail "machine SKILL.md lacks $s"
done
RS="$MPD/skills/repo"
for f in SKILL.md mapping.md; do [ -s "$RS/$f" ] || mpfail "repo: $f missing"; done
for s in 'name: repo' 'disable-model-invocation: true' '${CLAUDE_SKILL_DIR}/mapping.md' 'devbox.json' '.envrc' \
  '## Step 1: Find the script' '## Step 2: Map each block' '## Step 3: Find packages' '## Step 4: Write devbox.json' \
  '## Step 5: Check' '## Step 6: Clean up' '## Step 7: Final report' '## Re-entry'; do
  grep -qF -- "$s" "$RS/SKILL.md" || mpfail "repo SKILL.md lacks $s"
done
# R1 shared rules R1 to R3, verbatim, each on its own line
for r in 'Print every command that changes something in one code block, then stop. The user runs it. Never run it yourself.' \
  'Never read a secret file: private SSH keys, .ovpn files, .env and local.env files, token files. Name it instead.' \
  'End with the final report: every inventory item with its target, its status and the reason.'; do
  grep -qxF -- "$r" "$RS/SKILL.md" || mpfail "repo SKILL.md lacks rule line: $r"
done
# R2 allowed-tools is exactly the pre-approved read-only list: one line, nothing added
[ "$(grep '^allowed-tools:' "$RS/SKILL.md")" = 'allowed-tools: Bash(ls:*), Bash(readlink:*), Bash(stat:*), Bash(git status:*), Bash(git log:*), Bash(git config --get:*), Bash(git remote get-url:*), Bash(devbox search:*)' ] || mpfail "repo allowed-tools differs from the pre-approved list"
# R3 every row of "What maps to what" in docs/migration.md is in mapping.md; a renamed heading finds 0 rows
MAPROWS="$(awk '/^#### What maps to what/{f=1;next} /^#### /{f=0} f && /^\| / && !/^\| Old/' docs/migration.md | cut -d'|' -f2 | sed 's/^ //; s/ $//')"
[ "$(grep -c . <<<"$MAPROWS")" -ge 6 ] || mpfail "docs/migration.md: What maps to what has fewer than 6 rows"
while IFS= read -r cell; do
  grep -qF "| $cell |" "$RS/mapping.md" || mpfail "mapping.md lacks the row: $cell"
done <<<"$MAPROWS"
# R4 constructs from the real scripts
for s in 'installLatestJdk' 'brew install' '.git/hooks/pre-commit' 'op read' 'addAlias' 'isMac' 'REPO_DIR' 'DATA_DIR' 'TOOLS_DIR' 'DEV_USER_EMAIL' 'sudo' 'DEVBOX_PROJECT_ROOT' 'devbox generate direnv'; do
  grep -qF -- "$s" "$RS/mapping.md" || mpfail "mapping.md lacks $s"
done
# R5 the repo skill writes only devbox.json and .envrc, after the user agrees
sed -n '/^## Step 4: Write devbox.json/,/^## Step 5/p' "$RS/SKILL.md" | has -iF 'full content' || mpfail "repo step 4 does not show the full content first"
# R6 re-entry
[ "$(sed -n '/^## Re-entry/,/^## /p' "$RS/SKILL.md" | grep -cE '^[0-9]+\. ')" -ge 6 ] || mpfail "repo re-entry lacks per-step checks"
# R7 no script, old hooks only
sed -n '/^## Step 1: Find the script/,/^## Step 2/p' "$RS/SKILL.md" | has -F 'run-repo-script.sh' || mpfail "repo step 1 does not check the old hooks"
# R8 secrets never in devbox.json
grep -F 'op read' "$RS/mapping.md" | has -F 'git-ignored' || mpfail "mapping.md: op read row lacks the git-ignored file"
grep -qF 'Secret values never go into devbox.json.' "$RS/SKILL.md" || mpfail "repo SKILL.md lacks the secret rule"
# R9 the secrets file is ignored and untracked after the .gitignore change; the append starts on a new line
grep -E '^5\. Check:' "$RS/SKILL.md" | grep -F 'check-ignore -q' | has -F 'ls-files' || mpfail "repo re-entry check 5 does not verify the secrets file is ignored and untracked"
sed -n '/^## Step 5: Check/,/^## Step 6/p' "$RS/SKILL.md" | grep -F 'reports back' | grep -F 'check-ignore -q' | has -F 'ls-files' || mpfail "repo step 5 report-back check does not verify the secrets file is ignored and untracked"
! grep -rnF "printf '%s\n'" "$RS" || mpfail "repo .gitignore append lacks the leading newline"
# R10 check-ignore -v exits 0 on a negation rule such as !.npmrc; only the exit code of -q means ignored
! grep -rnF 'check-ignore -v' "$RS" || mpfail "repo skill uses check-ignore -v"
# R11 an existing .envrc is never read or written: the user appends the direnv line
grep -F '>> .envrc' "$RS/SKILL.md" | has -F 'devbox generate direnv --print-envrc' || mpfail "repo skill lacks the .envrc append for the user"
# R12 a migrated repo pulled with old hooks still gets the secrets file and direnv allow
sed -n '/^## Step 1: Find the script/,/^## Step 2/p' "$RS/SKILL.md" | grep -F 'devbox run secrets' | has -F 'direnv allow' || mpfail "repo step 1 path 2 lacks devbox run secrets and direnv allow"
# R13 the sed backup of a hook goes too, or re-entry check 6 finds the runner line in it
grep -qF 'rm -f "HOOKS/<hook>.bak"' "$RS/SKILL.md" || mpfail "repo skill leaves HOOKS/<hook>.bak"
# R15 MASK hides op:// references; step 2 lists them with a grep that prints the references only
OPCMD="$(sed -n '/^## Step 2: Map each block/,/^## Step 3/p' "$RS/SKILL.md" | sed -n 's/^ *\(grep -noE \)/\1/p' | head -n1)"
[ -n "$OPCMD" ] || mpfail "repo step 2 lacks the op:// grep"
OPOUT="$(printf '%s\n' 'export GITLAB_NPM_TOKEN=s3cr3tV' 'pnpm config set //h/:_auth "$(op read op://Entwicklung/nexus-user-pkg-reader/npm-auth-ident)"' \
  'value=$(op read "op://$VAULT/Nexus npm/$name" --account x)' "T=\$(op read 'op://Employee/Unleash/token'); K=s3cr3tV" | sh -c "${OPCMD/ SCRIPT/}")"
! grep -nF 's3cr3tV' <<<"$OPOUT" || mpfail "repo op:// grep shows a secret value"
for o in '2:op://Entwicklung/nexus-user-pkg-reader/npm-auth-ident' '3:"op://$VAULT/Nexus npm/$name"' "4:'op://Employee/Unleash/token'"; do
  grep -qxF -- "$o" <<<"$OPOUT" || mpfail "repo op:// grep misses $o"
done
# M17 and R14 MASK hides each secret form the final review found and keeps a harmless line
for f in "$MS/SKILL.md" "$RS/SKILL.md"; do
  MASKCMD="$(awk '/^MASK replaces/{f=1} f && /^sed -E /{print; exit}' "$f")"
  [ -n "$MASKCMD" ] || mpfail "$f lacks the MASK command"
  MASKED="$(printf '%s\n' 'Authorization: Bearer s3cr3tV' 'apikey = s3cr3tV' 'ApiToken=s3cr3tV' 'url = https://user:s3cr3tV@example.com/x.git' \
    '  "private_key": "s3cr3tV",' 'export GITLAB_NPM_TOKEN=s3cr3tV' '//nexus/:_auth=s3cr3tV' 'x glpat-s3cr3tV' 'Host gitlab.com' | sh -c "$MASKCMD")"
  ! grep -nF 's3cr3tV' <<<"$MASKED" || mpfail "$f: MASK shows a secret value"
  grep -qxF 'Host gitlab.com' <<<"$MASKED" || mpfail "$f: MASK hides a harmless line"
done
for s in '## Guided migration with Claude' '/plugin marketplace add modell-aachen/dev-setup' \
  '/plugin install orgavision-migration@orgavision-dev' '/orgavision-migration:machine' '/orgavision-migration:repo'; do
  grep -qF -- "$s" docs/migration.md || mpfail "migration.md lacks $s"
done
sed -n '/^## Further reading/,$p' README.md | grep -F 'docs/migration.md' | has -F '/orgavision-migration:' || mpfail "README Further reading does not name the migration commands"
sed -n '/^## Further reading/,$p' README.md | has -F 'It covers switching' || mpfail "README Further reading item 4 lacks its full second sentence"
echo "migration plugin OK"

echo "== CI workflow =="
WF=.github/workflows/lint.yml
cifail() { echo "FAIL: CI workflow: $1" >&2; exit 1; }
[ ! -e .gitlab-ci.yml ] || cifail "W1 .gitlab-ci.yml still exists"
[ -f "$WF" ] || cifail "W2 $WF missing"
WFY="$("$CHEZMOI" execute-template "{{ include \"$PWD/$WF\" | fromYaml | toJson }}")" || cifail "W2 $WF does not parse"
jq -e '.on | has("push") and has("pull_request")' <<<"$WFY" >/dev/null || cifail "W2 on.push or on.pull_request missing"
jq -e '[.jobs[].steps[].run // empty] | any(test("CHEZMOI=.*\\./lint\\.sh"))' <<<"$WFY" >/dev/null || cifail "W2 no step runs ./lint.sh with CHEZMOI="
jq -e '[.jobs[].steps[].run // empty] | any(test("apt-get install.* zsh( .*)? fish|apt-get install.* fish( .*)? zsh"))' <<<"$WFY" >/dev/null || cifail "W3 workflow does not install zsh and fish"
jq -e '[.jobs[].steps[].run // empty] | any(contains("--proto '"'"'=https'"'"' -fsLS https://get.chezmoi.io") and test("-- -t v2\\.74\\.2"))' <<<"$WFY" >/dev/null || cifail "W4 chezmoi install is not https-only and pinned to v2.74.2"
jq -e '.permissions == {"contents":"read"}' <<<"$WFY" >/dev/null || cifail "W5 permissions are not contents: read"
jq -e '[.jobs[].steps[] | select((.uses // "") | startswith("actions/checkout@"))] | length > 0 and all(.with["persist-credentials"] == false)' <<<"$WFY" >/dev/null || cifail "W6 checkout lacks persist-credentials: false"
echo "CI workflow OK"

echo "== company repo URL =="
! grep -rnF '<COMPANY-REPO-URL>' README.md docs/*.md || { echo "FAIL: placeholder <COMPANY-REPO-URL> left" >&2; exit 1; }
grep -qF 'init --apply https://github.com/modell-aachen/dev-setup.git' README.md || { echo "FAIL: README bootstrap lacks the GitHub URL" >&2; exit 1; }

echo "LINT OK"
