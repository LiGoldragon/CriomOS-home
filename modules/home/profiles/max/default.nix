{
  lib,
  pkgs,
  user,
  ...
}:
let
  inherit (lib) optionals mkIf mkMerge;
  inherit (user) isMultimediaDev;
  sizeAtLeast = (import ../../../../lib/horizon-user.nix { inherit lib; }).sizeAtLeast user.size;

  codingPackages = [
    pkgs.pandoc
  ];

  # Per Li 2026-04-25: gimp, krita, calibre, inkscape stay Max-tier.
  # discord-ptb, firefox-bin removed.
  maxMultimediaPackages = with pkgs; [
    krita
    calibre
    virt-manager
    gimp
    inkscape
  ];

  candidatePackages = with pkgs; [
    qpwgraph
    tenacity
    lapce
    pavucontrol # TODO: pwvucontrol doesnt display virtual sources
  ];

  # bottles removed 2026-08-14: bottles-65.4 FHS Wine environment pulls in
  # i686-linux packages (dosbox, openldap-2.6.13, gtk4, sdl2-compat) whose
  # new dependency hashes are absent from all configured binary caches and
  # cannot be built on the x86_64-only remote builder. Re-add once the
  # nixos cache carries the new i686 derivations or an i686 builder is added.
  windowsEmulationsPackages = [ ];

in
mkMerge [
  # Large-tier baseline: most "max profile" packages are now Large per
  # the bulk size-Max -> Large rule. Specific heavy items that stay
  # Max-only are wrapped in their own mkIf below.
  (mkIf (sizeAtLeast "Large") {
    home.packages =
      with pkgs;
      [
        # freecad # broken
        karere
        gitkraken
      ]
      ++ windowsEmulationsPackages
      ++ codingPackages;

    programs.chromium = {
      enable = true;
      # Remote debugging is browser-owned opt-in, never a default seed.
      package = pkgs.google-chrome;
    };
  })

  # Max-tier exceptions per Li 2026-04-25: obs-studio + gimp/krita/
  # calibre/inkscape (when isMultimediaDev) live at the Max size only.
  (mkIf (sizeAtLeast "Max") {
    home.packages = optionals isMultimediaDev maxMultimediaPackages;

    programs.obs-studio = {
      enable = true;
      package = pkgs.obs-studio;
      plugins = with pkgs.obs-studio-plugins; [
        wlrobs
        obs-pipewire-audio-capture
        # advanced-scene-switcher # TODO broken.build
        obs-move-transition
        obs-vaapi
        waveform
      ];
    };
  })
]
