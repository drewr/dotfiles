# -*- sh -*-
[[ -o interactive && -n $ZSHDEBUG ]] && echo "+++Reading .zshenv."

case $OSTYPE in
  darwin*) OS=Darwin ;;
  linux*)  OS=Linux ;;
  *)       OS=$(uname -s) ;;
esac
export OS
MANPATH=/usr/local/man:$MANPATH
LEDGER_FILE=$HOME/.ledger; export LEDGER_FILE
EDITOR=vi; export EDITOR
EMAIL="andrew@raines.me"; export EMAIL
FULLNAME="Andrew Raines"; export FULLNAME

LC_ALL=en_US.UTF-8; export LC_ALL
LANG=en_US.UTF-8; export LANG

# PATH lives here so non-interactive shells (ssh host cmd, cron, editors)
# get it too. Nothing here may print: it breaks scp, rsync and git over ssh.
# Later prepends win; -U keeps the first occurrence.
typeset -U path PATH manpath MANPATH

_zshenv_prepend() {
  local d
  for d; do [[ -d $d ]] && path=($d $path); done
}

_zshenv_prepend /usr/local/sbin /usr/local/bin
_zshenv_prepend $HOME/.cabal/bin $HOME/.local/bin $HOME/.cargo/bin

GOPATH=$HOME/go; export GOPATH
_zshenv_prepend $GOPATH/bin

# The Nix scripts skip themselves if a parent already ran them, so add their
# bin dirs explicitly in case that parent's PATH was reset (sudo, systemd).
if [[ -e /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh ]]; then
  . /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh
fi
[[ -f $HOME/.nix-profile/etc/profile.d/nix.sh ]] && . $HOME/.nix-profile/etc/profile.d/nix.sh
_zshenv_prepend /nix/var/nix/profiles/default/bin $HOME/.nix-profile/bin
if [[ -d $HOME/.nix-profile/lib/locale ]]; then
  LOCALE_ARCHIVE="$(readlink $HOME/.nix-profile/lib/locale)/locale-archive"
  export LOCALE_ARCHIVE
fi

_zshenv_prepend $HOME/bin $HOME/.janet/bin $HOME/.npm/bin

unfunction _zshenv_prepend
export PATH

# ~/.zprofile restores this order after macOS's path_helper.
_zshenv_path=($path)

# Bind SSH_AUTH_SOCK to a live agent, preferring one that holds keys. This
# runs here so non-interactive shells can sign too; zsh.d/20-fns reruns it
# before every command. Candidates, in order: the inherited value, the
# ~/.ssh/ssh_auth_sock symlink (kept by ~/.ssh/rc), sshd's own sockets, and
# on macOS the launchd agent. A live but empty agent is the fallback.

_ssh_add_bound=()
if (( $+commands[timeout] )); then
  _ssh_add_bound=(timeout 3)
elif (( $+commands[gtimeout] )); then
  _ssh_add_bound=(gtimeout 3)
fi

# Agent socket $1: 0 live with keys, 1 live but empty, 2 unusable.
ssh_auth_sock_state() {
  [[ -S $1 ]] || return 2
  # Leftover socket from an sshd session that has exited (Linux).
  [[ -d /proc ]] && [[ $1 == /tmp/ssh-*/agent.* ]] && [[ ! -e /proc/${1##*.} ]] && return 2
  # A half-dead forward never answers; the timeout keeps it from hanging.
  local st
  SSH_AUTH_SOCK=$1 $_ssh_add_bound ssh-add -l >/dev/null 2>&1 </dev/null
  st=$?
  (( st <= 1 )) && return st
  return 2
}

# macOS launchd agent. Its path is random per boot and ssh sessions don't
# inherit it, so ask launchd.
ssh_auth_sock_launchd() {
  [[ $OS == Darwin ]] || return 1
  launchctl print gui/$UID 2>/dev/null |
    sed -n 's/.*SSH_AUTH_SOCK => \(.*\)$/\1/p' | head -1
}

# One pass over the candidates: $SSH_AUTH_SOCK, then the arguments, then
# launchd. Returns 0 if it bound an agent with keys, 1 if it settled for an
# empty agent or found none.
ssh_auth_sock_scan() {
  local s st empty
  local -A probed
  for s in ${SSH_AUTH_SOCK:+"$SSH_AUTH_SOCK"} "$@"; do
    # The symlink usually points at one of sshd's sockets: probe each once,
    # since a half-dead one costs the whole timeout every time.
    [[ -n ${probed[${s:A}]} ]] && continue
    probed[${s:A}]=1
    ssh_auth_sock_state $s
    st=$?
    if (( st == 0 )); then
      export SSH_AUTH_SOCK=$s
      return 0
    fi
    (( st == 1 )) && [[ -z $empty ]] && empty=$s
  done
  if [[ -n $empty ]]; then
    export SSH_AUTH_SOCK=$empty
    return 1
  fi
  # Last, since launchctl is the slowest check.
  s=$(ssh_auth_sock_launchd)
  if [[ -n $s ]] && { ssh_auth_sock_state $s; st=$?; (( st <= 1 )) }; then
    export SSH_AUTH_SOCK=$s
    return st
  fi
  # Nothing answers: unset rather than leave a dead path.
  unset SSH_AUTH_SOCK
  return 1
}

# Set when a scan ends without an agent that holds keys: the sockets it saw,
# what it left in SSH_AUTH_SOCK, and when. While all three still hold, skip
# rescanning, so a half-dead forward doesn't cost every command the timeout.
# Only for 30s, because an empty agent can gain keys without any socket
# changing.
typeset -g _ssh_auth_sock_miss _ssh_auth_sock_miss_sock _ssh_auth_sock_miss_at
zmodload -F zsh/datetime p:EPOCHSECONDS 2>/dev/null

ssh_auth_sock_pick() {
  # Glob qualifiers: N allow no match, = sockets, U ours, om newest first.
  local -a socks
  socks=($HOME/.ssh/ssh_auth_sock /tmp/ssh-*/agent.*(N=Uom))
  # Resolved, so retargeting the ~/.ssh/ssh_auth_sock symlink counts as a change.
  local key=${(j: :)${socks:A}}
  if [[ -n $EPOCHSECONDS && -n $_ssh_auth_sock_miss_at &&
        $key == $_ssh_auth_sock_miss && ${SSH_AUTH_SOCK-} == $_ssh_auth_sock_miss_sock ]] &&
     (( EPOCHSECONDS - _ssh_auth_sock_miss_at < 30 )); then
    return
  fi
  if ssh_auth_sock_scan $socks; then
    _ssh_auth_sock_miss_at=
  else
    _ssh_auth_sock_miss=$key
    _ssh_auth_sock_miss_sock=${SSH_AUTH_SOCK-}
    _ssh_auth_sock_miss_at=$EPOCHSECONDS
  fi
}

ssh_auth_sock_pick
