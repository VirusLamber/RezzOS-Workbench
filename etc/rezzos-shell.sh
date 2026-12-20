
LS_COLORS='di=01;34:ln=01;36:so=01;35:pi=33:ex=01;32:bd=33;01:cd=33;01:su=37;41:sg=30;43:tw=30;42:ow=34;42:*.tar=01;31:*.tgz=01;31:*.gz=01;31:*.xz=01;31:*.bz2=01;31:*.zip=01;31:*.7z=01;31:*.apk=01;31:*.c=01;33:*.h=01;33:*.cpp=01;33:*.hpp=01;33:*.cc=01;33:*.rs=01;33:*.go=01;36:*.py=01;36:*.js=01;36:*.ts=01;36:*.json=35:*.md=01;37:*.conf=35:*.sh=01;32:Makefile=01;35:makefile=01;35'
export LS_COLORS
export CLICOLOR=1
export GREP_COLORS='mt=01;31:fn=35:ln=32:bn=32:se=36'
export LESS='-R'

alias ls='ls --color=auto'
alias grep='grep --color=auto'
alias egrep='egrep --color=auto'
alias fgrep='fgrep --color=auto'
alias diff='diff --color=auto'
alias ll='ls -lAh'
alias la='ls -A'
alias l='ls -CF'
alias ..='cd ..'
alias ...='cd ../..'

__rezzos_git_branch() {
    command -v git >/dev/null 2>&1 || return 0
    if [ ! -e .git ]; then
        git rev-parse --git-dir >/dev/null 2>&1 || return 0
    fi
    _rezz_b=$(git symbolic-ref --short HEAD 2>/dev/null || git rev-parse --short HEAD 2>/dev/null) || return 0
    [ -n "$_rezz_b" ] && printf ' (%s)' "$_rezz_b"
    unset _rezz_b
}

PROMPT_DIRTRIM=2
if [ "$(id -u 2>/dev/null)" -eq 0 ]; then
    PS1='\[\e[1;31m\]\u\[\e[0m\]@\[\e[1;33m\]\h\[\e[0m\]:\[\e[1;36m\]\w\[\e[0m\]\[\e[1;35m\]$(__rezzos_git_branch)\[\e[0m\]\n\[\e[1;31m\]>\[\e[0m\] '
else
    PS1='\[\e[1;32m\]\u\[\e[0m\]@\[\e[1;33m\]\h\[\e[0m\]:\[\e[1;36m\]\w\[\e[0m\]\[\e[1;35m\]$(__rezzos_git_branch)\[\e[0m\]\n\[\e[1;32m\]>\[\e[0m\] '
fi
