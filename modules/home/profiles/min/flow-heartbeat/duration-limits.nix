let
  maximumSignedInteger = 9223372036854775807;
in
{
  beatMinutes = builtins.div maximumSignedInteger 60;
  # Largest whole-second deadline representable in signed microseconds.
  timeoutSeconds = builtins.div maximumSignedInteger 1000000;
}
