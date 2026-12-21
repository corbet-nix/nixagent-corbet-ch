# nixagent

`nixagent` is one repository in the `nix*` family, in which each repository owns one concern of a
NixOS fleet. This one owns the agent clients: it names each client's package identity and command,
publishes the pacman/AUR package lists a host's own reconciler consumes, and provides a
home-manager plane that delivers the same clients through their vendor-supported mutable install
paths. It also carries the shared "brain" wiring that connects agent clients to one knowledge store,
the `cfetch` modules, and a nixidy module that renders a Paperclip deployment and its organisation.

The catalogue policy is `nixpkgs = null` on every entry: the clients ship their own updater, and a
read-only store path cannot run it. There is deliberately no `nixosModules` output. A NixOS host
uses `homeManagerModules.nixagent`, which installs the vendor's own build and leaves its updater
working.

## Flake outputs

The flake exposes modules, library values, checks and one package.

| Output | Value |
|---|---|
| `systemManagerModules.nixagent`, `systemManagerModules.default` | `modules/nixagent.nix` (package-name policy for the distro plane) |
| `systemManagerModules.cfetch` | `modules/cfetch.nix` (cfetch package name for the host reconciler) |
| `homeManagerModules.nixagent`, `homeManagerModules.home`, `homeManagerModules.default` | `modules/home.nix` (vendor installer / npx delivery plane) |
| `homeManagerModules.brain` | `modules/brain-home.nix` (shared knowledge store wiring) |
| `homeManagerModules.tools` | `modules/tools-home.nix` (our own agent tools from published releases) |
| `homeManagerModules.cfetch` | `modules/cfetch-home.nix` (cfetch config, daemon and registration) |
| `nixidyModules.paperclip` | `modules/paperclip` (Paperclip deployment and organisation) |
| `packages.x86_64-linux.orca-ide` | `pkgs/orca-ide.nix`: the Orca IDE (agent development environment), wrapped from the vendor's AppImage release and pinned by hash |
| `lib.policy` | `modules/nixagent.nix` |
| `lib.catalogue` | the raw catalogue from `lib/agents.nix` |
| `lib.brain` | `lib/brain.nix`; functions `writeText`, `skillLinks`, `claude`, `agents`, `codex`, `all` and `skillsOnly` |
| `checks.<system>.<name>` | the checks listed below |
| `formatter.<system>` | `nixfmt-rfc-style` |

There is no `nixosModules` output.

## Options

All options live under the single `nixagent` namespace. They are grouped below by the module that
declares them.

### System plane: `modules/nixagent.nix`

Exported as `systemManagerModules.nixagent` / `systemManagerModules.default` and as `lib.policy`.

| Option | Type | Default | Purpose |
|---|---|---|---|
| `nixagent.cli` | `listOf (enum [ "antigravity-cli" "claude-code" "deepseek-harness" "grok-build" "muse-code" "openai-codex" "opencode" "omp" "qwen-code" ])` | `[]` | Terminal clients to select from the `cli` catalogue group. |
| `nixagent.desktop` | `listOf (enum [ "chatgpt-desktop" "claude-desktop" "opencode-desktop" ])` | `[]` | Desktop clients to select from the `desktop` catalogue group. |
| `nixagent.distro` | `enum [ "arch" "cachyos" ]` | `"arch"` | Which Arch-family distribution the host runs; used only to resolve `archRepoOn` entries. |
| `nixagent.selected` | `listOf attrs` | computed (read-only, internal) | Resolved catalogue entries for every selection, in one flat list. |
| `nixagent.archPackages` | `listOf str` | computed (read-only) | Selected entries available from an official repository as pacman names. |
| `nixagent.runtimeArchPackages` | `listOf str` | computed (read-only) | Official-repository runtime prerequisites of the selection, as pacman names. |
| `nixagent.aurPackages` | `listOf str` | computed (read-only) | Selected entries that must come from the AUR, kept separate from the pacman list. |
| `nixagent.binaries` | `attrsOf str` | computed (read-only) | Catalogue name to the command actually installed, for every selection. |

`archPackages` and `aurPackages` never intersect: `pacman -S` resolves a transaction atomically, so
one AUR name in the pacman list aborts the whole converge. Wire them to the host reconciler
separately, for example:

