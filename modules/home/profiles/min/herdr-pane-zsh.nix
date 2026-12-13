{ config, lib, ... }:

let
  cfg = config.criomosHome.herdr.paneZsh;
  zsh = config.programs.zsh;
  ordinary = zsh.dotDir;
  history = zsh.history;
  q = lib.escapeShellArg;
in
{
  options.criomosHome.herdr.paneZsh = {
    enable = lib.mkEnableOption "the prompt-only startup shell for the default Herdr server";
    directory = lib.mkOption {
      type = lib.types.strMatching "/.+";
      default = "${config.xdg.stateHome}/herdr-pane-zsh";
      description = "ZDOTDIR the Herdr server gives its new panes.";
    };
  };

  config = lib.mkIf cfg.enable {
    # Flow's Codex resume types agent start before the ordinary interactive
    # rc can finish. Source only the environment, suppressing its gpgconf
    # subprocess, and make the ordinary rc available again to every child.
    home.file."${cfg.directory}/.zshenv".text = ''
      setopt no_global_rcs
      herdr_pane_zdotdir=$ZDOTDIR
      gnupg_SSH_AUTH_SOCK_by=$$
      [[ -n $SSH_AUTH_SOCK ]] || export SSH_AUTH_SOCK="''${XDG_RUNTIME_DIR:-/run/user/$EUID}/gnupg/S.gpg-agent.ssh"
      source ${q "${ordinary}/.zshenv"}
      unset gnupg_SSH_AUTH_SOCK_by
      ZDOTDIR=$herdr_pane_zdotdir
      unset herdr_pane_zdotdir
    '';
    home.file."${cfg.directory}/.zshrc".text = ''
      export ZDOTDIR=${q ordinary}
      HISTSIZE=${toString history.size} SAVEHIST=${toString history.save} HISTFILE=${q history.path}
      setopt HIST_FCNTL_LOCK HIST_IGNORE_DUPS HIST_IGNORE_SPACE SHARE_HISTORY
      export GPG_TTY=$TTY
      PS1='%~ %# '
    '';
  };
}
