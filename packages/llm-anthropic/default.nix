{ pkgs, inputs, generationOnce ? false, includeCredentialAdapters ? false }:
assert includeCredentialAdapters -> generationOnce;
let
  python = pkgs.python314;
  anthropicModels = pkgs.lib.importJSON ../../lib/anthropic-models.json;
  workspace = inputs.uv2nix.lib.workspace.loadWorkspace { workspaceRoot = ./.; };
  upstream = workspace.mkPyprojectOverlay { sourcePreference = "wheel"; };
  anthropicOverlay = final: prev: {
    llm-anthropic = prev.llm-anthropic.overrideAttrs (old: {
      postInstall = (old.postInstall or "") + ''
        cd "$out/${python.sitePackages}"
        patch --batch --forward -p1 < ${./model-catalog.patch}
        substituteInPlace llm_anthropic.py \
          --replace-fail '@opusModel@' ${pkgs.lib.escapeShellArg anthropicModels.opus}
      '' + pkgs.lib.optionalString generationOnce ''
        patch --batch --forward -p1 < ${./generation-once.patch}
      '';
    });
  };
  pythonSet =
    (pkgs.callPackage inputs.pyproject-nix.build.packages { inherit python; }).overrideScope
      (pkgs.lib.composeManyExtensions [
        inputs.pyproject-build-systems.overlays.default
        upstream
        anthropicOverlay
      ]);
  venv = pythonSet.mkVirtualEnv "criomos-llm-anthropic-environment" workspace.deps.default;
in
pkgs.runCommand "llm-anthropic-${pythonSet.llm.version}-${pythonSet.llm-anthropic.version}" {
  meta.mainProgram = "llm";
} (''
  mkdir -p "$out/bin"
  ln -s "${venv}/bin/llm" "$out/bin/llm"
'' + pkgs.lib.optionalString includeCredentialAdapters ''
  for procedure in opus-medium haiku-function-check; do
    command="$out/bin/llm-$procedure"
    printf '#!%s -IB\n' "${venv}/bin/python" > "$command"
    substitute ${./one-request.py} applied.py \
      --replace-fail '@procedure@' "$procedure" \
      --replace-fail '@opusModel@' ${pkgs.lib.escapeShellArg anthropicModels.opus}
    cat applied.py >> "$command"
    chmod +x "$command"
  done
'')