```nix
nixarch.packages.pacman = config.nixagent.archPackages ++ config.nixagent.runtimeArchPackages;
nixarch.packages.aur    = config.nixagent.aurPackages;
```

### Home plane: `modules/home.nix`

Exported as `homeManagerModules.nixagent` / `homeManagerModules.home` /
`homeManagerModules.default`.

| Option | Type | Default | Purpose |
|---|---|---|---|
| `nixagent.home.upstream` | `listOf (enum [ "claude-code" "deepseek-harness" "grok-build" "muse-code" "omp" "openai-codex" "opencode" "qwen-code" ])` | `[]` | Clients to deliver into the user's home through their vendor mechanism. |
| `nixagent.home.onInstallFailure` | `enum [ "abort" "warn" ]` | `"abort"` | Whether a failed install fails the activation or only prints a warning. |
| `nixagent.home.addToPath` | `bool` | `true` | Publish each selected tool's install directory through `home.sessionPath`. |
| `nixagent.home.extraPath` | `listOf str` | `[]` | Directories prepended to `PATH` for the duration of the upstream delivery, and for nothing else. |
| `nixagent.home.connectTimeoutSeconds` | `ints.positive` | `10` | curl `--connect-timeout` for fetching an installer. |
| `nixagent.home.maxTimeSeconds` | `ints.positive` | `600` | curl `--max-time` ceiling for the installer download. |
| `nixagent.home.binaries` | `attrsOf str` | computed (read-only) | Catalogue name to the command actually installed, for this plane's selection. |
| `nixagent.home.paths` | `attrsOf str` | computed (read-only) | Catalogue name to the absolute path the vendor installer creates. |
| `nixagent.home.prefixes` | `listOf str` | computed (read-only) | Deduplicated directories added to `home.sessionPath` when `addToPath` is on. |

The selection is typed to the catalogue entries that have an `upstream` delivery path. Naming an
entry without one (for example `antigravity-cli`, `chatgpt-desktop` or `claude-desktop`) is an eval
error.

### Brain: `modules/brain-home.nix`

Exported as `homeManagerModules.brain`.

| Option | Type | Default | Purpose |
|---|---|---|---|
| `nixagent.brain.enable` | `bool` | `false` | Connect this home's clients to the shared knowledge store. |
| `nixagent.brain.skills` | `str` | required | The one skill library: a directory of `<name>/SKILL.md`. |
| `nixagent.brain.claude.instructions` | `nullOr lines` | `null` | Contents of `~/.claude/CLAUDE.md`, or `null` to leave the file alone. |
| `nixagent.brain.claude.memoryDir` | `nullOr str` | `null` | Directory linked as the auto-memory of sessions started in the home directory; expanded by the shell. |
| `nixagent.brain.codex.instructions` | `nullOr lines` | `null` | Contents of `~/.codex/AGENTS.md`, or `null` to leave the file alone. |
| `nixagent.brain.refresh` | `nullOr str` | `"5min"` | Interval of the user timer that re-links the skill library; `null` disables the timer. |

When enabled, the module creates the activation steps `claudeBrainLinks`, `agentsSkillLinks` and
`codexBrainLinks`, each ordered after `writeBoundary`. Skills are linked one link per skill into
`~/.claude/skills` and `~/.agents/skills`; real directories and tool-owned content are left alone,
links to deleted skills are pruned, and Codex's duplicate links into the library are removed.

### Tools: `modules/tools-home.nix`

Exported as `homeManagerModules.tools`. Installs the agent tooling we write ourselves (`cant`,
`clcd`, `cocd`) from its published releases: the consumer supplies `forge`, `owner`, and per tool
`enable`, `version` and SRI `hash`; the module fetches `<name>-<version>-linux-x86_64.tar.gz`
under `v<version>`, unpacks it and wraps `bin/*`. Nothing is compiled here, and no private values
live in this repository — versions, hashes, forge and any secrets-file references come from the
consumer. No tool is enabled here; enabling waits for the tools' first releases.

### cfetch: `modules/cfetch.nix` and `modules/cfetch-home.nix`

Exported as `systemManagerModules.cfetch` and `homeManagerModules.cfetch`. Both modules declare
`nixagent.cfetch.enable`; the remaining options belong to one plane each.

