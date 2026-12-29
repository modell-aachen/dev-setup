# Managed by the orgavision.dev company repo (chezmoi). git clone target shim:
# redirects `git clone <url>` into ~/dev when you don't pass a destination.
# Interactive only.
if status is-interactive
    function git
        if test (count $argv) -ge 1; and test "$argv[1]" = clone
            set -l __t ($HOME/.local/bin/orgavision-clone-target $argv 2>/dev/null)
            if test -n "$__t"
                command git $argv $__t
                return
            end
        end
        command git $argv
    end
end
