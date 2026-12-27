# Programs a person installs for themselves (~/.local/bin, XDG user folders): found in every terminal and by every
# application. Read by login shells and by greetd before the desktop (greetd(5), source_profile). Last in the list: a
# personal file never takes the place of a system program. Guard 223.
case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) PATH="$PATH:$HOME/.local/bin"; export PATH ;; esac