| Option | Type | Default | Purpose |
|---|---|---|---|
| `nixagent.cfetch.enable` | `bool` | `false` | Enable the cfetch system-plane package name and/or the per-user wiring, depending on the module imported. |
| `nixagent.cfetch.package` | `str` | `"cfetch-agent"` | AUR package base published for the host reconciler (system plane). |
| `nixagent.cfetch.aurPackages` | `listOf str` | computed (read-only) | What the host's AUR reconciler should install; empty unless enabled (system plane). |
| `nixagent.cfetch.binary` | `str` | `"/usr/bin/cfetch"` | Absolute path of the cfetch binary (home plane). |
| `nixagent.cfetch.settings` | `attrsOf anything` | `{}` | Config attrset rendered verbatim to `~/.config/cfetch/config.json`. |
| `nixagent.cfetch.manageDaemon` | `bool` | `true` | Own the `cfetch-daemon` systemd user unit. |
| `nixagent.cfetch.registerAgents` | `bool` | `true` | Run `cfetch install` at activation and repair registration on binary replacement. |
| `nixagent.cfetch.registrationAfter` | `listOf str` | `[]` | Extra activation entries that must finish before cfetch registers. |

### Paperclip: `modules/paperclip/options.nix`

Exported as `nixidyModules.paperclip`.

