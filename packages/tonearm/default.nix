{ pkgs, ... }:

# Tonearm: a window onto Kodi's music, which also puts Kodi among the desktop's
# own media controls (MPRIS). Upstream has no release; the revision is the one
# that was tried.
let
  release = builtins.fromJSON (builtins.readFile ./release.json);
  inherit (pkgs) python3;
in
pkgs.stdenv.mkDerivation {
  pname = "tonearm";
  inherit (release) version;

  src = pkgs.fetchFromGitHub {
    inherit (release)
      owner
      repo
      rev
      hash
      ;
  };

  # A copy that a file synchronizer left in the revision.
  postPatch = ''
    rm tonearm/*'(conflicted copy'*
    patchShebangs tests/fake_bin
    # Reads the cache before the answer it waits for is in it; fails two times
    # of three.
    substituteInPlace tests/test_session.py \
      --replace-fail "def test_ratings" "def untried_ratings"
  '';

  nativeBuildInputs = with pkgs; [
    appstream
    desktop-file-utils
    gobject-introspection
    gtk4
    meson
    ninja
    python3
    wrapGAppsHook4
  ];
  buildInputs = with pkgs; [
    gtk4
    libadwaita
    librsvg
    libsecret
  ];

  # Python itself runs the program, not an environment's wrapper of it, so that
  # the process has the program's name.
  preFixup = ''
    gappsWrapperArgs+=(--prefix PYTHONPATH : "${
      python3.pkgs.makePythonPath [ python3.pkgs.pygobject3 ]
    }")
  '';

  # Its tests bring a GTK of their own, and skip where the real one is.
  doCheck = true;
  preCheck = ''
    (cd "$NIX_BUILD_TOP/$sourceRoot" && HOME=$TMPDIR ${python3}/bin/python3 -m unittest discover -s tests -t .)
  '';

  meta = {
    description = "Music remote for Kodi, for the Linux desktop";
    homepage = "https://github.com/jeweet/tonearm";
    license = pkgs.lib.licenses.mit;
    mainProgram = "tonearm";
    platforms = pkgs.lib.platforms.linux;
  };
}
