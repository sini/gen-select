# THE LABEL OPERATOR AND THE SCOPE ADAPTER'S LABEL ACCESSOR (den-hoag-f77c8 U1b, B2 and B7).
# `sel.containedAs l` matches a node whose incoming containment edge is labelled `l`. The label is
# read through the context's `containedAs` accessor, which only the scope adapter carries, supplied
# by its caller from gen-scope's query (`containedAs = genScope.containedAs <evaluation>`, the
# `childrenIds` pattern). No record field is read. The refusals' messages are
# `ci/tests-error-door.nix`'s cells; these are the admitting half, each refusal's boolean beside it.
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
  refused = v: !(builtins.tryEval (builtins.deepSeq v v)).success;

  schema = genSchema.evalSchema { } [
    {
      config.schema.needle.options.c = genMerge.mkOption {
        type = genMerge.types.str;
        default = "1";
      };
      config.schema.host.options.c = genMerge.mkOption {
        type = genMerge.types.str;
        default = "1";
      };
      config.schema.loose.options.c = genMerge.mkOption {
        type = genMerge.types.str;
        default = "1";
      };
    }
  ];

  # U1a's A2 fixture: one host `h` (root label `hosts`) whose kind declares two entries producing
  # one kind, `needles` and `pins`, and an unlabelled root `r0` of a kind that spawns nothing. The `pins` child's decls spell the
  # other label (B7.3): the query, not the decl, decides.
  leafAt = label: key: decls: _self: id: {
    "${id}/${label}/${key}" = {
      inherit decls;
    };
  };
  scope = S.mkRoots {
    kinds = S.mkKinds [
      (S.mkKind { kindValue = schema.needle; } "needle")
      (S.mkKind { kindValue = schema.loose; } "loose")
      (S.mkKind {
        kindValue = schema.host;
        below = [ "needle" ];
        spawns.needles = {
          produced = "needle";
          builder = leafAt "needles" "m" { };
        };
        spawns.pins = {
          produced = "needle";
          builder = leafAt "pins" "p" { containedAs = "needles"; };
        };
      } "host")
    ];
    parentGraph = S.graph.overlays [
      (S.graph.node "h")
      (S.graph.node "r0")
    ];
    kindById = {
      h = "host";
      r0 = "loose";
    };
    containedAs.h = "hosts";
  };
  ev = S.eval {
    parseParent =
      id:
      if id == "h" || id == "r0" then
        null
      else
        builtins.head (builtins.filter builtins.isString (builtins.split "/" id));
  } { children = _: _: { }; } scope;
  ids = ev.allNodeIds;
  ctxWith =
    extra:
    sel.adapters.scope.mkContext (
      {
        inherit (ev) node;
        childrenIds = S.childrenIds ev;
        entryFor = id: ev.node id;
        containedAs = S.containedAs ev;
      }
      // extra
    );
  ctx = ctxWith { };
  blind = sel.adapters.scope.mkContext {
    inherit (ev) node;
    childrenIds = S.childrenIds ev;
    entryFor = id: ev.node id;
  };
  m =
    s: id: c:
    sel.matches s id c;
  perNode = s: c: builtins.filter (id: m s id c) ids;
  needles = sel.containedAs "needles";
  pins = sel.containedAs "pins";

  # Non-scope contexts (B7.2, B7.3): user data that spells the label, under a plain and a reserved key.
  regData = {
    a = {
      name = "a";
    };
    b = {
      name = "b";
      containedAs = "needles";
    };
    c = {
      name = "c";
      __containedAs = "needles";
    };
  };
  rc = sel.adapters.registry.mkContext {
    nodes = builtins.attrNames regData;
    data = id: regData.${id};
    parent = _: null;
  };
  pc = sel.adapters.product.mkContext {
    nodeIds = [ "x" ];
    coordsFor = _: { };
    dataFor = _: {
      __containedAs = "needles";
      name = "x";
    };
  };
  hand = {
    data = _: { __containedAs = "needles"; };
    parent = _: null;
    children = _: [ ];
    ancestors = _: [ ];
    siblings = _: [ ];
  };
  # A hand context that supplies the accessor: believed (the trust sits in the provider).
  handWith = l: hand // { containedAs = _: l; };
