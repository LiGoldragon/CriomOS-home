{ inputs }:
[
  (import ./yt-dlp.nix { inherit inputs; })
  (import ./beads.nix { inherit inputs; })
]
