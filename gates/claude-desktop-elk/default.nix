# Run the package Electron and extracted main-view preload, with no
# account or network. The offline page stands in for the vendor component.
{ inputs, pkgs, ... }:
let
  gate = builtins.fromJSON (builtins.readFile ./gate.json);
  claude = ../../owned-agents/claude-desktop;
  owned = import ../../lib/owned-agent-packages.nix { inherit inputs pkgs; };
  package = owned.claudeDesktopPackage;
  lock = builtins.fromJSON (builtins.readFile (claude + "/diagram-engine/package-lock.json"));
  mermaid = lock.packages."node_modules/mermaid";
  nativeMermaid = pkgs.fetchurl {
    url = mermaid.resolved;
    hash = mermaid.integrity;
  };
  fonts = pkgs.makeFontsConf { fontDirectories = [ pkgs.liberation_ttf ]; };
in
pkgs.runCommand "claude-desktop-elk"
  {
    nativeBuildInputs = [
      pkgs.asar
      pkgs.coreutils
      pkgs.gnutar
      pkgs.gzip
      pkgs.nodejs
      pkgs.xvfb
    ];
  }
  ''
    set -eu
    desktop=${package}/lib/claude-desktop
    engine=${package.diagramEngine}/flowchart-elk.js
    gate_dir="$TMPDIR/elk-gate"
    electron="$gate_dir/electron"
    mkdir -p "$electron/resources" "$gate_dir/gate-app" "$gate_dir/home" "$out"
    asar extract "$desktop/resources/app.asar" "$gate_dir/shipped"
    tar -xzf ${nativeMermaid} -C "$gate_dir"

    node ${./prepare.cjs} "$gate_dir" ${package.diagramSettings} ${./gate.json} \
      ${package.diagramPreload} ${package.diagramMain} "$engine" \
      ${claude + "/compose-preload.cjs"} ${claude + "/compose-main.cjs"} \
      ${claude + "/diagram-loader.js"} ${claude + "/diagram-routine.js"} \
      ${claude + "/diagram-main.cjs"} ${claude + "/diagram-worker.js"} ${claude + "/diagram-svg.js"} \
      ${claude + "/diagram-words.js"} \
      ${claude + "/diagram-looks.cjs"} ${claude + "/diagram-looks.json"} \
      ${claude + "/diagram-links.js"} ${claude + "/diagram-marks.js"}
    cp ${package.diagramEngine}/bundle.json "$out/bundle.json"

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
    cp ${./gate.cjs} "$gate_dir/gate-app/gate.cjs"
    cp ${./popout.cjs} "$gate_dir/gate-app/popout.cjs"
    printf '%s\n' 'require(process.env.ELK_POPOUT_PHASE ? "./popout.cjs" : "./gate.cjs");' > "$gate_dir/gate-app/index.cjs"
    echo '{"name":"claude-desktop-elk","main":"index.cjs"}' > "$gate_dir/gate-app/package.json"
    asar pack "$gate_dir/gate-app" "$electron/resources/app.asar"

    Xvfb -displayfd 3 -screen 0 ${toString gate.window.width}x${toString gate.window.height}x24 \
      -nolisten tcp 3>"$gate_dir/display" &
    server=$!
    trap 'kill "$server" 2>/dev/null || true' EXIT
    for attempt in $(seq 1 50); do
      test -s "$gate_dir/display" && break
      sleep 0.1
    done
    test -s "$gate_dir/display"
    launch() {
      env DISPLAY=":$(cat "$gate_dir/display")" \
      HOME="$gate_dir/home" \
      XDG_CONFIG_HOME="$gate_dir/home/.config" \
      XDG_CACHE_HOME="$gate_dir/home/.cache" \
      XDG_DATA_HOME="$gate_dir/home/.local/share" \
      FONTCONFIG_FILE=${fonts} \
      LD_LIBRARY_PATH="$desktop" \
      ELK_GATE_DIR="$gate_dir" \
      ELK_GATE=${./gate.json} \
      ELK_MAIN=${package.diagramMain} \
      ELK_SETTINGS=${package.diagramSettings} \
      ELK_FIXTURES=${./fixtures} \
      ELK_MARKS=${./marks.json} \
      ELK_NATIVE_MERMAID="$gate_dir/package/dist/mermaid.min.js" \
      ELK_PAGE=${./page.js} \
      ELK_FRAME=${./frame.js} \
      ELK_PICTURES="$out" \
      ELK_LOOKS=${claude + "/diagram-looks.json"} \
      ELK_LOOKS_READER=${claude + "/diagram-looks.cjs"} \
      ELK_RESULT="$out/result.json" \
      ELK_POPOUT_PHASE="$1" \
      ELK_POPOUT_RESULT="$out/popout-$1.json" \
      timeout --kill-after=5s ${toString gate.timeoutSeconds}s "$electron/claude-desktop" --disable-gpu
    }
    launch create
    launch restore
    test -s "$out/popout-create.json"
    test -s "$out/popout-restore.json"
    launch ""
    test -s "$out/result.json"
  ''