| Option | Type | Default | Purpose |
|---|---|---|---|
| `nixagent.paperclip.enable` | `bool` | `false` | Render the Paperclip application and its organisation. |
| `nixagent.paperclip.appName` | `str` | `"paperclip"` | Application, deployment and service name. |
| `nixagent.paperclip.namespace` | `str` | required | Kubernetes namespace. |
| `nixagent.paperclip.createNamespace` | `bool` | `false` | Create the namespace. |
| `nixagent.paperclip.project` | `str` | `"default"` | Argo CD project. |
| `nixagent.paperclip.image` | `str` | required | Paperclip image, pinned by digest. |
| `nixagent.paperclip.host` | `str` | required | Public host name; also sent in probe and reconciler requests. |
| `nixagent.paperclip.port` | `port` | `3100` | HTTP port. |
| `nixagent.paperclip.runAsUser` | `int` | required | Pod user id. |
| `nixagent.paperclip.runAsGroup` | `int` | required | Pod group id. |
| `nixagent.paperclip.hostname` | `str` | `appName` (`"paperclip"`) | Pod hostname, also the key agents use to pick their mind. |
| `nixagent.paperclip.nodeSelector` | `attrsOf str` | `{}` | Pod node selector. |
| `nixagent.paperclip.priorityClassName` | `nullOr str` | `null` | Pod priority class. |
| `nixagent.paperclip.clusterIP` | `nullOr str` | `null` | Service cluster IP. |
| `nixagent.paperclip.allowSignUp` | `bool` | `false` | Allow new account sign-ups. |
| `nixagent.paperclip.resources` | `attrsOf anything` | `{ requests = { cpu = "500m"; memory = "1Gi"; }; limits = { cpu = "8"; memory = "16Gi"; }; }` | Server container resources. |
| `nixagent.paperclip.env` | `attrsOf str` | `{}` | Extra plain environment for the server and every agent. |
| `nixagent.paperclip.secretEnvFrom` | `listOf str` | `[]` | Secrets whose keys become the server's and every agent's environment. |
| `nixagent.paperclip.home.path` | `str` | `"/paperclip"` | Home directory inside the pod. |
| `nixagent.paperclip.home.hostPath` | `str` | required | Persistent home on the node. |
| `nixagent.paperclip.nix.hostPath` | `nullOr str` | `null` | Single-user `/nix` store on the node, or `null` for none. |
| `nixagent.paperclip.nix.image` | `str` | `"nixos/nix"` | Image used to seed the store once. |
| `nixagent.paperclip.nix.config` | `lines` | `"experimental-features = nix-command flakes\n"` | `NIX_CONFIG` for the pod. |
| `nixagent.paperclip.brain.root` | `str` | required | Shared knowledge store path inside the pod. |
| `nixagent.paperclip.brain.hostPath` | `str` | required | Shared knowledge store path on the node. |
| `nixagent.paperclip.brain.skills` | `str` | required | Skill library path inside the pod. |
| `nixagent.paperclip.brain.skillsHostPath` | `str` | required | Skill library path on the node. |
| `nixagent.paperclip.brain.claudeInstructions` | `nullOr lines` | `null` | Contents of the pod's `~/.claude/CLAUDE.md`. |
| `nixagent.paperclip.brain.claudeMemoryDir` | `nullOr str` | `null` | Directory linked as auto-memory in the pod. |
| `nixagent.paperclip.brain.codexInstructions` | `nullOr lines` | `null` | Contents of the pod's `~/.codex/AGENTS.md`. |
| `nixagent.paperclip.claudeSettings` | `attrsOf anything` | `{}` | Contents of `~/.claude/settings.json`. |
| `nixagent.paperclip.opencodeConfig` | `nullOr (attrsOf anything)` | `null` | Contents of `~/.config/opencode/opencode.json`. |
| `nixagent.paperclip.gitconfig` | `nullOr lines` | `null` | Contents of `~/.gitconfig`. |
| `nixagent.paperclip.clis.grokVersion` | `nullOr str` | `null` | Install `@xai-official/grok` at this version into the home. |
| `nixagent.paperclip.agentDefaults` | `attrsOf (attrsOf anything)` | `{ claude_local = { engine = "cli"; }; }` | Adapter settings enforced on every agent of an adapter type. |
| `nixagent.paperclip.quotaFailover.switchAt` | `ints.between 1 100` | `90` | Switch an agent to its fallback when its provider's busiest quota window reaches this percentage. |
| `nixagent.paperclip.quotaFailover.switchBackBelow` | `ints.between 0 100` | `60` | Switch back once the primary provider's busiest window is below this percentage. |
| `nixagent.paperclip.reconciler.enable` | `bool` | `true` | Run the reconciler sidecar. |
| `nixagent.paperclip.reconciler.mode` | `enum [ "report" "enforce" ]` | `"report"` | Report intended changes only, or enforce them. |
| `nixagent.paperclip.reconciler.interval` | `ints.positive` | `300` | Seconds between reconciler passes. |
| `nixagent.paperclip.reconciler.boardSecret.name` | `str` | required | Secret holding the board API key. |
| `nixagent.paperclip.reconciler.boardSecret.key` | `str` | `"PAPERCLIP_BOARD_TOKEN"` | Key within that secret. |
| `nixagent.paperclip.reconciler.secretEnv` | `attrsOf (submodule { name = str; key = str; })` | `{}` | Reconciler-only environment from secrets. |
| `nixagent.paperclip.reconciler.attention.company` | `nullOr str` | `null` | Company key whose board receives attention issues, or `null` for none. |
| `nixagent.paperclip.reconciler.attention.commitAgent` | `nullOr str` | `null` | Agent key assigned to commit skill changes. |
| `nixagent.paperclip.reconciler.attention.declarationHint` | `str` | `"the file that declares nixagent.paperclip"` | Where the commit agent records a new company's id. |
| `nixagent.paperclip.reconciler.attention.commitCommand` | `str` | `"git -C <library> add -A . && git -C <library> commit -m <message>"` | How the assigned agent commits the library. |
| `nixagent.paperclip.companies` | `attrsOf companyType` | `{}` | Declared companies, keyed by name. |

#### `companyType` (`nixagent.paperclip.companies.<name>`)

| Option | Type | Default | Purpose |
|---|---|---|---|
| `.id` | `nullOr str` | `null` | Paperclip company id; a company declared without one is created and matched by name. |
| `.name` | `str` | required | Company display name. |
| `.description` | `nullOr str` | `null` | Company description. |
| `.issuePrefix` | `nullOr (strMatching "[A-Z]{1,3}")` | `null` | Issue prefix used when the reconciler creates the company. |
| `.requireBoardApprovalForNewAgents` | `bool` | `true` | Require board approval for new agents. |
| `.agents` | `attrsOf agentType` | `{}` | Declared agents. |
| `.connections` | `attrsOf connectionType` | `{}` | Declared API-key tool connections. |
| `.projects` | `attrsOf projectType` | `{}` | Declared projects. |
| `.secrets` | `attrsOf secretType` | `{}` | Declared company secrets. |

#### `agentType` (`nixagent.paperclip.companies.<name>.agents.<name>`)

