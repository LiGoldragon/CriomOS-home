# The book commands, book-tools, book-build and book-check: links in
# ~/.local/bin, the one stable place a PATH holds to reach the bare names
# (flow-current.nix), to the package makeshift-tools main builds, each
# command running its packaged script with that flake's pinned babashka,
# Chromium, tree-sitter, ethos-zero and grammars. They take the place of
# the wrappers install-book-tools wrote there by hand, which activation
# overwrites (62ae). The faculty a refusing book command tells is the
# refusal-notice datom book-check reads, written from book-tools.json in
# place of the file once written by hand (7nbi).
{
  config,
  inputs,
  lib,
  pkgs,
  user,
  ...
}:
let
  cfg = config.criomosHome.bookTools;
  data = lib.importJSON ./book-tools.json;
in
{
  options.criomosHome.bookTools = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = builtins.elem "AgentStack" user.capabilities;
      description = "Link the book commands into ~/.local/bin.";
    };
    package = lib.mkOption {
      type = lib.types.package;
      default = inputs.makeshift-tools.packages.${pkgs.stdenv.hostPlatform.system}.book-tools;
      defaultText = lib.literalExpression "inputs.makeshift-tools.packages.\${system}.book-tools";
      description = "The package whose bin holds the book commands.";
    };
    commands = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        "book-tools"
        "book-build"
        "book-check"
      ];
      description = "The commands linked, each by its name in the package's bin.";
    };
    refusalNotice = lib.mkOption {
      type = lib.types.str;
      default = data.refusalNotice.faculty;
      description = "What book-check tells of a refusal, as one datom: a faculty, its role and its domain, or Off.";
    };
  };

  config = lib.mkIf cfg.enable {
    home.file = lib.listToAttrs (
      map (
        command:
        lib.nameValuePair ".local/bin/${command}" {
          source = "${cfg.package}/bin/${command}";
          force = true;
        }
      ) cfg.commands
    );
    xdg.configFile.${data.refusalNotice.file} = {
      text = "${cfg.refusalNotice}\n";
      force = true;
    };
  };
}
