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
# runs at shell startup so non-interactive shells can sign too. Candidates, in
# order: the inherited value, the ~/.ssh/ssh_auth_sock symlink (kept by
# ~/.ssh/rc), sshd's own sockets, and on macOS the launchd agent. A live but
# empty agent is the fallback.

_ssh_add_bound=()
if (( $+commands[timeout] )); then
  _ssh_add_bound=(timeout 2)
elif (( $+commands[gtimeout] )); then
  _ssh_add_bound=(gtimeout 2)
elif [[ -x /usr/bin/perl ]]; then
  # Stock macOS has neither. The alarm survives exec and kills the command.
  _ssh_add_bound=(/usr/bin/perl -e 'alarm shift; exec @ARGV or exit 127' 2)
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
  $_ssh_add_bound launchctl print gui/$UID 2>/dev/null |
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

# Cache scan results so repeated calls to ssh_auth_sock_pick do not keep
# probing the agent. A miss is cached for 30s (an empty agent can gain keys
# without any socket changing); a successfully verified key-bearing socket is
# trusted for 60s while its path still exists. The per-command preexec hook is
# deliberately not installed: probing the shared launchd agent from every
# command in every shell contributed to its file-descriptor exhaustion.
typeset -g _ssh_auth_sock_miss _ssh_auth_sock_miss_sock _ssh_auth_sock_miss_at
typeset -g _ssh_auth_sock_ok_sock _ssh_auth_sock_ok_at
zmodload -F zsh/datetime p:EPOCHSECONDS 2>/dev/null

# launchd's socket path changes every login. Logging out without a reboot
# leaves the old socket file behind with nothing listening, so an existing
# file proves nothing: repoint the symlink whenever it names a launchd socket
# other than the one that just answered. Never replace another kind of socket
# that still exists: ~/.ssh/rc may have linked a forwarded agent.
ssh_auth_sock_relink() {
  [[ $OS == Darwin ]] || return 0
  local link=$HOME/.ssh/ssh_auth_sock
  local launchd='(/private|)/var/run/com.apple.launchd.*/Listeners'
  [[ ${SSH_AUTH_SOCK-} == ${~launchd} ]] || return 0
  [[ -S $link && ${link:A} != ${~launchd} ]] && return 0
  [[ -S $link && ${link:A} == ${SSH_AUTH_SOCK:A} ]] && return 0
  ln -sfn $SSH_AUTH_SOCK $link
}

# Run the whole scan in a child and wait at most 3s for its answer, so no
# agent, launchctl or network hang can block the shell. The wait is zsh's own
# read -t and needs no external tool. The per-probe bound is shorter, so one
# dead agent leaves time for the next, and it reaps probes left behind when
# the child is killed. On timeout SSH_AUTH_SOCK is unset, as when none answers.
zmodload zsh/system 2>/dev/null
ssh_auth_sock_scan_bounded() {
  local fd pid reply_line
  # Silence stderr inside the child only: a redirect on this exec would apply
  # to the whole shell for good.
  exec {fd}< <(
    exec 2>/dev/null
    ssh_auth_sock_scan "$@"
    st=$?
    ssh_auth_sock_relink
    print -r -- "$st ${SSH_AUTH_SOCK-}"
  )
  pid=${sysparams[procsubstpid]-}
  if ! IFS= read -r -t 3 -u $fd reply_line; then
    [[ $pid == <1-> ]] && kill $pid 2>/dev/null
    reply_line="1 "
  fi
  exec {fd}<&-
  if [[ -n ${reply_line#* } ]]; then
    export SSH_AUTH_SOCK=${reply_line#* }
  else
    unset SSH_AUTH_SOCK
  fi
  return ${reply_line%% *}
}

ssh_auth_sock_pick() {
  # Fast path: a recently verified socket with keys is still present, so skip
  # the glob/launchctl/ssh-add work on ordinary commands.
  if [[ -n $EPOCHSECONDS && -n $_ssh_auth_sock_ok_at &&
        ${SSH_AUTH_SOCK-} == $_ssh_auth_sock_ok_sock && -S $SSH_AUTH_SOCK ]] &&
     (( EPOCHSECONDS - _ssh_auth_sock_ok_at < 60 )); then
    return
  fi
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
  if ssh_auth_sock_scan_bounded $socks; then
    _ssh_auth_sock_miss_at=
    _ssh_auth_sock_ok_sock=${SSH_AUTH_SOCK-}
    _ssh_auth_sock_ok_at=$EPOCHSECONDS
  else
    _ssh_auth_sock_ok_at=
    _ssh_auth_sock_miss=$key
    _ssh_auth_sock_miss_sock=${SSH_AUTH_SOCK-}
    _ssh_auth_sock_miss_at=$EPOCHSECONDS
  fi
}

ssh_auth_sock_pick
