# SPDX-License-Identifier: MIT OR Apache-2.0
# pkgs/orca-ide.nix
#
# Orca, the agent development environment for parallel coding agents, wrapped from the vendor's
# AppImage release (github.com/stablyai/orca). Bump: change `version` and `hash` together
# (`nix hash file --type sha256 --sri <AppImage>`).
{
  lib,
  appimageTools,
  fetchurl,
}:
let
  pname = "orca-ide";
  version = "1.4.197";

  src = fetchurl {
    url = "https://github.com/stablyai/orca/releases/download/v${version}/orca-linux.AppImage";
    hash = "sha256-S8hGLRUf8BD6pUxka7FtzFR0v2ZO7V7FAoGC15kmQWs=";
  };

  contents = appimageTools.extract { inherit pname version src; };
in
appimageTools.wrapType2 {
  inherit pname version src;

  # Orca's AppImage carries Electron's ordinary desktop dependencies. These are the additional
  # host tools its Linux automation and headless-browser paths intentionally execute at runtime;
  # they mirror the dependencies declared by the vendor's Debian package rather than relying on
  # unrelated packages in the NixOS system profile.
  extraPkgs =
    pkgs: with pkgs; [
      at-spi2-core
      python3
      python3Packages.pygobject3
      xclip
      xdotool
      xorg-server
    ];

  extraInstallCommands = ''
    install -Dm444 ${contents}/orca-ide.desktop \
      $out/share/applications/orca-ide.desktop
    substituteInPlace $out/share/applications/orca-ide.desktop \
      --replace-fail 'Exec=AppRun' 'Exec=orca-ide'

    if [ -d ${contents}/usr/share/icons ]; then
      mkdir -p $out/share/icons
      cp -r ${contents}/usr/share/icons/* $out/share/icons/
    fi
  '';

  meta = {
    description = "Agent Development Environment for parallel coding agents";
    homepage = "https://www.onorca.dev/";
    license = lib.licenses.mit;
    mainProgram = "orca-ide";
    platforms = [ "x86_64-linux" ];
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
  };
}
