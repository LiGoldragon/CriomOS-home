# The book commands are links in ~/.local/bin to makeshift-tools main's
# package, for an AgentStack user only, replacing what is in their place; the
# refusal-notice datom book-check reads names the faculty book-tools.json gives.
{ inputs, pkgs, ... }:
let
  inherit (pkgs) lib;
  system = pkgs.stdenv.hostPlatform.system;
  package = inputs.makeshift-tools.packages.${system}.book-tools;
  mkHome =
    capabilities:
    (inputs.home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      extraSpecialArgs = {
        inherit inputs;
        user = {
          inherit capabilities;
          name = "fixture";
          size = "Min";
        };
      };
      modules = [
        ../../modules/home/profiles/min/book-tools.nix
        {
          home = {
            username = "fixture";
            homeDirectory = "/home/fixture";
            stateVersion = "26.11";
          };
        }
      ];
    }).config;
  stack = mkHome [ "AgentStack" ];
  basic = mkHome [ ];
  plain = builtins.unsafeDiscardStringContext;
  links = lib.filterAttrs (name: _: lib.hasPrefix ".local/bin/book-" name) stack.home.file;
  data = lib.importJSON ../../modules/home/profiles/min/book-tools.json;
  notice = stack.xdg.configFile.${data.refusalNotice.file};
in
assert plain stack.criomosHome.bookTools.package.outPath == plain package.outPath;
assert
  builtins.attrNames links == [
    ".local/bin/book-build"
    ".local/bin/book-check"
    ".local/bin/book-tools"
  ];
assert lib.all (name: plain (toString links.${name}.source) == plain "${package}/bin/${lib.removePrefix ".local/bin/" name}") (builtins.attrNames links);
assert lib.all (link: link.force) (builtins.attrValues links);
assert !(lib.any (lib.hasPrefix ".local/bin/book-") (builtins.attrNames basic.home.file));
assert data.refusalNotice.file == "book-tools/refusal-notice.datom";
assert notice.text == "{ Operation Book }\n" && notice.force;
assert !(basic.xdg.configFile ? ${data.refusalNotice.file});
pkgs.runCommand "book-tools" { } ''
  touch "$out"
''
