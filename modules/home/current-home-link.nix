# Home Manager takes the Home it replaces from gcroots/current-home: it
# cleans that Home's links and hands its units to sd-switch as the old
# units. Embedded in the system, activation runs as driver version 1 and
# never moves the link, so it keeps naming the last Home a standalone
# activation set, and every switch acts against that Home. Once the units
# are switched, the link names the Home now live.
{ lib, ... }:
{
  home.activation.currentHomeLink = lib.hm.dag.entryAfter [ "reloadSystemd" ] ''
    run mkdir -p $VERBOSE_ARG "$(dirname "$currentGenGcPath")"
    run ln -sfT $VERBOSE_ARG "$newGenPath" "$currentGenGcPath"
  '';
}
