let
  # WarmScreen.{ DayLight WarmLight Warming Cooling }, in kelvin and minutes.
  integer = "([1-9][0-9]*)";
  shape = builtins.concatStringsSep "[[:space:]]+" [
    integer
    integer
    integer
    integer
  ];
  record = builtins.readFile ../data/chroma/warm-screen.datom;
  fields = builtins.match "[{][[:space:]]+${shape}[[:space:]]+[}][[:space:]]*" record;
  values = map builtins.fromJSON fields;
  defaults = {
    dayLight = builtins.elemAt values 0;
    warmLight = builtins.elemAt values 1;
    warming = builtins.elemAt values 2;
    cooling = builtins.elemAt values 3;
  };
in
{
  inherit defaults;
  reader =
    machine: desktop:
    let
      inherit (defaults)
        dayLight
        warmLight
        warming
        cooling
        ;
      common = "{ ${toString dayLight} ${toString warmLight} ${toString warming} ${toString cooling} }";
      user = if desktop == null then "None" else "Some.«${desktop}»";
    in
    "{ «${machine}» ${common} ${user} }";

  # Config's legacy axis takes level names. The numeric reader supersedes it
  # only for machines whose system declares a place reader.
  schedule = ''
    Scheduled.{
      [
        {CivilDawn.-${toString defaults.cooling} Cold Minutes.${toString defaults.cooling}}
        {CivilDusk.-${toString defaults.warming} Warmest Minutes.${toString defaults.warming}}
      ]
      Neutral
    }
  '';
}
