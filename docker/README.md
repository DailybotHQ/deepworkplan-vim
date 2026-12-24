# The container for contributors

A small Debian image with a pinned Neovim and [Herdr](https://herdr.dev), to
work on DeepWorkPlan Vim without touching the editor of your machine. The
working tree is the configuration: `/workspace` is this checkout, and
`~/.config/nvim` is a link to it. Never clone a second copy inside.

```bash
bash dev.sh up        # builds the image the first time
bash dev.sh shell     # a shell in /workspace; then: nvim, or any gate
bash dev.sh down
bash dev.sh build     # the image alone
bash dev.sh rebuild   # without the cache, and a new container
```

It needs Docker or Podman with compose, and `~/.ssh` (your public keys open the
container). `dev.sh` writes `docker/local/.env` from its example, for you alone.

| Item | Value |
|---|---|
| User | `dev`, uid 1000; nothing runs as root and no capability is kept |
| Editor | Neovim 0.12.5, `/usr/local/bin/nvim` |
| Herdr | 0.9.5, over SSH at `127.0.0.1:22035` (`HERDR_SSH_HOST_PORT`) |
| For the gates | git, python3, ripgrep, fd (`fdfind`), curl |
| What survives a new container | the volume `persist`, at `~/.persist` |

On Linux, a checkout that belongs to another uid than 1000 can be read in the
container and not written.

## Coding CLIs

None is installed by default. Set the ones you want in `docker/local/.env` and
run `bash dev.sh rebuild`: `INSTALL_CLAUDE_CLI`, `INSTALL_CODEX_CLI`,
`INSTALL_OPENCODE_CLI`, `INSTALL_PI_CLI`. The first one brings Node.js.

Log in once, inside. The logins live in the volume and survive `down`, `up` and
`rebuild`; they are never in the image nor in the repository. To forget them:
`docker volume rm deepworkplan-vim_persist`.

## Herdr over SSH

```bash
ssh -p 22035 dev@127.0.0.1                     # accept its ED25519 key once
herdr --remote ssh://dev@127.0.0.1:22035       # attach
```

The server takes public keys only: those of `~/.ssh/*.pub` on the host. Its
host key is made at the first start and kept in the volume; no image holds one.

From inside, the host and its peers are at `host.docker.internal` and the port
each one publishes. `~/.ssh` is mounted read-only at `~/.ssh_host`: its keys are
used from there, and of its configuration only `config.d/herdr-peers` is read,
when it exists. Connect once with `ssh` to accept the key of a peer before
`herdr agent list`.

## Mesh

```bash
bash dev.sh agents                              # the agents of this machine and of the saved ones
bash dev.sh ask 2 "How far are you?"            # one of that listing
bash dev.sh ask <machine-id> <pane> "<prompt>"  # or by address; `local` is this machine
```

A number is good for one listing: `ask` stops when the pane holds another agent
by now. The first message carries a `[herdr-mesh]` grant: the receiver may reply
at once, replies itself and asks no person. A text that already carries the
stamp is a reply: it is sent without a new grant, and nobody answers it.

## Pinned tools

Everything is in [`local/dwpvim/Dockerfile`](local/dwpvim/Dockerfile): the base
image by digest; Neovim, Herdr and Node.js by version and sha256. The coding
CLIs are npm packages pinned by version; npm resolves what they depend on when
the image is built. Debian packages follow the pinned release.

To move a pin, take the version and the sha256 that its project publishes,
change both, and run:

```bash
bash tests/container/run.sh
```

It builds the image, starts a container of its own, runs the boot smoke inside,
logs in over SSH, replaces the container and checks what survived.
