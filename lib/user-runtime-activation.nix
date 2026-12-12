# A system Home activation can precede the first login. In that case logind
# has not made the runtime directory and the user manager will apply its
# tmpfiles declarations at start. A directory that does exist must be ours.
{
  root = ''
    runtimeRoot="/run/user/$(id -u)"
  '';
  whenAvailable = body: ''
    if [[ -e $runtimeRoot || -L $runtimeRoot ]]; then
      if [[ -L $runtimeRoot || ! -d $runtimeRoot || ! -O $runtimeRoot ]]; then
        errorEcho "Runtime root $runtimeRoot is not a directory owned by uid $(id -u), or is a symbolic link"
        exit 1
      fi
      ${body}
    fi
  '';
}
