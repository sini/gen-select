# THE DOOR'S AND THE LABEL OPERATOR'S REFUSALS, BY MESSAGE (den-hoag-f77c8 U1b, B1 and B7). Each cell
# asserts its live control first, the same call well-formed, so a throw from anywhere else cannot
# pass it. The B1 plants are inside the refused payloads: a refusal message that names the tag is
# the proof the plant stayed unforced, since a forced plant would surface as its own message.
{
  genSelect,
  genScope,
  genSchema,
  genMerge,
  ...
}:
let
  sel = genSelect;
  S = genScope;
  door = s: builtins.seq (sel.declaredOnly s) true;
  refusedTag =
    tag: why:
    "^gen-select\\.declaredOnly: refused a `${tag}` selector: ${why}, so it is not a selector over declared structure\\.$";
  unknownTag =
    tag:
    "^gen-select\\.declaredOnly: refused the selector tag `${tag}`: it is not on the declared-structure allow-list \\(and any containedAs has kind not parentMatches star subkind within\\); a tag is admitted only once it is ruled in\\.$";

  schema = genSchema.evalSchema { } [
    {
      config.schema.needle.options.c = genMerge.mkOption {
        type = genMerge.types.str;
        default = "1";
      };
    }
  ];
  # A real evaluation: root `h` labelled `hosts`, one `needles` child, through U1a's query.
  ev = S.eval { parseParent = id: if id == "h" then null else "h"; } { children = _: _: { }; } (
    S.mkRoots {
      kinds = S.mkKinds [
        (S.mkKind { kindValue = schema.needle; } "needle")
        (S.mkKind {
          below = [ "needle" ];
          spawns.needles = {
            produced = "needle";
            builder = _: id: { "${id}/needles/m".decls = { }; };
          };
        } "host")
      ];
      parentGraph = S.graph.node "h";
      kindById.h = "host";
      containedAs.h = "hosts";
    }
  );
  ctxWith =
    extra:
    sel.adapters.scope.mkContext (
      {
        inherit (ev) node;
        childrenIds = S.childrenIds ev;
        containedAs = S.containedAs ev;
      }
      // extra
    );
  ctx = ctxWith { };
  kid = "h/needles/m";
  needles = sel.containedAs "needles";
  blindMsg = "^gen-select: sel\\.containedAs matched against a label-blind context \\(it has no `containedAs` accessor\\)\\. Use adapters\\.scope\\.mkContext, or supply `containedAs` \\(id -> label \\| null\\)\\.$";
  derived =
    term: id: tag: acc:
    let
      read =
        inFlight:
        sel.matches term id (
          sel.adapters.registry.mkContext {
            inherit inFlight;
            nodes = [
              "a"
              "b"
            ];
            data = _: { };
            parent = i: if i == "b" then "a" else null;
          }
        );
    in
    {
      expr =
        assert read [ ] == (tag == "when");
        read [ "parent" ];
      expectedError = {
        type = "ThrownError";
        msg = "^gen-select: sel\\.${tag} observes the in-flight accessor `${acc}` at a NON-MONOTONE position\\..*freeze the inputs this accessor depends on before removing their declarations from `inFlight`\\.$";
      };
    };
  nonMonotone =
    tag:
    "^gen-select: sel\\.${tag} observes the in-flight accessor `containedAs` at a NON-MONOTONE position\\.";
  registry = sel.adapters.registry.mkContext {
    nodes = [
      "a"
      "b"
      "c"
    ];
    data =
      id:
      {
        a = { };
        b.containedAs = "needles";
        c.__containedAs = "needles";
      }
      .${id};
    parent = _: null;
  };
  product = sel.adapters.product.mkContext {
    nodeIds = [ "x" ];
    coordsFor = _: { };
    dataFor = _: { __containedAs = "needles"; };
  };
  hand = {
    data = _: { };
    parent = _: null;
    children = _: [ ];
    ancestors = _: [ ];
    siblings = _: [ ];
  };
  live =
    assert sel.matches needles kid ctx;
    true;
