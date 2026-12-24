# The contributor image of DeepWorkPlan Vim: a pinned Neovim, Herdr, and what
# the gates of the repository need. The configuration is not in it: the
# working tree is mounted at /workspace (docker-compose.yaml).
#
# Every download is pinned by version and checked against the sha256 written
# here. Nothing in it runs as root after the build.
FROM debian:trixie-20261218-slim@sha256:faa19aad47c2bab02ff384beff2e98af8a452d6a089015a639b502e123d48979

ARG NVIM_VERSION=0.12.5 \
	NVIM_SHA256_AMD64=bce0f56eda1f1b1db6eee8f4133d7a38813ea07933837dd1777411ca384c6875 \
	NVIM_SHA256_ARM64=1aa5ca085249580ae0f91eb14f27ec0919773ff2d99a163d03f3d6c21ac29725
ARG HERDR_VERSION=0.9.5 \
	HERDR_SHA256_AMD64=14d9e8bc8b4a9e0118d77c32266f76d461f09b40342eb23752960bd89f59929d \
	HERDR_SHA256_ARM64=17d7536f2da50859523680ef279dffcac8e4a235f4e46fe8da6c2ec44141897c

# The coding CLIs are opt-in. The first one that is asked for brings Node.js.
ARG INSTALL_CLAUDE_CLI=false INSTALL_CODEX_CLI=false INSTALL_OPENCODE_CLI=false INSTALL_PI_CLI=false
ARG CLAUDE_VERSION=2.1.347 CODEX_VERSION=0.177.4 OPENCODE_VERSION=1.19.6 PI_VERSION=1.10.0
ARG NODE_VERSION=24.24.0 \
	NODE_SHA256_AMD64=dde10a3a9dc4b3a942ecd0aef322dd9ed3ad869eebe7988cfba8101efd6ea937 \
	NODE_SHA256_ARM64=b6f6681e3560e4d61ffbcd6686e25640624276f4b6b28015647bbeee0fb9a5a8

SHELL ["/bin/bash", "-euo", "pipefail", "-c"]

# git for the editor, ripgrep and fd for its pickers, python3 for the startup
# gate and the mesh, an SSH server for Herdr. The server package writes host
# keys when it is installed: they go in the same layer, so that no image ever
# holds a private key. The entrypoint makes new ones in the volume.
RUN apt-get update -qq; \
	DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends \
		ca-certificates curl fd-find git less openssh-client openssh-server python3 ripgrep; \
	rm -rf /etc/ssh/ssh_host_* /var/lib/apt/lists/*

RUN case "$(dpkg --print-architecture)" in \
		amd64) nvim=x86_64 nvim_sha="$NVIM_SHA256_AMD64" herdr=x86_64 herdr_sha="$HERDR_SHA256_AMD64" ;; \
		arm64) nvim=arm64 nvim_sha="$NVIM_SHA256_ARM64" herdr=aarch64 herdr_sha="$HERDR_SHA256_ARM64" ;; \
		*) echo "no pinned release for this architecture" >&2; exit 1 ;; \
	esac; \
	cd /tmp; \
	curl -fsSL -o nvim.tar.gz "https://github.com/neovim/neovim/releases/download/v$NVIM_VERSION/nvim-linux-$nvim.tar.gz"; \
	curl -fsSL -o herdr "https://github.com/ogulcancelik/herdr/releases/download/v$HERDR_VERSION/herdr-linux-$herdr"; \
	printf '%s  %s\n' "$nvim_sha" nvim.tar.gz "$herdr_sha" herdr | sha256sum -c -; \
	mkdir /opt/nvim; \
	tar -xzf nvim.tar.gz -C /opt/nvim --strip-components=1; \
	ln -s /opt/nvim/bin/nvim /usr/local/bin/nvim; \
	install -m 755 herdr /usr/local/bin/herdr; \
	rm nvim.tar.gz herdr

RUN packages=(); \
	[ "$INSTALL_CLAUDE_CLI" != true ] || packages+=("@anthropic-ai/claude-code@$CLAUDE_VERSION"); \
	[ "$INSTALL_CODEX_CLI" != true ] || packages+=("@openai/codex@$CODEX_VERSION"); \
	[ "$INSTALL_OPENCODE_CLI" != true ] || packages+=("opencode-ai@$OPENCODE_VERSION"); \
	[ "$INSTALL_PI_CLI" != true ] || packages+=("@earendil-works/pi-coding-agent@$PI_VERSION"); \
	[ "${#packages[@]}" -gt 0 ] || exit 0; \
	case "$(dpkg --print-architecture)" in \
		amd64) node=x64 node_sha="$NODE_SHA256_AMD64" ;; \
		*) node=arm64 node_sha="$NODE_SHA256_ARM64" ;; \
	esac; \
	cd /tmp; \
	curl -fsSL -o node.tar.gz "https://nodejs.org/dist/v$NODE_VERSION/node-v$NODE_VERSION-linux-$node.tar.gz"; \
	echo "$node_sha  node.tar.gz" | sha256sum -c -; \
	tar -xzf node.tar.gz -C /usr/local --strip-components=1 --no-same-owner \
		--exclude='*.md' --exclude='*/LICENSE'; \
	rm node.tar.gz; \
	npm install -g --no-fund --no-audit "${packages[@]}"; \
	npm cache clean --force

# The user. `*` is a password nobody can type, and not a locked account, which
# the SSH server would refuse. ~/.persist is the volume.
RUN useradd --create-home --uid 1000 --shell /bin/bash --password '*' dev; \
	install -d -o dev -g dev -m 700 /home/dev/.persist

COPY entrypoint.sh /usr/local/bin/dwpvim-entrypoint
RUN chmod 755 /usr/local/bin/dwpvim-entrypoint

LABEL org.opencontainers.image.licenses="MIT"
USER dev
ENV EDITOR=nvim \
	CLAUDE_CONFIG_DIR=/home/dev/.persist/claude \
	CODEX_HOME=/home/dev/.persist/codex
WORKDIR /workspace
EXPOSE 2222
ENTRYPOINT ["dwpvim-entrypoint"]
CMD ["serve"]
