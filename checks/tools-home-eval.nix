# SPDX-License-Identifier: MIT OR Apache-2.0
# Evaluates ../modules/tools-home.nix against the small Home Manager surface it writes: nothing
# when no tool is enabled; the release URL and hash the consumer gave; the pots settings file of
# cant (names where a key is kept, never a key); only enabled tools on PATH. Evaluation only: the
# releases are never fetched here.
{
  pkgs,
  lib ? pkgs.lib,
}:
let
  any = lib.mkOption {
    type = lib.types.attrsOf lib.types.anything;
    default = { };
  };
  homeSurfaceStub = { lib, ... }: {
    options = {
      xdg.configFile = any;
      home.packages = lib.mkOption {
        type = lib.types.listOf lib.types.package;
        default = [ ];
      };
      assertions = lib.mkOption {
        type = lib.types.listOf lib.types.anything;
        default = [ ];
      };
    };
  };
  hash = "sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=";
  evalWith =
    selection:
    (lib.evalModules {
      modules = [
        homeSurfaceStub
        ../modules/tools-home.nix
        {
          _module.args.pkgs = pkgs;
          nixagent.tools = {
            forge = "https://forge.example.org";
            owner = "example-org";
          }
          // selection;
        }
      ];
    }).config;
  none = evalWith { };
  all = evalWith {
    cant = {
      enable = true;
      version = "0.1.0";
      inherit hash;
      defaultPot = "main";
      pots.main = {
        secretsFile = "/keys/a.yml";
        field = "api_key";
      };
      pots.org = {
        secretsFile = "/keys/a.yml";
        field = "org_key";
        workspace = "wrkspc_example";
      };
    };
    clcd = {
      enable = true;
      version = "0.2.0";
      inherit hash;
      environment.FLA_BASE_URL = "https://pool.example.org";
    };
  };
  badDefault = evalWith {
    cant = {
      enable = true;
      version = "0.1.0";
      inherit hash;
      defaultPot = "missing";
      pots.main = {
        secretsFile = "/keys/a.yml";
        field = "k";
      };
    };
  };
  pots = builtins.fromJSON all.xdg.configFile."cant/pots.json".text;
  names = map (p: p.pname) all.home.packages;
  results = {
    "no tool enabled writes nothing" = none.xdg.configFile == { } && none.home.packages == [ ];
    "only enabled tools reach PATH" =
      names == [
        "cant"
        "clcd"
      ];
    "the release URL is forge/owner/name/releases/download/v<version>/<file>" =
      all.nixagent.tools.cant.package.src.url
      == "https://forge.example.org/example-org/cant/releases/download/v0.1.0/cant-0.1.0-linux-x86_64.tar.gz"
      &&
        all.nixagent.tools.clcd.package.src.url
        == "https://forge.example.org/example-org/clcd/releases/download/v0.2.0/clcd-0.2.0-linux-x86_64.tar.gz";
    "the release is fixed-output on the given hash" =
      all.nixagent.tools.cant.package.src.outputHash == hash;
    "the pots file names sops file, field and workspace" =
      pots == {
        default = "main";
        pots = {
          main = {
            secrets_file = "/keys/a.yml";
            field = "api_key";
            workspace = null;
          };
          org = {
            secrets_file = "/keys/a.yml";
            field = "org_key";
            workspace = "wrkspc_example";
          };
        };
      };
    "cant runs on the pinned CPython; clcd gets the consumer's environment" =
      lib.hasInfix "CANT_PYTHON" all.nixagent.tools.cant.package.installPhase
      && lib.hasInfix "FLA_BASE_URL" all.nixagent.tools.clcd.package.installPhase
      && !(lib.hasInfix "FLA_BASE_URL" all.nixagent.tools.cant.package.installPhase);
    "a default pot that is not a pot fails an assertion" =
      lib.any (a: !a.assertion) badDefault.assertions && lib.all (a: a.assertion) all.assertions;
  };
  failed = lib.attrNames (lib.filterAttrs (_: passed: !passed) results);
in
if failed == [ ] then
  pkgs.emptyFile
else
  throw ''
    nixagent: tools-home-eval check failed. Failing assertions:
    ${lib.concatMapStringsSep "\n" (failure: "  - ${failure}") failed}
  ''