in
{
  flake.testsError.declared-only = {
    test-refuses-when-by-name-plant-unforced = {
      expr =
        assert door sel.star;
        door (sel.when (_: _: throw "PLANT"));
      expectedError = {
        type = "ThrownError";
        msg = refusedTag "when" "it applies a caller's function to the node and its context";
      };
    };
    test-refuses-attrs-by-name-plant-unforced = {
      expr =
        assert door sel.star;
        door (sel.attrs { x = throw "PLANT"; });
      expectedError = {
        type = "ThrownError";
        msg = refusedTag "attrs" "it reads the node's data values";
      };
    };
    test-refuses-entity-by-name = {
      expr =
        assert door sel.star;
        door {
          __sel = "entity";
          id_hash = throw "PLANT";
        };
      expectedError = {
        type = "ThrownError";
        msg = refusedTag "entity" "it forces the node's identity-key values";
      };
    };
    test-refuses-coord-by-name = {
      expr =
        assert door sel.star;
        door {
          __sel = "coord";
          dim = "d";
          id_hash = throw "PLANT";
        };
      expectedError = {
        type = "ThrownError";
        msg = refusedTag "coord" "it forces the cell's coordinate identity values";
      };
    };
    test-refuses-an-unknown-tag-under-and = {
      expr =
        assert door (sel.and [ sel.star ]);
        door (
          sel.and [
            sel.star
            { __sel = "bogus"; }
          ]
        );
      expectedError = {
        type = "ThrownError";
        msg = unknownTag "bogus";
      };
    };
    test-refuses-an-unknown-tag-under-not = {
      expr =
        assert door (sel.not sel.star);
        door (sel.not { __sel = "bogus"; });
      expectedError = {
        type = "ThrownError";
        msg = unknownTag "bogus";
      };
    };
    test-refuses-an-unknown-tag-under-within = {
      expr =
        assert door (sel.within sel.star);
        door (sel.within { __sel = "bogus"; });
      expectedError = {
        type = "ThrownError";
        msg = unknownTag "bogus";
      };
    };
    test-refuses-a-non-selector = {
      expr =
        assert door sel.star;
        door "kind";
      expectedError = {
        type = "ThrownError";
        msg = "^gen-select\\.declaredOnly: got string, expected a selector \\(a record built by gen-select's constructors\\)$";
      };
    };
    test-matching-refuses-what-the-door-refuses = {
      expr =
        assert sel.matching sel.star ctx [ kid ] == [ kid ];
        sel.matching (sel.when (_: _: throw "PLANT")) ctx [ kid ];
      expectedError = {
        type = "ThrownError";
        msg = refusedTag "when" "it applies a caller's function to the node and its context";
      };
    };
    test-matching-refuses-a-non-list = {
      expr =
        assert sel.matching sel.star ctx [ kid ] == [ kid ];
        sel.matching sel.star ctx kid;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-select\\.matching: `ids` must be a list of node ids; got string\\.$";
      };
    };
  };

  flake.testsError.contained-as = {
    test-registry-without-a-key-is-label-blind = {
      expr =
        assert live;
        sel.matches needles "a" registry;
      expectedError = {
        type = "ThrownError";
        msg = blindMsg;
      };
    };
    test-registry-plain-key-does-not-forge = {
      expr =
        assert live;
        sel.matches needles "b" registry;
      expectedError = {
        type = "ThrownError";
        msg = blindMsg;
      };
    };
    test-registry-reserved-key-does-not-forge = {
      expr =
        assert live;
        sel.matches needles "c" registry;
      expectedError = {
        type = "ThrownError";
        msg = blindMsg;
      };
    };
    test-product-reserved-key-does-not-forge = {
      expr =
        assert live;
        sel.matches needles "x" product;
      expectedError = {
        type = "ThrownError";
        msg = blindMsg;
      };
    };
    test-a-hand-context-without-the-accessor-is-label-blind = {
      expr =
        assert sel.adapters.graph.mkPredicate needles (hand // { containedAs = _: "needles"; }) "x";
        sel.adapters.graph.mkPredicate needles hand "x";
      expectedError = {
        type = "ThrownError";
        msg = blindMsg;
      };
    };
    test-a-wrongly-typed-label-is-refused = {
      expr =
        assert live;
        sel.matches needles kid (ctxWith {
          containedAs = _: 5;
        });
      expectedError = {
        type = "ThrownError";
        msg = "^gen-select: sel\\.containedAs read a label for node h/needles/m that is a int, not a string or null\\.$";
      };
    };
    test-a-throwing-label-propagates = {
      expr =
        assert live;
        sel.matches needles kid (ctxWith {
          containedAs = _: throw "probe: label-boom";
        });
      expectedError = {
        type = "ThrownError";
        msg = "^probe: label-boom$";
      };
    };
    test-a-non-string-label-argument-is-refused = {
      expr =
        assert live;
        sel.containedAs 5;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-select: sel\\.containedAs expects a label string; got int\\.$";
      };
    };
    test-a-non-function-accessor-is-refused = {
      expr =
        assert live;
        (ctxWith { containedAs = "needles"; }).inFlight;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-select: adapters\\.scope\\.mkContext's `containedAs` must be a function \\(id -> label \\| null\\); got string\\.$";
      };
    };
    test-an-unknown-inflight-name-lists-the-label-accessor = {
      expr =
        assert sel.matches (sel.attrs { kind = "needle"; }) kid (ctxWith {
          inFlight = [ "containedAs" ];
        });
        sel.matches needles kid (ctxWith {
          inFlight = [ "bogus" ];
        });
      expectedError = {
        type = "ThrownError";
        msg = "^gen-select: sel\\.containedAs's context declares `inFlight` naming an accessor gen-select does not have \\(bogus\\); the accessor set is data parent children ancestors siblings containedAs\\.$";
      };
    };
    test-in-flight-parent = derived (sel.not (sel.parentMatches sel.star)) "b" "not" "parent";
    test-in-flight-ancestors = derived (sel.not (sel.within sel.star)) "b" "not" "ancestors";
    test-in-flight-children = derived (sel.not (sel.has sel.star)) "a" "not" "children";
    test-in-flight-siblings = derived (sel.when (id: c: c.siblings id == [ ])) "b" "when" "siblings";
    test-the-label-in-flight-refuses-at-the-top-level = {
      expr =
        assert sel.matches needles kid (ctxWith {
          inFlight = [ "data" ];
        });
        sel.matches needles kid (ctxWith {
          inFlight = [ "containedAs" ];
        });
      expectedError = {
        type = "ThrownError";
        msg = nonMonotone "containedAs";
      };
    };
    test-the-label-in-flight-refuses-under-not = {
      expr =
        assert sel.matches (sel.not (sel.containedAs "pins")) kid (ctxWith {
          inFlight = [ "parent" ];
        });
        sel.matches (sel.not (sel.containedAs "pins")) kid (ctxWith {
          inFlight = [ "containedAs" ];
        });
      expectedError = {
        type = "ThrownError";
        msg = nonMonotone "not";
      };
    };
  };
}
