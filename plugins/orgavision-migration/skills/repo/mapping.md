# Old script constructs to Devbox

One row per construct. The first 6 rows repeat the table "What maps to what" in `docs/migration.md` of the company repo. The rows below them cover the constructs found in the real `.orgavision.dev` scripts. Use the default unless the user picks an alternative. GITDIR, HOOKS and REPO are the values from `SKILL.md`.

| Old construct | Default | Alternatives |
|---|---|---|
| Tool installs (`installLatestJdk`, `brew install …`) | entries in `packages`, names from `devbox search` | see the rows `installLatestJdk` and `brew install` |
| Setup that must run before you can work | `shell.init_hook`. It runs on every `devbox shell`, `devbox run` and direnv activation, so each line must be fast and safe to repeat (`mkdir -p`, a check whether a file exists). | a `shell.scripts` entry `setup` that the user runs once with `devbox run setup` |
| A named task you invoke on demand | a `shell.scripts` entry, run with `devbox run <name>` | none |
| `REPO_DIR` / the project directory | `$DEVBOX_PROJECT_ROOT`, the folder that holds `devbox.json` | none |
| Auto-run via `post-checkout` / `post-merge` hooks | direnv: `.envrc` with the content that `devbox generate direnv` writes, then `direnv allow` once. Step 6 removes the old hooks. | none: the user runs `devbox shell` by hand |
| `run-repo-script.sh --force` | enter the environment again: `devbox shell`, or `cd` into REPO with direnv | none |
| `installLatestJdk <n>`, `sdk install java <version>` | `packages`: the Temurin package for major version `<n>` from `devbox search temurin`, for example `temurin-bin-21` | none |
| `brew install <x>` | `packages`, name from `devbox search <x>` | a `shell.scripts` entry that runs `brew install <x>`, reported as not portable because it works on macOS only |
| `.git/hooks/pre-commit` written by the script, and other hooks it writes or sources | `init_hook` writes the same hook into HOOKS only when the file is missing, with the path from `git -C "$DEVBOX_PROJECT_ROOT" rev-parse --path-format=absolute --git-common-dir` | a committed hook folder plus `git config core.hooksPath <folder>` in `init_hook`. git then ignores every hook in HOOKS. |
| secrets via `op read` (Nexus npm auth, Unleash tokens, pnpm auth) | a `shell.scripts` entry `secrets` that writes the values into a git-ignored file with `op read` or `op inject`. The user runs `devbox run secrets` once per machine and after each rotation. `devbox.json` holds only the `op://` references. | `init_hook` with `op read` on each activation: slower, and 1Password asks on every activation |
| a token the script expects in the user's environment, for example `$GITLAB_NPM_TOKEN` | stays in the user's shell, set from 1Password by the personal repo (`/orgavision-migration:machine`) | the `secrets` script writes it into the git-ignored file |
| `op signin` | drop: `op read` signs in through the 1Password app | none |
| `addAlias <name> "<cmd>"`, alias files the script sources | one `shell.scripts` entry per alias, run with `devbox run <name>` | a personal shell alias in the personal repo |
| `isMac`, `isLinux` | `uname` checks in `init_hook`, for example `if [ "$(uname)" = Darwin ]; then ...; fi` | none |
| `PROJECT_DIR`, `DATA_DIR`, `TOOLS_DIR` | `env` entries relative to `$DEVBOX_PROJECT_ROOT/..`: `"PROJECT_DIR": "$DEVBOX_PROJECT_ROOT/.."`, `"DATA_DIR": "$DEVBOX_PROJECT_ROOT/../data"`, `"TOOLS_DIR": "$DEVBOX_PROJECT_ROOT/../tools"` | none |
| `DEV_USER_EMAIL`, `DEV_USER_FIRSTNAME`, `DEV_USER_LASTNAME` | `git config --get user.email` and `git config --get user.name`, in the line that needs them | none |
| `prependToPath <block> <path>`, `addToProfile <block> <line>` | `env` entry `"PATH": "<path>:$PATH"`. Other profile lines go to `init_hook`. | a line in a shell rc file in the personal repo |
| files the script generates, for example `compose.yaml` or `local.env` with placeholders | `init_hook` writes the file only when it is missing | commit the file when it holds no secret and no machine-specific path |
| `sudo` steps | listed in the final report as a one-time manual step, with the command | none |
| `openUrl <url>`, `copyToClipboard <text>` | listed in the final report as a manual step | a `shell.scripts` entry that runs `open <url>` |
| anything else | ask: `init_hook`, a `shell.scripts` entry, a one-time manual step in the final report, or drop | none |

Secret values never go into `devbox.json`. The file the `secrets` script writes must be untracked (`git ls-files <file>` prints nothing) and ignored (`git check-ignore -q <file>` exits with 0). Otherwise the Step 5 block adds it to `.gitignore` before the first `devbox run secrets`. A tracked file needs another name, because `.gitignore` has no effect on tracked files. The `op://` references keep the vault and item the old script used.
