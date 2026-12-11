.PHONY: install home update news

# PROFILE=core|dev|full is required for `make home` and `make news`; see
# build-home-manager and the "Profiles" section in AGENTS.md.
install:
	zsh install

home: install
	zsh build-home-manager

update:
	# Lix requires flake-self-attrs explicitly for jolt's `inputs.self.submodules`.
	# accept-flake-config makes nix apply the flake's own nixConfig (substituters
	# + keys) instead of prompting for permission on every invocation.
	NIX_CONFIG="extra-experimental-features = nix-command flakes flake-self-attrs" \
		nix flake update --flake d/.config/home-manager --option accept-flake-config true

# Derive the current machine's Home Manager config name (username@system,
# with the -core/-dev suffix when PROFILE selects a smaller tier) the same
# way build-home-manager does, then pass it explicitly. `home-manager news`
# otherwise resolves by `$USER`/`$USER@hostname`, which doesn't match the
# `<user>@<system-triple>` names in this repo's flake. Requires PROFILE
# (core|dev|full) exactly like build-home-manager.
news:
	@profile="$${PROFILE:?set PROFILE=core|dev|full}"; \
	case "$$profile" in \
	  full)     suffix="" ;; \
	  core|dev) suffix="-$$profile" ;; \
	  *)        echo "error: PROFILE must be core|dev|full" >&2; exit 2 ;; \
	esac; \
	username="$${LOGNAME:-$$(whoami)}"; \
	system="$$(uname -mo)"; \
	case "$$system" in \
	  "arm64 Darwin"|"Darwin arm64") arch="aarch64-darwin" ;; \
	  "x86_64 GNU/Linux")            arch="x86_64-linux" ;; \
	  *)                             arch="aarch64-linux" ;; \
	esac; \
	cd "$$HOME/.config/home-manager" || exit 1; \
	home-manager news --flake ".#$${username}@$${arch}$${suffix}"