| Option | Type | Default | Purpose |
|---|---|---|---|
| `.name` | `str` | required | Display name; the reconciler matches agents by it. |
| `.title` | `nullOr str` | `null` | Agent title. |
| `.role` | `str` | `"general"` | Paperclip role. |
| `.reportsTo` | `nullOr str` | `null` | Key of the managing agent, or `null` for the board. |
| `.adapterType` | `enum [ "claude_local" "codex_local" "opencode_local" "grok_local" "gemini_local" "cursor_local" "pi_local" "kimi_local" ]` | required | Primary adapter. |
| `.adapterConfig` | `attrsOf anything` | `{}` | Adapter settings kept by the reconciler. |
| `.instructions` | `lines` | required | The agent's `AGENTS.md`. |
| `.desiredSkills` | `listOf str` | `[ "paperclipai/paperclip/paperclip" ]` | Paperclip-library skills attached to the agent. |
| `.permissions` | `attrsOf bool` | `{}` | Agent permissions. |
| `.heartbeat` | `attrsOf anything` | `{ enabled = false; wakeOnDemand = true; }` | Heartbeat settings. |
| `.fallback` | `nullOr (submodule { adapterType = enum [...]; adapterConfig = attrsOf anything; })` | `null` | Adapter used while the primary provider's quota is scarce. |

The `fallback` submodule accepts `.adapterType` (the same eight-value enum as `adapterType`,
required) and `.adapterConfig` (`attrsOf anything`, default `{}`).

#### `connectionType` (`nixagent.paperclip.companies.<name>.connections.<name>`)

| Option | Type | Default | Purpose |
|---|---|---|---|
| `.name` | `str` | required | Display name; matched by the reconciler. |
| `.gallery` | `str` | required | Paperclip tool-gallery key. |
| `.method` | `str` | required | Gallery app's API-key connection method. |
| `.credentialEnv` | `str` | required | Reconciler environment variable holding the credential. |
| `.credentialField` | `str` | `"credentials.authorization"` | Field the credential is written to. |

#### `projectType` (`nixagent.paperclip.companies.<name>.projects.<name>`)

| Option | Type | Default | Purpose |
|---|---|---|---|
| `.name` | `str` | required | Display name; matched by the reconciler. |
| `.description` | `nullOr str` | `null` | Project description. |
| `.repoUrl` | `str` | required | Repository cloned on demand by Paperclip. |
| `.defaultRef` | `str` | `"main"` | Default git ref. |
| `.lead` | `nullOr str` | `null` | Key of the lead agent in the same company. |
| `.isolated` | `bool` | `true` | Give every task its own git worktree and branch. |

#### `secretType` (`nixagent.paperclip.companies.<name>.secrets.<name>`)

| Option | Type | Default | Purpose |
|---|---|---|---|
| `.env` | `str` | required | Reconciler environment variable holding the value. |
| `.description` | `str` | `""` | Description shown in Paperclip. |

## Minimal usage

The flake does not take a family repository as an input; it reads `pkgs`, `config` and `lib` from
whichever evaluation imports its modules.

