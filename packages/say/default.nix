# `say <socket> <datom>`: writes one datom to a socket and prints the answer.
# The one client of every Nexus on the shared translator, from the
# translator's own repository.
{ pkgs, ... }:

pkgs.rustPlatform.buildRustPackage {
  pname = "say";
  version = "0.1.1";

  src = pkgs.fetchFromGitHub {
    owner = "LiGoldragon";
    repo = "translator";
    rev = "1bfe083475c6c92c4f0f14b48609e10f3b582722";
    hash = "sha256-wv+IkU9hXt4C+UOzRgVOsFSLW2elLFD5lsRLS0WZWRs=";
  };

  cargoHash = "sha256-C8pYMco/8sH+Sj7lPqaGvEYtgtM8KShB/JZJcR3aH80=";

  cargoBuildFlags = [
    "--package"
    "translator"
    "--bin"
    "say"
  ];

  # Its tests are its own repository's.
  doCheck = false;

  meta.mainProgram = "say";
}
