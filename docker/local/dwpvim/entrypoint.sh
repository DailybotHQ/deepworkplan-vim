#!/usr/bin/env bash
# The start of the contributor container, as the user dev:
#
#   1. /workspace becomes the Neovim configuration (a link);
#   2. what must survive a new container - the logins of the coding CLIs, the
#      Herdr configuration, the SSH host key - lives in the volume
#      ~/.persist;
#   3. `serve` (the default) runs the SSH server that Herdr attaches through;
#      any other command runs in its place.
#
# Nothing here deletes a file: a link replaces a link, and a real file or
# folder in the way stops the start.
set -euo pipefail

persist="$HOME/.persist"
umask 077

die() {
	echo "entrypoint: $*" >&2
	exit 1
}

link() { # <target> <path>
	if [ -e "$2" ] && [ ! -L "$2" ]; then
		die "$2 is in the way of a link to $1 - move it and start again"
	fi
	mkdir -p "$(dirname "$2")"
	ln -sfn "$1" "$2"
}

[ -f /workspace/init.lua ] || die "/workspace is not a checkout of DeepWorkPlan Vim"
[ -w "$persist" ] || die "$persist is not writable by $(id -un)"

link /workspace "$HOME/.config/nvim"

# Claude Code and Codex find their folders through the environment.
mkdir -p "$CLAUDE_CONFIG_DIR" "$CODEX_HOME" "$persist"/{opencode,opencode-config,pi,herdr,ssh}
link "$persist/opencode" "$HOME/.local/share/opencode"
link "$persist/opencode-config" "$HOME/.config/opencode"
link "$persist/pi" "$HOME/.pi"
link "$persist/herdr" "$HOME/.config/herdr"
link "$persist/ssh" "$HOME/.ssh"

# SSH out, with the keys of the host, which are mounted read-only and are never
# copied. The one file of the host that is read is the optional list of peers.
# New host keys are asked about, and remembered in the volume.
cat >"$HOME/.ssh/config" <<'CONFIG'
Include ~/.ssh_host/config.d/herdr-peers
Host *
	IdentityFile ~/.ssh_host/id_ed25519
	IdentityFile ~/.ssh_host/id_ecdsa
	IdentityFile ~/.ssh_host/id_rsa
	HostKeyAlgorithms ssh-ed25519
CONFIG

# SSH in, with the public keys of the host user and nothing else.
: >"$HOME/.ssh/authorized_keys"
for key in "$HOME/.ssh_host"/*.pub; do
	# The echo: a file without a last newline must not join the next key.
	[ -r "$key" ] && { cat "$key"; echo; } >>"$HOME/.ssh/authorized_keys"
done

host_key="$persist/ssh/host_ed25519"
[ -f "$host_key" ] || ssh-keygen -q -t ed25519 -N '' -C dwpvim -f "$host_key"

# A session over SSH does not get the environment of the container.
cat >"$HOME/.ssh/sshd_config" <<CONFIG
Port 2222
HostKey $host_key
PidFile none
AuthorizedKeysFile $HOME/.ssh/authorized_keys
AllowUsers dev
AuthenticationMethods publickey
PasswordAuthentication no
KbdInteractiveAuthentication no
UsePAM no
X11Forwarding no
AllowAgentForwarding no
Subsystem sftp internal-sftp
SetEnv PATH=$PATH EDITOR=$EDITOR CLAUDE_CONFIG_DIR=$CLAUDE_CONFIG_DIR CODEX_HOME=$CODEX_HOME
CONFIG
umask 022

if [ "${1:-serve}" != serve ]; then
	exec "$@"
fi
[ -s "$HOME/.ssh/authorized_keys" ] ||
	echo "entrypoint: no public key in the SSH folder of the host - nobody can log in" >&2
exec /usr/sbin/sshd -D -e -f "$HOME/.ssh/sshd_config"
