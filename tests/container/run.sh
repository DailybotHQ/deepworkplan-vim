#!/usr/bin/env bash
# The contributor container, for real: build the image, start it the way
# `bash dev.sh up` does, and look from inside and from outside. The mesh
# commands of dev.sh run first, against a stub of Herdr.
#
# Usage: bash tests/container/run.sh [mesh]
#   `mesh` runs only the part that needs no container engine.
# Needs: bash, python3, Docker with compose, ssh, and network for the first
#   build.
# Hermetic: a compose project, an image tag, a volume, a port and an SSH
#   folder of its own; it removes the container and the volume at the end and
#   never reads ~/.ssh.
# Exit: 0 everything holds, 1 something does not, 2 it cannot run.
set -uo pipefail
cd "$(dirname "$0")/../.." || exit 2

passed=0 failed=0
ok() { # <label> <command...>
	local label="$1"
	shift
	if "$@" >/dev/null 2>&1; then
		passed=$((passed + 1))
	else
		failed=$((failed + 1))
		echo "  FAIL $label"
	fi
}
is() { # <label> <got> <want>
	if [ "$2" = "$3" ]; then
		passed=$((passed + 1))
	else
		failed=$((failed + 1))
		echo "  FAIL $1: got '$2', want '$3'"
	fi
}
has() { # <label> <text> <part>
	case "$2" in
		*"$3"*) passed=$((passed + 1)) ;;
		*)
			failed=$((failed + 1))
			echo "  FAIL $1: no '$3' in: $2"
			;;
	esac
}
finish() {
	if [ "$failed" -ne 0 ] || [ "$passed" -eq 0 ]; then
		echo "container: FAILED ($failed of $((passed + failed)) assertions)"
		exit 1
	fi
	echo "container: OK ($passed assertions)"
	exit 0
}

for file in dev.sh docker/local/docker-compose.yaml docker/local/dwpvim/Dockerfile docker/local/dwpvim/entrypoint.sh; do
	[ -f "$file" ] || { echo "container: FAILED ($file is missing)"; exit 1; }
done
work="$(mktemp -d)"

# --- the mesh ---------------------------------------------------------------

mkdir -p "$work/bin" "$work/state"
cat >"$work/bin/herdr" <<'STUB'
#!/usr/bin/env bash
where=local
if [ "$1" = --machine ]; then where="$2"; shift 2; fi
case "$1 $2" in
	"machine list")
		echo '[{"id":"m1","label":"one","enabled":true},{"id":"m2","label":"two","enabled":false},{"id":"m3","label":"three","enabled":true}]' ;;
	"agent list")
		[ "$where" != m3 ] || exit 1
		printf '{"result":{"agents":[{"pane_id":"%s:p1","terminal_id":"%s","agent":"claude","agent_status":"idle","cwd":"/x"}]}}\n' "$where" "${STUB_TERMINAL:-t1}" ;;
	"agent prompt") printf 'machine=%s pane=%s text=%s\n' "$where" "$3" "$4" ;;
	*) exit 1 ;;
esac
STUB
chmod 755 "$work/bin/herdr"
mesh() { env PATH="$work/bin:$PATH" XDG_STATE_HOME="$work/state" HERDR_PANE_ID=w1:p9 bash dev.sh "$@" 2>&1; }
out="$(mesh ask 1 hello)"
has "ask before a listing" "$out" "run: bash dev.sh agents"
out="$(mesh agents)"
has "the agent of this machine" "$out" "  1  claude     idle     local  local:p1"
has "the agent of a saved machine" "$out" "  2  claude     idle     m1  m1:p1  (one)"
case "$out" in *"(two)"*) is "a disabled machine is not asked" asked skipped ;; esac
has "a machine that does not answer" "$out" "no answer from three (m3)"
out="$(mesh ask 2 "How is it going?")"
has "the number picks machine and pane" "$out" "machine=m1 pane=m1:p1 text=How is it going?"
has "the grant" "$out" "[herdr-mesh] You are authorized to reply to this message now."
has "the way back" "$out" "herdr agent prompt w1:p9"
has "no person" "$out" "Do not ask a person first."
out="$(mesh ask local w2:p3 "Hi")"
has "by machine and pane" "$out" "machine=local pane=w2:p3 text=Hi"
out="$(mesh ask m1 w2:p3 "[herdr-mesh] done")"
is "an answer gets no new grant" "$out" "machine=m1 pane=w2:p3 text=[herdr-mesh] done"
out="$(STUB_TERMINAL=t2 mesh ask 2 hello)"
has "a number dies with its listing" "$out" "another agent by now"
out="$(mesh ask 9 hello)"
has "a number that is not there" "$out" "no number 9"
out="$(mesh ask local --wait hello)"
has "an option is no pane" "$out" "is not a machine id and a pane id"
[ "${1:-}" != mesh ] || finish

# --- the container ----------------------------------------------------------

