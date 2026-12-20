# Interactive shell settings for new users (RezzOS-Workbench).
case $- in
    *i*) ;;
      *) return;;
esac

export TERM="${TERM:-linux}"
export INPUTRC=/etc/inputrc
export HISTFILE="$HOME/.bash_history"
export HISTSIZE=10000
export HISTFILESIZE=10000
export HISTCONTROL=ignoreboth:erasedups
export COLORTERM=truecolor

shopt -s histappend checkwinsize 2>/dev/null || true
PROMPT_COMMAND="history -a 2>/dev/null${PROMPT_COMMAND:+; $PROMPT_COMMAND}"

# Colours, LS_COLORS, aliases and the two-line coloured prompt.
[ -r /etc/rezzos-shell.sh ] && . /etc/rezzos-shell.sh
[ -f "$HOME/.bashrc.local" ] && . "$HOME/.bashrc.local"
