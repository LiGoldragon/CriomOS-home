{ pkgs, ... }:
let
  release = builtins.fromJSON (builtins.readFile ./release.json);
  pname = "chrome-devtools-live-mcp";
  # The published npm artifact bundles all its runtime dependencies.
  manifest = {
    name = "chrome-devtools-mcp";
    inherit (release) version;
    type = "module";
  };
  lock = pkgs.writeText "package-lock.json" (builtins.toJSON {
    inherit (manifest) name version;
    lockfileVersion = 3;
    packages."" = { inherit (manifest) name version; };
  });
in
pkgs.buildNpmPackage {
  inherit pname;
  inherit (release) version;
  src = pkgs.fetchurl {
    inherit (release) url;
    hash = release.integrity;
  };
  npmDeps = pkgs.runCommand "chrome-devtools-mcp-bundled-dependencies" { } ''
    mkdir -p "$out/_cacache/index-v5"
    cp ${lock} "$out/package-lock.json"
  '';
  postPatch = ''
    cp ${lock} package-lock.json
    cp ${pkgs.writeText "package.json" (builtins.toJSON manifest)} package.json
  '';
  dontNpmBuild = true;
  installPhase = ''
    runHook preInstall
    mkdir -p "$out/bin" "$out/lib/chrome-devtools-mcp"
    cp -r out package.json LICENSE "$out/lib/chrome-devtools-mcp/"
    script="$out/lib/chrome-devtools-mcp/out/Default/gen/src/bin/chrome-devtools-mcp.js"
    test -f "$script"
    cat > "$out/bin/${pname}" <<SCRIPT
    #!${pkgs.runtimeShell}
    if (( \$# )); then
      printf '%s\n' 'This entry invokes only on-demand Chrome attachment.' >&2
      exit 2
    fi
    ${pkgs.lib.concatStringsSep "\n" (pkgs.lib.mapAttrsToList (
      name: value: "export ${name}=${pkgs.lib.escapeShellArg value}"
    ) release.environment)}
    exec ${pkgs.nodejs}/bin/node "$script" ${pkgs.lib.escapeShellArgs release.liveArguments}
    SCRIPT
    chmod +x "$out/bin/${pname}"
    runHook postInstall
  '';
  meta = {
    description = "On-demand Chrome DevTools stdio session using Chrome's own connection approval";
    mainProgram = pname;
    license = pkgs.lib.licenses.asl20;
  };
}
