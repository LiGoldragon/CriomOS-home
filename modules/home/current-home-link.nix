# Home Manager takes the Home it replaces from gcroots/current-home, read
# once when activation starts: it cleans that Home's links and gives its
# units to sd-switch as the old units. Embedded in the system (driver
# version 1), activation never moves the link, so every switch acted
# against the last Home a standalone activation set. This step moves it to
# this Home after the write boundary, where Home Manager's legacy
# activation sets its profile. Ordered after reloadSystemd, it would pull
# the systemd reload ahead of the steps that write the units' configuration.
{ lib, ... }:
{
  home.activation.currentHomeLink = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run mkdir -p $VERBOSE_ARG "$(dirname "$currentGenGcPath")"
    run ln -sfT $VERBOSE_ARG "$newGenPath" "$currentGenGcPath"
  '';
}
