# SPDX-License-Identifier: MIT OR Apache-2.0
#
# nixagent.tools -- the agent tooling WE write, installed from its published releases: `cant`
# (the Anthropic API: creditrun), `clcd` (around Claude Code: clcd, fla-worker, fla-run) and `cocd`
# (around opencode: opencode-run).
#
# THE CONTRACT. Each tool's own repository builds and publishes a release when it ships: one tarball
# per platform, `<name>-<version>-linux-x86_64.tar.gz`, under `v<version>`. This module fetches that
# file by version and hash (../lib/fetchrelease.nix: the Nix daemon's builtin fetcher, so a private
# release is read with the daemon's netrc credential) and only unpacks it and wraps its commands.
# Nothing is compiled here and nothing is resolved: the hash is the whole identity of what runs.
# The consumer gives the versions, the hashes, the forge and every private value (the pots of
# `cant`, environment such as endpoints); this repository holds none.
#
# Unpacked as is (no patchelf, no strip: the cant bundle carries native wheels and a vendor binary),
# so the releases target a host with a regular /lib64 loader (an Arch-family seat), not NixOS.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nixagent.tools;
  fetchrelease = import ../lib/fetchrelease.nix;
  inherit (lib) mkOption mkEnableOption types;

  # Tools on PATH are wrapped with these runtime tools at the END of PATH: the host's own come first,
  # nixpkgs only fills what the host lacks.
  runtime = {
    cant = [ pkgs.sops ];
    clcd = with pkgs; [
      bash
      coreutils
      curl
      jq
      sops
      tmux
      python3
      openssh
      gnugrep
      procps
    ];
    cocd = with pkgs; [
      bash
      coreutils
      gnugrep
      procps
      util-linux
    ];
  };

  releaseOptions = name: {
    enable = mkEnableOption "the ${name} tools from their release";
    version = mkOption {
      type = types.strMatching "[0-9]+\\.[0-9]+\\.[0-9]+";
      example = "0.1.0";
      description = "The released version (the tag is v<version>).";
    };
    hash = mkOption {
      type = types.str;
      example = "sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=";
      description = "SRI hash of `${name}-<version>-linux-x86_64.tar.gz` (the release's SHA256SUMS, converted with `nix hash convert`).";
    };
    environment = mkOption {
      type = types.attrsOf types.str;
      default = { };
      example = {
        FLA_BASE_URL = "https://pool.example.org";
      };
      description = "Defaults set in every wrapped command's environment (the caller's own value wins).";
    };
    package = mkOption {
      type = types.package;
      readOnly = true;
      description = "The unpacked release with its wrapped commands (bin/), for consumers that wrap further.";
    };
  };

  release =
    name: t: extraEnv:
    let
      file = "${name}-${t.version}-linux-x86_64.tar.gz";
      env = t.environment // extraEnv;
      flags = lib.concatStringsSep " " (
        [ "--suffix PATH : ${lib.escapeShellArg (lib.makeBinPath runtime.${name})}" ]
        ++ lib.mapAttrsToList (k: v: "--set-default ${lib.escapeShellArg k} ${lib.escapeShellArg v}") env
      );
    in
    pkgs.stdenvNoCC.mkDerivation {
      pname = name;
      inherit (t) version;
      src = fetchrelease {
        name = file;
        url = "${cfg.forge}/${cfg.owner}/${name}/releases/download/v${t.version}/${file}";
        inherit (t) hash;
      };
      nativeBuildInputs = [ pkgs.makeWrapper ];
      dontConfigure = true;
      dontBuild = true;
      dontFixup = true;
      installPhase = ''
        runHook preInstall
        mkdir -p "$out/share/${name}" "$out/bin"
        cp -R . "$out/share/${name}/"
        for f in "$out/share/${name}/bin/"*; do
          makeWrapper "$f" "$out/bin/$(basename "$f")" ${flags}
        done
        runHook postInstall
      '';
      meta.platforms = [ "x86_64-linux" ];
    };

  potType = types.submodule {
    options = {
      secretsFile = mkOption {
        type = types.str;
        description = "Absolute path of the sops file that holds the key.";
      };
      field = mkOption {
        type = types.str;
        description = "The field of that file that holds the key.";
      };
      workspace = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "Workspace id for a key that is not tied to one workspace (sent as anthropic-workspace-id).";
      };
    };
  };

  enabled = lib.filter (n: cfg.${n}.enable) [
    "cant"
    "clcd"
    "cocd"
  ];
in
{
  options.nixagent.tools = {
    forge = mkOption {
      type = types.str;
      example = "https://forge.example.org";
      description = "Base URL of the forge that publishes the releases.";
    };
    owner = mkOption {
      type = types.str;
      example = "example-org";
      description = "Owner (organisation) of the three tool repositories on that forge.";
    };
    cant = releaseOptions "cant" // {
      python = mkOption {
        type = types.package;
        default = pkgs.python314;
        defaultText = lib.literalExpression "pkgs.python314";
        description = "The CPython the release was built for (the launcher refuses another minor version).";
      };
      defaultPot = mkOption {
        type = types.str;
        description = "The pot `creditrun` bills when --org is not given.";
      };
      pots = mkOption {
        type = types.attrsOf potType;
        default = { };
        description = "The pots `creditrun --org` chooses from: where each key is kept, never the key.";
      };
    };
    clcd = releaseOptions "clcd";
    cocd = releaseOptions "cocd";
  };

  config = lib.mkIf (enabled != [ ]) (
    lib.mkMerge [
      {
        nixagent.tools.cant.package = release "cant" cfg.cant {
          CANT_PYTHON = "${cfg.cant.python}/bin/python3";
        };
        nixagent.tools.clcd.package = release "clcd" cfg.clcd { };
        nixagent.tools.cocd.package = release "cocd" cfg.cocd { };
        home.packages = map (n: cfg.${n}.package) enabled;
      }
      (lib.mkIf cfg.cant.enable {
        assertions = [
          {
            assertion = cfg.cant.pots ? ${cfg.cant.defaultPot};
            message = "nixagent.tools.cant.defaultPot must name one of nixagent.tools.cant.pots";
          }
          {
            assertion = lib.all (p: lib.hasPrefix "/" p.secretsFile) (lib.attrValues cfg.cant.pots);
            message = "nixagent.tools.cant.pots: secretsFile must be an absolute path";
          }
        ];
        xdg.configFile."cant/pots.json".text = builtins.toJSON {
          default = cfg.cant.defaultPot;
          pots = lib.mapAttrs (_: p: {
            secrets_file = p.secretsFile;
            inherit (p) field workspace;
          }) cfg.cant.pots;
        };
      })
    ]
  );
}
