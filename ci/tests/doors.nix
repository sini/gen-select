# THE THREE `mkContext` DOORS ARE CLOSED DOORS (R5 through `prelude.door`). Their refusal TEXT is
# pinned in `../tests-error.nix` (`closed-doors`); these cells hold what does not abort:
#   · an unknown or a missing field is CAUGHT by `tryEval`, where the native closed pattern aborted;
#   · a well-formed record answers the value it answered before the door (the body is unchanged);
#   · each door's published contract equals its body's own formals (`required` = the formals with no
#     default), read by building the adapter with a door that hands back its spec and body.
{
  genSelect,
  prelude,
  ...
}:
let
  sel = genSelect;
  records = import ../door-records.nix;
  names = [
    "scope"
    "registry"
    "product"
  ];
  caught = v: !(builtins.tryEval (builtins.seq v true)).success;
  apply = name: sel.adapters.${name}.mkContext;

  # The adapters built with a door that returns what it was handed, so the BODY is in reach.
  captured =
    let
      door = spec: body: { inherit spec body; };
      common = {
        inherit door;
        isSchemaKind = _: false;
        projectedKindKey = k: k;
      };
    in
    {
      scope = (import ../../lib/adapters/scope.nix common).mkContext;
      registry = (import ../../lib/adapters/registry.nix common).mkContext;
      product =
        (import ../../lib/adapters/product.nix (
          common
          // {
            and = _: _: null;
            kindKey = k: k;
          }
        )).mkContext;
    };
  # A contract agrees with its body when its names are the body's formals, as sets, and its
  # `required` are exactly the formals with no default.
  agrees =
    spec: body:
    let
      fa = builtins.functionArgs body;
      sorted = builtins.sort builtins.lessThan;
    in
    sorted (spec.required ++ spec.optional) == builtins.attrNames fa
    && sorted spec.required == builtins.filter (n: !fa.${n}) (builtins.attrNames fa);
in
{
  flake.tests.doors.test-an-unknown-field-is-caught = {
    expr = builtins.listToAttrs (
      map (name: {
        inherit name;
        value = {
          planted = caught (apply name (records.${name} // { bogus = 1; }));
          control = caught (apply name records.${name});
        };
      }) names
    );
    expected = builtins.listToAttrs (
      map (name: {
        inherit name;
        value = {
          planted = true;
          control = false;
        };
      }) names
    );
  };

  flake.tests.doors.test-a-missing-field-is-caught = {
    expr = builtins.listToAttrs (
      map (name: {
        inherit name;
        value = caught (
          apply name (
            builtins.removeAttrs records.${name} [ (builtins.head (apply name).__contract.required) ]
          )
        );
      }) names
    );
    expected = {
      scope = true;
      registry = true;
      product = true;
    };
  };

  # The same value through the door as through the bare lambda before it: each context's accessor
  # set, and one node's projection. Registry omits `entryFor` and `kindFor`, so their defaults, which
  # read the sibling formals `data` and `kind`, are exercised (OQ4).
  flake.tests.doors.test-a-well-formed-record-answers-the-same-value = {
    expr =
      let
        s = apply "scope" records.scope;
        r = apply "registry" records.registry;
        p = apply "product" records.product;
      in
      {
        scope = {
          keys = builtins.attrNames s;
          data = s.data "n1";
          parent = s.parent "n1";
          children = s.children "n1";
        };
        registry = {
          keys = builtins.attrNames r;
          data = r.data "a";
          parent = r.parent "a";
        };
        product = {
          keys = builtins.attrNames p;
          parent = p.parent "c";
        };
      };
    expected = {
      scope = {
        keys = [
          "ancestors"
          "children"
          "data"
          "inFlight"
          "parent"
          "siblings"
        ];
        data = {
          __identity = null;
          kind = "host";
        };
        parent = null;
        children = [ ];
      };
      registry = {
        keys = [
          "ancestors"
          "children"
          "data"
          "inFlight"
          "parent"
          "siblings"
        ];
        data = {
          __identity = {
            entry = {
              id_hash = "h-a";
              x = 1;
            };
            id_hash = "h-a";
            kind = null;
          };
          id_hash = "h-a";
          x = 1;
        };
        parent = null;
      };
      product = {
        keys = [
          "ancestors"
          "children"
          "coordKinds"
          "data"
          "inFlight"
          "parent"
          "siblings"
        ];
        parent = null;
      };
    };
  };

  # Contract = body, per door, with the live control: the same predicate over a spec with one
  # optional name dropped reads false.
  flake.tests.doors.test-each-contract-is-its-bodys-formals = {
    expr = builtins.listToAttrs (
      map (name: {
        inherit name;
        value = {
          agrees = agrees captured.${name}.spec captured.${name}.body;
          dropped = agrees (
            captured.${name}.spec // { optional = builtins.tail captured.${name}.spec.optional; }
          ) captured.${name}.body;
          # the captured spec is the one the live door publishes
          published = (apply name).__contract == (prelude.door captured.${name}.spec (_: null)).__contract;
        };
      }) names
    );
    expected = builtins.listToAttrs (
      map (name: {
        inherit name;
        value = {
          agrees = true;
          dropped = false;
          published = true;
        };
      }) names
    );
  };
}
