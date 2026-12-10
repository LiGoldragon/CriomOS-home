# The package's gate for the label-separation routine its main-view preload
# carries: the package's own Electron, sandboxed, loads that preload on the
# first-party origin, renders every fixture with the Mermaid release claude.ai
# serves at each gate width, and passes only when no edge labels overlap, every
# arrow is unchanged, and clear or non-flowchart charts are left as drawn.
{ inputs, pkgs, ... }:
let
  gate = builtins.fromJSON (builtins.readFile ./gate.json);
  ownedAgentPackages = import ../../lib/owned-agent-packages.nix { inherit inputs pkgs; };
  claudeDesktopPackage = ownedAgentPackages.claudeDesktopPackage;
  mermaidRelease = pkgs.fetchurl { inherit (gate.mermaidRelease) url hash; };
  # Labels are measured in a real font, as on a desktop.
  fonts = pkgs.makeFontsConf { fontDirectories = [ pkgs.dejavu_fonts ]; };
in
pkgs.runCommand "claude-desktop-label-separation"
  {
    nativeBuildInputs = [
      pkgs.asar
      pkgs.coreutils
      pkgs.gnutar
      pkgs.gzip
      pkgs.xvfb
    ];
  }
  ''
    set -eu
    desktop=${claudeDesktopPackage}/lib/claude-desktop

    # The preload under test is the one the package ships.
    asar extract "$desktop/resources/app.asar" "$TMPDIR/shipped"
    tar -xzf ${mermaidRelease} -C "$TMPDIR"

    # The same Electron, its app replaced by the gate.
    electron="$TMPDIR/electron"
    mkdir -p "$electron/resources" "$TMPDIR/gate-app"
    for entry in "$desktop"/*; do
      case "$(basename "$entry")" in
        resources|claude-desktop) ;;
        *) ln -s "$entry" "$electron/" ;;
      esac
    done
    cp "$desktop/claude-desktop" "$electron/claude-desktop"
    for entry in "$desktop"/resources/*; do
      case "$(basename "$entry")" in
        app.asar|app.asar.unpacked) ;;
        *) ln -s "$entry" "$electron/resources/" ;;
      esac
    done
    cp ${./gate.cjs} "$TMPDIR/gate-app/gate.cjs"
    echo '{"name":"claude-desktop-label-separation","main":"gate.cjs"}' > "$TMPDIR/gate-app/package.json"
    asar pack "$TMPDIR/gate-app" "$electron/resources/app.asar"

    Xvfb :99 -screen 0 ${toString gate.window.width}x${toString gate.window.height}x24 -nolisten tcp &
    xvfb_pid=$!
    trap 'kill "$xvfb_pid" 2>/dev/null || true' EXIT
    for attempt in $(seq 1 50); do
      test -S /tmp/.X11-unix/X99 && break
      sleep 0.1
    done
    test -S /tmp/.X11-unix/X99

    mkdir -p "$TMPDIR/home" "$out"
    status=0
    env DISPLAY=:99 \
      HOME="$TMPDIR/home" \
      XDG_CONFIG_HOME="$TMPDIR/home/.config" \
      FONTCONFIG_FILE=${fonts} \
      LD_LIBRARY_PATH="$desktop" \
      CRIOMOS_LABEL_GATE=${./gate.json} \
      CRIOMOS_LABEL_SEPARATION=${../../owned-agents/claude-desktop/label-separation.json} \
      CRIOMOS_LABEL_FIXTURES=${./fixtures} \
      CRIOMOS_LABEL_MERMAID="$TMPDIR/${gate.mermaidRelease.script}" \
      CRIOMOS_LABEL_PAGE=${./page.js} \
      CRIOMOS_LABEL_PRELOAD="$TMPDIR/shipped/.vite/build/mainView.js" \
      CRIOMOS_LABEL_RESULT="$out/result.json" \
      timeout --kill-after=5s ${toString gate.timeoutSeconds}s \
      "$electron/claude-desktop" --disable-gpu || status=$?
    test -s "$out/result.json" && cat "$out/result.json" | head -c 400 && echo
    exit "$status"
  ''