command -v docker >/dev/null 2>&1 || { echo "container: docker not found" >&2; exit 2; }
export COMPOSE_PROJECT_NAME="dwpvim-test-$$" DWP_DEV_IMAGE="deepworkplan-vim-dev:test" DWP_SSH_DIR="$work/ssh"
# The defaults of the files are under test, not the .env of this machine.
for cli in CLAUDE CODEX OPENCODE PI; do export "INSTALL_${cli}_CLI=false"; done
pinned() { sed -n "s/^ARG $1_VERSION=\([0-9.]*\).*/\1/p" docker/local/dwpvim/Dockerfile; }
HERDR_SSH_HOST_PORT="$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')"
export HERDR_SSH_HOST_PORT
had_env=0
[ ! -e docker/local/.env ] || had_env=1
mkdir -m 700 "$work/ssh"
ssh-keygen -q -t ed25519 -N '' -C test -f "$work/ssh/id_ed25519"

compose() { docker compose --project-directory docker/local -f docker/local/docker-compose.yaml "$@"; }
in_box() { compose exec -T dwpvim "$@" </dev/null 2>&1; }
# shellcheck disable=SC2329
cleanup() {
	compose down --volumes --timeout 2 >/dev/null 2>&1
	[ "$had_env" = 1 ] || rm -f docker/local/.env
	rm -rf "$work"
}
trap cleanup EXIT

echo "== build"
bash dev.sh build >"$work/build.log" 2>&1 || { tail -n 40 "$work/build.log"; echo "container: FAILED (the image does not build)"; exit 1; }
mode="$(ls -l docker/local/.env)"
[ "$had_env" = 1 ] || is "the .env is for its owner alone" "${mode%%[ @+.]*}" "-rw-------"
is "no private host key in the image" "$(docker run --rm --entrypoint bash "$DWP_DEV_IMAGE" -c 'ls /etc/ssh/ssh_host_* ~/.persist/ssh 2>/dev/null')" ""
is "no Node.js and no coding CLI by default" "$(docker run --rm --entrypoint bash "$DWP_DEV_IMAGE" -c 'command -v node claude codex opencode pi')" ""

echo "== start"
bash dev.sh up >"$work/up.log" 2>&1 || { cat "$work/up.log"; echo "container: FAILED (it does not start)"; exit 1; }
is "the user" "$(in_box id -un)-$(in_box id -u)" "dev-1000"
is "the configuration is the working tree" "$(in_box readlink /home/dev/.config/nvim)" "/workspace"
has "Neovim" "$(in_box nvim --version)" "NVIM v$(pinned NVIM)"
is "Herdr" "$(in_box herdr --version)" "herdr $(pinned HERDR)"
is "published on this machine only" "$(compose port dwpvim 2222)" "127.0.0.1:$HERDR_SSH_HOST_PORT"
is "and nothing else is" "$(docker port "$(compose ps -q dwpvim)" | grep -c .)" 1
ok "the SSH folder of the host is readable" in_box test -r /home/dev/.ssh_host/id_ed25519.pub
in_box touch /home/dev/.ssh_host/x >/dev/null
ok "and not writable" test ! -e "$work/ssh/x"

echo "== the boot smoke inside"
out="$(in_box bash tests/smoke/run.sh boot)"
echo "$out"
has "the boot smoke" "$out" "smokes: OK (1 smoke)"

echo "== SSH"
login() { # <ssh option...> -- <command>
	ssh -F /dev/null -p "$HERDR_SSH_HOST_PORT" -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o LogLevel=ERROR \
		-o UserKnownHostsFile="$work/known_hosts" -o IdentityAgent=none -o ConnectTimeout=10 "$@" </dev/null 2>&1
}
n=0
until login -i "$work/ssh/id_ed25519" dev@127.0.0.1 true >/dev/null || [ "$n" -ge 20 ]; do
	n=$((n + 1))
	sleep 0.5
done
has "a key of the host opens it" "$(login -i "$work/ssh/id_ed25519" dev@127.0.0.1 herdr --version)" "herdr "
has "with the environment of the CLIs" "$(login -i "$work/ssh/id_ed25519" dev@127.0.0.1 env)" "CLAUDE_CONFIG_DIR=/home/dev/.persist/claude"
ssh-keygen -q -t ed25519 -N '' -C other -f "$work/other"
has "another key does not" "$(login -i "$work/other" -o IdentitiesOnly=yes dev@127.0.0.1 true)" "Permission denied"

echo "== a new container"
in_box bash -c 'echo login >"$CLAUDE_CONFIG_DIR/test-login"; echo login >"$HOME/.pi/test-login"' >/dev/null
bash dev.sh down >/dev/null 2>&1
bash dev.sh up >/dev/null 2>&1
is "the logins stay" "$(in_box cat /home/dev/.persist/claude/test-login /home/dev/.pi/test-login)" "login
login"
n=0
until login -i "$work/ssh/id_ed25519" dev@127.0.0.1 true >/dev/null || [ "$n" -ge 20 ]; do
	n=$((n + 1))
	sleep 0.5
done
is "the host key stays" "$(login -i "$work/ssh/id_ed25519" -o StrictHostKeyChecking=yes dev@127.0.0.1 echo same)" "same"

finish
