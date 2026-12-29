# Managed by the orgavision.dev company repo (chezmoi). Personal fish config
# belongs in your personal repo's config.fish; this conf.d drop-in only wires
# up PATH so the base setup works without a personal repo.

# Homebrew (macOS).
test -x /opt/homebrew/bin/brew; and /opt/homebrew/bin/brew shellenv fish | source

# Devbox global tools for every fish, IDEs and scripts included. The
# interactive block below adds the rest of `devbox global shellenv`.
fish_add_path -g $HOME/.local/share/devbox/global/default/.devbox/nix/profile/default/bin

# ~/.local/bin — where chezmoi, devbox and your own scripts live.
# -g keeps it session-scoped (no lingering universal fish_user_paths state).
test -d $HOME/.local/bin; and fish_add_path -g $HOME/.local/bin

# Devbox global tools (interactive only). `devbox global shellenv` emits
# POSIX/bash syntax and has no native fish format, so we let bash evaluate it
# and import only the resulting PATH into fish — robust to whatever devbox
# emits (functions, exports, ...), unlike parsing the output in fish. One
# fish_add_path --move call keeps bash's order; a call per entry reverses it.
if status is-interactive; and command -q devbox
    fish_add_path -g --move (bash -c 'eval "$(devbox global shellenv)" >/dev/null 2>&1; printf %s "$PATH"' | string split ':')
end