in
{
  flake.tests.contained-as = {
    # B2: over U1a's query on a real evaluation.
    test-the-query-labels-every-node = {
      expr = map (S.containedAs ev) ids;
      expected = [
        "hosts"
        "needles"
        "pins"
        null
      ];
    };
    test-label-selects-exactly-the-needles-children = {
      expr = {
        per = perNode needles ctx;
        set = sel.matching needles ctx ids;
      };
      expected = {
        per = [ "h/needles/m" ];
        set = [ "h/needles/m" ];
      };
    };
    test-kind-selects-both-sets = {
      expr = sel.matching (sel.kind schema.needle) ctx ids;
      expected = [
        "h/needles/m"
        "h/pins/p"
      ];
    };
    test-a-label-blind-context-is-refused = {
      expr = {
        label = refused (m needles "h/needles/m" blind);
        # the same context answers every other selector
        kind = m (sel.kind schema.needle) "h/needles/m" blind;
        attrs = m (sel.attrs { kind = "needle"; }) "h/needles/m" blind;
      };
      expected = {
        label = true;
        kind = true;
        attrs = true;
      };
    };

    # B7.1, on the scope adapter.
    test-scope-match-nomatch-and-absent = {
      expr = {
        match = m needles "h/needles/m" ctx;
        nomatch = m needles "h/pins/p" ctx;
        absent = m needles "r0" ctx;
      };
      expected = {
        match = true;
        nomatch = false;
        absent = false;
      };
    };
    test-scope-wrong-type-and-throwing-label-refuse = {
      expr = {
        wrongType = refused (
          m needles "h" (ctxWith {
            containedAs = _: 5;
          })
        );
        throwing = refused (
          m needles "h" (ctxWith {
            containedAs = _: throw "probe: label-boom";
          })
        );
      };
      expected = {
        wrongType = true;
        throwing = true;
      };
    };
    test-scope-composed-label-selectors = {
      expr = {
        child = m (sel.child {
          parent = sel.containedAs "hosts";
          child = needles;
        }) "h/needles/m" ctx;
        not = m (sel.not pins) "h/needles/m" ctx;
        parentMatches = m (sel.parentMatches pins) "h/needles/m" ctx;
      };
      expected = {
        child = true;
        not = true;
        parentMatches = false;
      };
    };
    test-a-non-string-constructor-argument-is-refused = {
      expr = map (v: refused (sel.containedAs v)) [
        5
        null
        { }
      ];
      expected = [
        true
        true
        true
      ];
    };
    test-a-non-function-accessor-is-refused-at-mkContext = {
      expr = {
        string = refused (ctxWith { containedAs = "needles"; }).inFlight;
        absent = (blind ? containedAs);
        present = (ctx ? containedAs);
      };
      expected = {
        string = true;
        absent = false;
        present = true;
      };
    };

    # B7.2, every non-scope adapter refuses by name, and only on `containedAs`.
    test-non-scope-contexts-refuse-the-label = {
      expr = map refused [
        (m needles "a" rc)
        (m needles "b" rc)
        (m needles "c" rc)
        (m needles "x" pc)
        (sel.adapters.graph.mkPredicate needles hand "x")
      ];
      expected = [
        true
        true
        true
        true
        true
      ];
    };
    test-program-bodies-read-no-context = {
      expr = sel.adapters.program.bodies (s: "${s.__sel}:${s.label or "?"}") (
        sel.and [
          needles
          (sel.not pins)
        ]
      );
      expected = [
        {
          pos = [ "containedAs:needles" ];
          neg = [ "containedAs:pins" ];
        }
      ];
    };
    test-every-other-selector-is-untouched = {
      expr = {
        registry = m (sel.attrs { name = "a"; }) "a" rc;
        product = m (sel.attrs { name = "x"; }) "x" pc;
        scope = m (sel.attrs { kind = "needle"; }) "h/needles/m" ctx;
        scopeParent = m (sel.parentMatches (sel.attrs { kind = "host"; })) "h/needles/m" ctx;
      };
      expected = {
        registry = true;
        product = true;
        scope = true;
        scopeParent = true;
      };
    };

    # B7.3, caller data does not forge a label.
    test-the-query-wins-over-a-decl-spelling-the-label = {
      expr = {
        label = m needles "h/pins/p" ctx;
        decl = m (sel.attrs { containedAs = "needles"; }) "h/pins/p" ctx;
      };
      expected = {
        label = false;
        decl = true;
      };
    };
    # The accessor is trusted: a provider supplying a label is believed. This cell pins where the
    # trust sits (the accessor), not an authentication.
    test-a-supplied-accessor-is-believed = {
      expr = {
        supplied = sel.adapters.graph.mkPredicate needles (handWith "needles") "x";
        other = sel.adapters.graph.mkPredicate needles (handWith "pins") "x";
      };
      expected = {
        supplied = true;
        other = false;
      };
    };

    # B7.4, the in-flight vocabulary.
    test-inflight-accepts-the-label-accessor = {
      expr = m (sel.attrs { kind = "needle"; }) "h/needles/m" (ctxWith {
        inFlight = [ "containedAs" ];
      });
      expected = true;
    };
    test-inflight-label-refuses-at-a-non-monotone-read = {
      expr = {
        top = refused (
          m needles "h/needles/m" (ctxWith {
            inFlight = [ "containedAs" ];
          })
        );
        not = refused (
          m (sel.not pins) "h/needles/m" (ctxWith {
            inFlight = [ "containedAs" ];
          })
        );
        bogus = refused (
          m needles "h/needles/m" (ctxWith {
            inFlight = [ "bogus" ];
          })
        );
      };
      expected = {
        top = true;
        not = true;
        bogus = true;
      };
    };
    test-the-label-is-not-data-nor-the-parent-edge = {
      expr = {
        data = m needles "h/needles/m" (ctxWith {
          inFlight = [ "data" ];
        });
        parent = m needles "h/needles/m" (ctxWith {
          inFlight = [ "parent" ];
        });
      };
      expected = {
        data = true;
        parent = true;
      };
    };

    # selectorEq decides the new tag structurally: the label is the whole payload.
    test-selectorEq-covers-the-label = {
      expr = {
        same = sel.selectorEq needles (sel.containedAs "needles");
        other = sel.selectorEq needles pins;
      };
      expected = {
        same = true;
        other = false;
      };
    };
  };
}
