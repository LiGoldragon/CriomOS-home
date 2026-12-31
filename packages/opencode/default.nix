{ pkgs, releaseFile ? ./release.json, ... }:
let
  inherit (pkgs) lib stdenvNoCC fetchurl;
  release = builtins.fromJSON (builtins.readFile releaseFile);
in
stdenvNoCC.mkDerivation (final: {
  pname = "opencode";
  inherit (release) version;
  src = fetchurl (let
    source = release.sources.${stdenvNoCC.hostPlatform.system};
  in {
    inherit (source) hash;
    url = "https://registry.npmjs.org/@opencode/${source.name}/-/${source.name}-${final.version}.tgz";
  });
  sourceRoot = "package";
  nativeBuildInputs = [ pkgs.makeWrapper pkgs.patchelf ];
  # Bun's single-file release includes a payload at the end of the executable.
  # Patch only the ELF interpreter. Executing the loader as the program
  # makes the CLI re-exec the loader, not OpenCode, for its background service.
  dontFixup = true;
  installPhase = ''
    runHook preInstall
    install -Dm755 bin/opencode "$out/libexec/opencode"
    patchelf --set-interpreter "${pkgs.stdenv.cc.bintools.dynamicLinker}" "$out/libexec/opencode"
    makeWrapper "$out/libexec/opencode" "$out/bin/opencode" \
      --prefix PATH : "${lib.makeBinPath [ pkgs.ripgrep ]}"
    runHook postInstall
  '';
  doInstallCheck = true;
  installCheckPhase = ''
    export HOME="$TMPDIR/home"
    mkdir -p "$HOME"
    cd "$HOME"
    "$out/bin/opencode" --version | grep -F "opencode v${final.version}"
    export XDG_RUNTIME_DIR="$TMPDIR/opencode-runtime"
    export OPENCODE_DISABLE_MODELS_FETCH=true
    mkdir -m 700 "$XDG_RUNTIME_DIR"
    trap 'timeout 5 "$out/bin/opencode" service stop >/dev/null 2>&1 || true' EXIT
    timeout 30 "$out/bin/opencode" mcp list | grep -Fx "No MCP servers configured"
    timeout 5 "$out/bin/opencode" service stop
    trap - EXIT
  '';
  meta = {
    description = "OpenCode terminal coding agent";
    homepage = "https://opencode.ai";
    license = lib.licenses.mit;
    mainProgram = "opencode";
    platforms = [ "x86_64-linux" "aarch64-linux" ];
  };
})
