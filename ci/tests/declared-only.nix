# THE DECLARED-STRUCTURE DOOR (den-hoag-f77c8 U1b, B1). `declaredOnly` walks a selector's `__sel`
# tree against a closed allow-list and returns the selector unchanged, or refuses by name. It never
# sees a context, so no node and no value is read: a plant inside a refused tag's payload stays
# unforced. The refusals' messages are `ci/tests-error-door.nix`'s cells; these are the booleans,
# each refusal beside the allow-listed control over the same shape.
{ genSelect, ... }:
let
  sel = genSelect;
  refused = v: !(builtins.tryEval (builtins.deepSeq v v)).success;
  # `deepSeq` over a selector would force a `when`'s closure body only if applied; it is a lambda,
  # so the plant is reached only by application. The `attrs` plant sits in the payload's value.
  plantWhen = sel.when (_: _: throw "PLANT-when");
  plantAttrs = sel.attrs { x = throw "PLANT-attrs"; };
  # A tag no constructor builds, nested under each combinator.
  bogus = {
    __sel = "bogus";
  };
  # A 1000-deep chain of allow-listed tags: `not` and `within` alternating over `star`.
  chain = builtins.foldl' (
    s: i: if builtins.bitAnd i 1 == 0 then sel.not s else sel.within s
  ) sel.star (builtins.genList (i: i) 1000);
  walkOnly = s: builtins.seq (sel.declaredOnly s) true;
in
{
  flake.tests.declared-only = {
    test-refuses-when-and-attrs-unforced = {
      expr = {
        when = refused (walkOnly plantWhen);
        attrs = refused (walkOnly plantAttrs);
        # the plant, and only the door, is what refuses: tryEval cannot tell, so the message cells in
        # tests-error carry the name; here the payload is shown untouched by the door's own answer
        whenPayloadIsAFunction = builtins.isFunction plantWhen.fn;
      };
      expected = {
        when = true;
        attrs = true;
        whenPayloadIsAFunction = true;
      };
    };
    test-refuses-entity-coord-and-an-unknown-tag-at-any-depth = {
      expr = map (s: refused (walkOnly s)) [
        {
          __sel = "entity";
          id_hash = throw "PLANT-entity";
        }
        {
          __sel = "coord";
          dim = "d";
          id_hash = throw "PLANT-coord";
        }
        (sel.and [
          sel.star
          bogus
        ])
        (sel.anyOf [ bogus ])
        (sel.not bogus)
        (sel.within (sel.not plantWhen))
        (sel.parentMatches (sel.has plantAttrs))
      ];
      expected = [
        true
        true
        true
        true
        true
        true
        true
      ];
    };
    # Control: every allow-listed tag, nested, returns the selector unchanged.
    test-allow-listed-selector-returns-unchanged = {
      expr =
        let
          s = sel.and [
            sel.star
            (sel.anyOf [
              (sel.containedAs "needles")
              (sel.not (sel.has sel.star))
            ])
            (sel.within (sel.parentMatches sel.star))
            (sel.child {
              parent = sel.star;
              child = sel.containedAs "x";
            })
          ];
        in
        sel.declaredOnly s == s;
      expected = true;
    };
    test-a-1000-deep-chain-returns-unchanged = {
      expr = sel.declaredOnly chain == chain;
      expected = true;
    };
    # A non-selector is refused by name, catchably, never a native attribute abort.
    test-refuses-a-non-selector-catchably = {
      expr = map (v: refused (walkOnly v)) [
        "kind"
        { }
        5
      ];
      expected = [
        true
        true
        true
      ];
    };
  };
}
