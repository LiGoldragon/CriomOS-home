_final: prev: {
  pwvucontrol = prev.pwvucontrol.overrideAttrs (old: {
    version = "${old.version}+shown-profiles.1";
    patches = (old.patches or [ ]) ++ [ ./pwvucontrol-shown-profiles.patch ];
    doCheck = true;
    checkPhase = ''
      runHook preCheck
      (
        export CODEGEN_DIR="$PWD/src"
        cd "$NIX_BUILD_TOP/source"
        cargo test --offline --release pwdeviceobject::tests
      )
      runHook postCheck
    '';
  });
}
