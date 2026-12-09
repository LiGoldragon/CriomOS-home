{ pkgs, release, rustOverlay }:
let
  inherit (pkgs) lib;
  app = import ./desktop-app.nix { inherit pkgs release rustOverlay; };
  asset = release.assets.${pkgs.stdenv.hostPlatform.system};
  mimeTypeEntry = "MimeType=${lib.concatStringsSep ";" release.desktopMimeTypes};";
in
pkgs.stdenvNoCC.mkDerivation {
  pname = release.launcher;
  inherit (release) version;
  src = pkgs.fetchurl {
    url = "${release.upstream}/releases/download/v${release.version}/${asset.file}";
    inherit (asset) hash;
  };
  nativeBuildInputs = with pkgs; [
    autoPatchelfHook
    dpkg
    wrapGAppsHook3
  ];
  buildInputs = with pkgs; [
    cairo
    gdk-pixbuf
    glib
    glib-networking
    gsettings-desktop-schemas
    gtk3
    libsoup_3
    sqlite
    stdenv.cc.cc.lib
    webkitgtk_4_1
    gst_all_1.gst-libav
    gst_all_1.gst-plugins-base
    gst_all_1.gst-plugins-good
  ];

  dontWrapGApps = true;
  sourceRoot = ".";
  unpackPhase = "dpkg-deb -x \"$src\" .";
  installPhase = ''
    runHook preInstall

    # Keep usr/{bin,lib} relative to each other for Tauri's resource_dir().
    # Tauri embeds the patched web UI in the rebuilt executable. The signed
    # release's Linux asset still supplies the icons, desktop entry and sidecars.
    install -Dm755 "${app}/bin/${release.upstreamExecutable}" "$out/bin/${release.upstreamExecutable}"
    mkdir -p "$out/lib" "$out/share"
    cp -a "usr/lib/${release.payloadDirectory}" "$out/lib/"
    cp -a usr/share/{applications,icons} "$out/share/"
    entry="$out/share/applications/${release.desktopEntry}"
    substituteInPlace "$entry" \
      --replace-fail "Exec=${release.upstreamExecutable}" "Exec=$out/bin/${release.launcher} %u"
    # Use the same handler types as the Home association.
    if grep -q '^MimeType=' "$entry"; then
      sed -i 's|^MimeType=.*|${mimeTypeEntry}|' "$entry"
    else
      printf '%s\n' ${lib.escapeShellArg mimeTypeEntry} >> "$entry"
    fi

    runHook postInstall
  '';
  preFixup = ''
    mv "$out/bin/${release.upstreamExecutable}" "$out/bin/.${release.upstreamExecutable}"
    makeWrapper "$out/bin/.${release.upstreamExecutable}" "$out/bin/${release.launcher}" \
      "''${gappsWrapperArgs[@]}"
    ln -s "../lib/${release.payloadDirectory}/bin/${release.bundledCli}" "$out/bin/${release.bundledCli}"
  '';
  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    test -x "$out/bin/${release.launcher}"
    entry="$out/share/applications/${release.desktopEntry}"
    grep -Fx "Exec=$out/bin/${release.launcher} %u" "$entry"
    grep -Fx ${lib.escapeShellArg mimeTypeEntry} "$entry"
    for sidecar in ${lib.escapeShellArgs release.appSidecars}; do
      test -x "$out/lib/${release.payloadDirectory}/bin/$sidecar"
    done
    export HOME="$TMPDIR"
    "$out/bin/${release.bundledCli}" --help | grep -F "Usage: ${release.bundledCli} "
    runHook postInstallCheck
  '';
  meta = {
    description = "Buzz desktop and its bundled command-line client";
    homepage = release.upstream;
    license = lib.licenses.asl20;
    mainProgram = release.launcher;
    platforms = builtins.attrNames release.assets;
  };
}
