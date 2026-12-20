# The book commands are links in ~/.local/bin to makeshift-tools main's
# package, for an AgentStack user only, replacing what is in their place.
{ inputs, pkgs, ... }:
let
  inherit (pkgs) lib;
  system = pkgs.stdenv.hostPlatform.system;
  package = inputs.makeshift-tools.packages.${system}.book-tools;
  mkHome =
    agentStack:
    (inputs.home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      extraSpecialArgs = {
        inherit inputs;
        user = {
          hasEnabled = { inherit agentStack; };
          name = "fixture";
          size = "Min";
        };
      };
      modules = [
        ../../modules/home/profiles/min/flow-agent-stack-enable.nix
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
  stack = mkHome true;
  basic = mkHome false;
  plain = builtins.unsafeDiscardStringContext;
  links = lib.filterAttrs (name: _: lib.hasPrefix ".local/bin/book-" name) stack.home.file;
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
pkgs.runCommand "book-tools" { } ''
  touch "$out"
''