Home-manager plane (works on NixOS and on any host with home-manager):

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    home-manager.url = "github:nix-community/home-manager";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";
    nixagent.url = "github:example/nixagent";
  };

  outputs = { nixpkgs, home-manager, nixagent, ... }:
    let system = "x86_64-linux";
    in {
      homeConfigurations."host-a" = home-manager.lib.homeManagerConfiguration {
        pkgs = nixpkgs.legacyPackages.${system};
        modules = [
          nixagent.homeManagerModules.nixagent
          {
            nixagent.home.upstream = [
              "claude-code"
              "deepseek-harness"
              "grok-build"
              "muse-code"
              "omp"
              "openai-codex"
              "opencode"
              "qwen-code"
            ];
            nixagent.home.extraPath = map (p: "${p}/bin") (with nixpkgs.legacyPackages.${system};
              [ curl bash coreutils gnutar gzip unzip ]);
          }
        ];
      };
    };
}
```

If a selected entry's artifact needs the FHS dynamic loader (the catalogue's
`needsDynamicLoader`), the host must configure `programs.nix-ld` with `programs.nix-ld.libraries`
populated; merely enabling it installs a stub that refuses to load anything.

Distro plane with system-manager (the module publishes lists; the host wires them):

```nix
{
  imports = [ nixagent.systemManagerModules.default ];

  nixagent.cli = [ "claude-code" "opencode" ];
  nixagent.desktop = [ "chatgpt-desktop" ];
  nixagent.distro = "arch";

  nixarch.packages.pacman = config.nixagent.archPackages ++ config.nixagent.runtimeArchPackages;
  nixarch.packages.aur = config.nixagent.aurPackages;
}
```

Brain, on the home-manager plane:

```nix
{
  imports = [ nixagent.homeManagerModules.brain ];

  nixagent.brain = {
    enable = true;
    skills = "/home/user/brain/skills";
    claude.instructions = "@~/brain/AGENTS.md";
    claude.memoryDir = "/home/user/brain/memory/$(uname -n)";
    codex.instructions = builtins.readFile ./codex-agents.md;
    refresh = "5min";
  };
}
```

Containers without home-manager can call the same snippets through `lib.brain`, for example
`(nixagent.lib.brain).all { home = "/home/user"; skills = "/home/user/brain/skills"; }`.

Paperclip, through nixidy:

```nix
{
  imports = [ nixagent.nixidyModules.paperclip ];

  nixagent.paperclip = {
    enable = true;
    namespace = "agents";
    image = "registry.example.org/paperclip@sha256:...";
    host = "paperclip.example.org";
    runAsUser = 1000;
    runAsGroup = 1000;
    home.hostPath = "/srv/paperclip";
    brain = {
      root = "/home/user/brain";
      hostPath = "/srv/brain";
      skills = "/home/user/brain/skills";
      skillsHostPath = "/srv/brain/skills";
    };
    reconciler.boardSecret.name = "paperclip-board";
  };
}
```

`examples/paperclip/values.nix` contains a complete set of placeholder values.

## Delivery planes

The catalogue (`lib/agents.nix`) has two groups, `cli` and `desktop`. Each entry records its
plain-Arch package name, command, AUR status, optional derivative repository overrides, runtime
prerequisites, and an `upstream` record. `nixpkgs` is always `null`.

Two delivery planes are available, chosen per host:

- **Distro plane** (`modules/nixagent.nix`, system-manager). Resolves a selection into
  `archPackages`, `runtimeArchPackages` and `aurPackages`. It installs nothing; a host's own
  package reconciler consumes the lists.
- **Upstream plane** (`modules/home.nix`, home-manager). Runs each selected tool's vendor-supported
  delivery once, when the tool is absent, and publishes the install directory on
  `home.sessionPath`. Installer entries download the vendor script to a file, verify the resulting
  command exists, is executable and answers `--version`, and never pin a version. The one `npx`
  entry (DeepSeek Harness) creates an unversioned dispatcher around the vendor-documented package
  and leaves the payload to npm.

The installer implementation is `lib/install-upstream.sh`, inlined verbatim into the activation
script. It probes the installed path with `test -x` and skips the install when it is present, so a
self-updated tool is not overwritten. Failure handling is controlled by
`nixagent.home.onInstallFailure`. A failed installer delivery removes the expected path so a later
activation can notice and repair it.

Nix may supply runtime ground for a vendor binary (for example `bubblewrap` for `openai-codex`, or
Node and pnpm for `deepseek-harness`); it never installs the client itself on this plane.

## Checks and tests

`checks.<system>` is defined for `x86_64-linux` and `aarch64-linux`.

| Check | What it verifies |
|---|---|
| `agents-eval` | Evaluates `modules/nixagent.nix` with `lib.evalModules`. Asserts the catalogue shape, that every entry carries `nixpkgs = null`, that each catalogue group has a matching option, that every selection lands on exactly one of `archPackages`/`aurPackages` on both distro settings, the distro-dependent entries and package-name overrides, the package/command mapping, the `upstream` field shape, and the declared runtime prerequisites. |
| `home-eval` | Evaluates `modules/home.nix` against a stub of the home-manager options it writes. Asserts the rendered calls, dry-run hook, per-entry flags, loader flag, environment variables, `--needs`, timeouts, path publication, failure mode, that the selection type refuses entries without an upstream path, and that no client payload, version or store path is written to `home.packages`/`home.file`. |
| `upstream-install` | Shellchecks `lib/install-upstream.sh` and the harness, then runs the real function against stubbed `curl` and `npx` programs. Covers installation when absent, idempotency with the network stubbed to fail, download and HTML-error failures, non-zero installer exits, an installer that exits 0 having installed nothing, a binary that cannot start, warn versus abort, malformed calls, argument and environment passing, the loader and `--needs` preflights, and both npx paths. |
| `brain-links` | Runs `lib/brain.nix` against a scratch home. Asserts that every library skill is linked into both skill folders, tool-owned content and real directories are untouched, instructions are written without following a leftover symlink, deleted-skill links are pruned, Codex's duplicate links are removed, and a second run changes nothing. |
| `brain-home-eval` | Evaluates `modules/brain-home.nix` against a home-manager stub. Asserts the disabled state, the activation step names and ordering, the link commands, and the default and disabled refresh timer. |
| `cfetch-home-eval` | Evaluates `modules/cfetch-home.nix` against a home-manager stub. Asserts the disabled state, registration ordering, the daemon pre-start and binary-replacement repair units, custom binary paths, and that disabling registration removes both activation and service paths. |
| `paperclip-reconciler` | Compiles the Python files in `modules/paperclip` and asserts the reconciler's manager-first agent ordering, cycle detection, and quota-failover adapter selection. |
| `paperclip-renders` | Renders `modules/paperclip` with `examples/paperclip/values.nix` through `nixidy.lib.mkEnv`. |

Run them with:

```sh
nix flake check
```

`nix flake check --no-build` evaluates the checks without building them, so the two checks that run
programs (`upstream-install` and `paperclip-reconciler`) do not execute their behavioural
assertions in that mode.

The catalogue's live facts (repository membership, AUR versions, installer URLs and npm tags) are
not verified by `nix flake check`; `experiments/verify-package-names.sh` is the hand-run script for
those.

## Integration with sibling repositories

This repository takes `nixpkgs` and `nixidy` as flake inputs. Neither is a family repository, and
no sibling `nix*` repository's `flake.nix` lists this repository as an input.

Within the family, the distro-plane module documents the intended wiring into a host's package
reconciler, using `nixarch.packages.pacman` and `nixarch.packages.aur` as shown above. The cfetch
NixOS plane is provided by cfetch's own flake to the consumer; this repository exports only the
package-name and per-user wiring modules. The `nixidyModules.paperclip` output is consumed by a
nixidy evaluation.

## Repository layout

| Path | Purpose |
|---|---|
| `flake.nix` | Flake inputs and outputs listed above. |
| `pkgs/orca-ide.nix` | The Orca IDE package. |
| `lib/agents.nix` | The catalogue: one entry per client with its package name, command, AUR status, runtime prerequisites and upstream delivery record. |
| `lib/brain.nix` | POSIX shell snippets that link one knowledge store and skill library into agent-client homes. |
| `lib/install-upstream.sh` | The upstream plane's shell implementation: installer and npx delivery functions, inlined into the activation script and executed by the install check. |
| `modules/nixagent.nix` | Distro plane: options, catalogue resolution, and the published package lists and binary map. |
| `modules/home.nix` | Upstream plane: options, the single activation entry, `home.sessionPath`, and published binary/path/prefix values. |
| `modules/brain-home.nix` | Home-manager brain wiring and refresh timer. |
| `modules/cfetch.nix` | System-plane cfetch package name. |
| `modules/cfetch-home.nix` | Home-plane cfetch config, daemon, registration and binary-watch units. |
| `modules/paperclip/` | Nixidy module (rendering and options) and the Python reconciler. |
| `checks/` | Check files for the eval and behaviour suites, plus the installer harness; the two Paperclip checks are defined inline in `flake.nix`. |
| `examples/paperclip/values.nix` | Placeholder values used by `paperclip-renders`. |
| `experiments/verify-package-names.sh` | Hand-run verification of package names, AUR state, installer URLs and npx packages. |
| `studies/` | Written-up findings that changed a decision in this repository. |
| `.ci/` | CI job selection and the cached check runner. |

## Licence

Outbound licence is `MIT OR Apache-2.0`. See `LICENSE-MIT` and `LICENSE-APACHE`; every source file carries `SPDX-License-Identifier: MIT OR Apache-2.0`.
