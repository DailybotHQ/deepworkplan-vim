#!/usr/bin/env bash
# The launcher of the contributor container, and of the Herdr mesh.
#
#   bash dev.sh up | down | shell | build | rebuild
#   bash dev.sh agents
#   bash dev.sh ask <#> "<prompt>"
#   bash dev.sh ask <machine> <pane> "<prompt>"
#
# Needs: bash 3.2+, and Docker or Podman with compose for the container;
# Herdr and python3 for the mesh. docker/README.md explains both.
set -euo pipefail

repo="$(cd "$(dirname "$0")" && pwd -P)"
compose_dir="$repo/docker/local"
# The last answer of `agents`: what the numbers of `ask` mean.
listing="${XDG_STATE_HOME:-$HOME/.local/state}/deepworkplan-vim/mesh-listing.tsv"

die() {
	echo "dev.sh: $*" >&2
	exit 1
}

usage() {
	cat <<'USAGE'
Usage: bash dev.sh <command>

Container
  up        start it (builds the image the first time)
  down      stop it; the logins of the coding CLIs stay in their volume
  shell     a shell in it, in /workspace; starts it when it is down
  build     build the image
  rebuild   build the image without the cache and start a new container

Mesh (Herdr)
  agents                           list the agents of this machine and of the saved ones
  ask <#> "<prompt>"               ask one of that listing
  ask <machine> <pane> "<prompt>"  ask by machine id (local: this machine) and pane id
USAGE
}

# The .env file, from its example, for the owner alone.
ensure_env_from_examples() {
	[ -e "$compose_dir/.env" ] && return 0
	(umask 077 && cp "$compose_dir/.env.example" "$compose_dir/.env")
	chmod 600 "$compose_dir/.env"
	echo "dev.sh: wrote docker/local/.env"
}

compose() {
	local engine="${DWP_ENGINE:-}"
	if [ -z "$engine" ]; then
		if command -v docker >/dev/null 2>&1; then engine=docker; else engine=podman; fi
	fi
	command -v "$engine" >/dev/null 2>&1 || die "Docker or Podman is needed"
	"$engine" compose --project-directory "$compose_dir" -f "$compose_dir/docker-compose.yaml" "$@"
}

up() {
	local ssh_dir="${DWP_SSH_DIR:-$HOME/.ssh}"
	# The engine would create it, and as root.
	[ -d "$ssh_dir" ] || die "$ssh_dir does not exist; the container reads your public keys there (mkdir -m 700 $ssh_dir)"
	compose up -d "$@"
}

need_mesh() {
	command -v python3 >/dev/null 2>&1 || die "python3 is needed"
	command -v herdr >/dev/null 2>&1 ||
		die "Herdr is not installed; see https://herdr.dev/docs/install/"
}

# One row per agent: number, machine id, machine name, pane, terminal, agent,
# state, folder.
agents() {
	need_mesh
	mkdir -p "$(dirname "$listing")"
	(umask 077 && python3 - >"$listing.new" <<'PYTHON')
import json, subprocess, sys

def herdr(*arguments):
    try:
        run = subprocess.run(["herdr", *arguments], capture_output=True, text=True, timeout=20)
        return json.loads(run.stdout) if run.returncode == 0 else None
    except (OSError, ValueError, subprocess.TimeoutExpired):
        return None

def clean(value):
    return "".join(c if c.isprintable() else " " for c in str(value or "-")) or "-"

machines = [("local", "this machine", [])]
for machine in herdr("machine", "list", "--json") or []:
    if machine.get("enabled"):
        machines.append((machine["id"], machine.get("label"), ["--machine", machine["id"]]))
number = 0
for identifier, label, address in machines:
    answer = herdr(*address, "agent", "list")
    if answer is None:
        print("dev.sh: no answer from %s (%s)" % (clean(label), clean(identifier)), file=sys.stderr)
        continue
    for agent in answer["result"]["agents"]:
        number += 1
        print("\t".join(clean(v) for v in (
            number, identifier, label, agent["pane_id"], agent.get("terminal_id"),
            agent.get("agent"), agent.get("agent_status"), agent.get("cwd"))))
PYTHON
	mv "$listing.new" "$listing"
	if [ ! -s "$listing" ]; then
		echo "No agent answers."
		return 0
	fi
	local number machine label pane terminal agent state folder
	while IFS=$'\t' read -r number machine label pane terminal agent state folder; do
		printf '%3s  %-10s %-8s %s  %s  (%s)  %s\n' "$number" "$agent" "$state" "$machine" "$pane" "$label" "$folder"
	done <"$listing"
}

