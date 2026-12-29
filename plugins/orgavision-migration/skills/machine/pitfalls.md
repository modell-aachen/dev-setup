# Pitfalls

Seen during a real switch on macOS on 2026-12-07. Each entry names its step, what goes wrong and the safe form. OLD, REAL and SOCK are the values from `SKILL.md`.

1. Step 5. `~/.ssh` is a symlink into OLD. With `-r` and a trailing slash, `rm` follows the link and deletes the keys in REAL. Safe: `rm ~/.ssh`, no `-r`, no trailing slash. Then `mkdir -m 700 ~/.ssh` and `cp -p "REAL/.ssh/known_hosts" ~/.ssh/known_hosts`. The same holds for every symlink into OLD.
2. Step 5. Fisher plugins loaded from OLD: `fisher remove` after `chezmoi apply` deletes the same-named files that chezmoi just wrote. Safe: `fish -c 'fisher remove <plugin>'` before `chezmoi apply`.
3. Step 5. The fish universal variable `BARTIB_FILE` points into OLD and shadows the new value from the personal shell config. Safe: `fish -c 'set -Ue BARTIB_FILE'`. The same holds for every universal variable into OLD.
4. Step 2. `cp -a` skips the 1Password socket in the `agent` folder and may report it. A plain `diff -rq` then shows a difference. Safe: `diff -rq -x agent "REAL" ~/orgavision.dev-backup`. Also, `cp -a OLD` copies the symlink, not the folder. Copy REAL.
5. Step 7, before anything is deleted. Files change after the backup, for example time tracking data. Safe: `find "REAL" -newermt "<time in ~/orgavision.dev-backup.time>" -type f -not -path '*/agent/*'`, then bring each hit to its target.
6. Step 5. The first `chezmoi apply` overwrites managed files without asking. Safe: `chezmoi init` without `--apply`, then `chezmoi diff`, then `chezmoi apply`.
7. Step 5. The `# BEGIN: .orgavision.dev-path` blocks in `~/.profile` and `~/.zprofile` put the old `stuff/` folder and `~/.orgavision.dev/bin` on PATH. Safe: `sed -i.bak '/^# BEGIN: \.orgavision\.dev-path$/,/^# END: \.orgavision\.dev-path$/d'` with only the files that hold the block. macOS `sed` stops at a missing file and leaves the files after it unchanged. Step 7 removes the `.bak` files.
8. Step 5 and every block with `sudo`. `sudo` and Touch ID prompts, for example during `chezmoi apply`, need the user's own terminal. Safe: the user runs every block in a separate terminal window.
9. Step 5. A `personal_repo_url` with `~` fails, because git does not expand `~`. Safe: the absolute path with the home folder written out.
10. Step 6. The shell that ran `chezmoi apply` keeps the old PATH. Safe: open a new terminal window before `devbox global list` and the other checks.
11. Step 5. After `rm ~/.ssh`, `chezmoi init` over SSH finds no key file. Safe: `SSH_AUTH_SOCK=SOCK` in front of the init command. macOS: `"$HOME/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock"`. Linux: `"$HOME/.1password/agent.sock"`.
