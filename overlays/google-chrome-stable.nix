final: prev:
let
  release = builtins.fromJSON (builtins.readFile ./google-chrome-stable.json);
  platform = prev.stdenv.hostPlatform;
  source = release.sources.${platform.system};
in
{
  google-chrome =
    if platform.isLinux then
      prev.google-chrome.overrideAttrs (_: {
        inherit (release) version;
        src = final.fetchurl {
          url = "${release.baseUrl}/${source.file}";
          inherit (source) hash;
        };
      })
    else
      prev.google-chrome;
}
