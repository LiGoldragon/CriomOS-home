final: prev:
let
  sources = builtins.fromJSON (builtins.readFile ./llama-cpp-shaderc-sources.json);
  archive = source: final.fetchurl { inherit (source) url sha256; };
  shaderc = final.runCommand "llama-cpp-shaderc-sources"
    {
      nativeBuildInputs = [ final.gnutar final.gzip ];
    }
    (''
      mkdir -p "$out"
      tar -xzf ${archive sources.shaderc} -C "$out" --strip-components=1
    ''
    + final.lib.concatStrings (final.lib.mapAttrsToList (name: source: ''
      target="$out/third_party/"${final.lib.escapeShellArg name}
      mkdir -p "$target"
      tar -xzf ${archive source} -C "$target" --strip-components=1
    '') (removeAttrs sources [ "shaderc" ])));
in
{
  # setuptools publishes ranger-fm; its executable is still named ranger.
  ranger = prev.ranger.overridePythonAttrs (_: { pname = "ranger-fm"; });

  pythonPackagesExtensions = prev.pythonPackagesExtensions ++ [
    (_: pyPrev: {
      pykeepass = pyPrev.pykeepass.overridePythonAttrs (old: {
        patches = (old.patches or [ ]) ++ [ ./pykeepass-otp-fixture.patch ];
      });
    })
  ];

  # llama.cpp embeds this exact dependency graph for Vulkan. Supply its
  # supported local checkout instead of fetching from CMake in the sandbox.
  llama-cpp-vulkan = prev.llama-cpp-vulkan.overrideAttrs (old: {
    cmakeFlags = (old.cmakeFlags or [ ]) ++ [
      (final.lib.cmakeFeature "GGML_VULKAN_SHADERC_SOURCE_DIR" "${shaderc}")
    ];
  });
}
