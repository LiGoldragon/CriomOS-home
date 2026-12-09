{ pkgs, release }:
let
  asset = release.assets.${pkgs.stdenv.hostPlatform.system};
  binDir = "$out/libexec/${release.name}";
  command = "$out/bin/${release.name}";
in
pkgs.stdenvNoCC.mkDerivation {
  pname = release.name;
  inherit (release) version;
  src = pkgs.fetchurl {
    url = "${release.upstream}/releases/download/v${release.version}/${asset.file}";
    inherit (asset) hash;
  };

  sourceRoot = ".";
  nativeBuildInputs = with pkgs; [ autoPatchelfHook makeWrapper ];
  buildInputs = [ pkgs.stdenv.cc.cc.lib ];
  # Bun embeds the application in its release executable.
  dontStrip = true;
  installPhase = ''
    runHook preInstall
    install -Dm755 ${release.name} "${binDir}/${release.name}"
    install -Dm755 ${release.claudeExecutable} "${binDir}/${release.claudeExecutable}"
    makeWrapper "${binDir}/${release.name}" "${command}" \
      --set DISABLE_AUTOUPDATER 1 \
      --set DISABLE_INSTALLATION_CHECKS 1
    runHook postInstall
  '';

  doInstallCheck = true;
  nativeInstallCheckInputs = [ pkgs.jq ];
  installCheckPhase = ''
    runHook preInstallCheck
    export HOME="$TMPDIR/acp-home"
    mkdir "$HOME"
    test "$("${command}" --version)" = ${pkgs.lib.escapeShellArg release.version}
    test "$("${command}" --cli --version)" = ${pkgs.lib.escapeShellArg "${release.claudeVersion} (Claude Code)"}
    {
      printf '%s\n' '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":1,"clientCapabilities":{}}}'
      sleep 2
    } | timeout 10 "${command}" | jq -se --arg version ${pkgs.lib.escapeShellArg release.version} '
      any(.[]; .id == 1 and .result.protocolVersion == 1 and .result.agentInfo.version == $version)
    '
    runHook postInstallCheck
  '';

  meta = {
    description = "Standalone Claude Agent Protocol adapter and its upstream Claude Code companion";
    homepage = release.upstream;
    license = with pkgs.lib.licenses; [ asl20 unfree ];
    mainProgram = release.name;
    platforms = builtins.attrNames release.assets;
  };
}
