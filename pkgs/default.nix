let
  names = builtins.attrNames (builtins.readDir ./.);
  registered = builtins.filter (name: builtins.pathExists (./. + "/${name}/package.json")) names;
in
{
  imports = map (name: ./. + "/${name}") registered;
}
