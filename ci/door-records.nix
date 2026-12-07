# The three `mkContext` doors' full records: every REQUIRED field and no option, so one record per
# door answers a value, and a cell plants or drops exactly one field against it. Shared by
# `./tests-error.nix` (the refusals, by name) and `./tests/doors.nix` (caught, same value, contract).
{
  scope = {
    node = id: {
      inherit id;
      kind = "host";
      parent = null;
    };
    childrenIds = _: [ ];
  };
  registry = {
    nodes = [ "a" ];
    # Carries an `id_hash`, so the `entryFor` default (reading `data`) and the `kindFor` default
    # (reading `kind`) are both reached when a cell reads `data`.
    data = id: {
      x = 1;
      id_hash = "h-${id}";
    };
    parent = _: null;
  };
  product = {
    nodeIds = [ "c" ];
    coordsFor = _: { };
  };
}