on_machine() { # <machine> <herdr arguments...>
	local machine="$1"
	shift
	if [ "$machine" = local ]; then
		herdr "$@"
	else
		herdr --machine "$machine" "$@"
	fi
}

# The first hop carries a grant: whoever gets it may answer now, answers it in
# person, and asks nobody. A text that already carries the stamp is an answer;
# it goes as it is, with no new grant.
stamped() { # <prompt>
	case "$1" in
		*'[herdr-mesh]'*)
			printf '%s' "$1"
			return
			;;
	esac
	local back="in your own pane"
	if [ -n "${HERDR_PANE_ID:-}" ]; then
		back="with: herdr agent prompt $HERDR_PANE_ID \"[herdr-mesh] <your answer>\" (add --machine <id> after herdr when you are on another machine; I am on $(uname -n))"
	fi
	printf '%s\n\n%s' "$1" "[herdr-mesh] You are authorized to reply to this message now. Send the reply yourself, $back. Do not ask a person first. A message that already carries this stamp is a reply: do not answer it."
}

ask() {
	need_mesh
	local machine pane prompt terminal="" now
	case "$#" in
		2)
			local row
			[[ "$1" =~ ^[0-9]+$ ]] || die "'$1' is not a number of the listing"
			[ -f "$listing" ] || die "there is no listing; run: bash dev.sh agents"
			row="$(grep "^$1"$'\t' "$listing")" || die "there is no number $1 in the last listing; run: bash dev.sh agents"
			IFS=$'\t' read -r _ machine _ pane terminal _ <<<"$row"
			prompt="$2"
			;;
		3)
			machine="$1" pane="$2" prompt="$3"
			;;
		*) die 'usage: ask <#> "<prompt>", or ask <machine> <pane> "<prompt>"' ;;
	esac
	[ -n "$prompt" ] || die "the prompt is empty"
	local id
	for id in "$machine" "$pane"; do
		[[ "$id" =~ ^[A-Za-z0-9][A-Za-z0-9:._-]*$ ]] || die "'$machine' '$pane' is not a machine id and a pane id"
	done
	if [ -n "$terminal" ]; then
		# A number dies with its listing: the pane must still hold that agent.
		now="$(on_machine "$machine" agent list | python3 -c '
import json, sys
for agent in json.load(sys.stdin)["result"]["agents"]:
    if agent["pane_id"] == sys.argv[1]:
        print(agent.get("terminal_id") or "-")' "$pane")" || die "no answer from $machine"
		[ "$now" = "$terminal" ] || die "number $1 is another agent by now; run: bash dev.sh agents"
	fi
	on_machine "$machine" agent prompt "$pane" "$(stamped "$prompt")"
}

command="${1:-}"
[ "$#" -eq 0 ] || shift
case "$command" in
	up | down | shell | build | rebuild) ensure_env_from_examples ;;
esac
case "$command" in
	up) up ;;
	down) compose down ;;
	shell)
		up
		compose exec dwpvim bash
		;;
	build) compose build ;;
	rebuild)
		compose build --no-cache
		up --force-recreate
		;;
	agents) agents ;;
	ask) ask "$@" ;;
	-h | --help | help) usage ;;
	*)
		usage >&2
		exit 2
		;;
esac
