# A node whose own kind value is a `//` copy keeps the kind's mark while changing what the mark
# stands for. gen-schema's `kindEq` refuses it, so every reader of a node's kind refuses it too:
# `sel.kind`, `sel.subkind` (direct and through an ancestor), a product cell's coordinate kind, a
# gen-scope node's kind value, and `matching`, which reuses one node's answer for another. A
# content-equal rebind is the constructed value and is served. Each refusal stands beside the honest
# node answering through the same reader; the messages are pinned in `ci/tests-error.nix`.
{
  genSelect,
  genScope,
  genSchema,
  genMerge,
  ...
}:
let
  sel = genSelect;

  str = genMerge.mkOption { type = genMerge.types.str; };
  kinds = genMerge.evalModuleTree { } [
    {
      options.schema = genSchema.mkSchemaOption {
        computed = _: _: {
          # a field nothing here reads, throwing: an honest kind carrying it is still served
          gauge = {
            boom = throw "PLANT-gauge";
            ok = 1;
          };
        };
      };
    }
    {
      config.schema.teapot.options.spout = str;
      config.schema.saucer.options.rim = str;
      config.schema.kettle.inherits = [ "teapot" ];
    }
  ];
  inherit (kinds.config.schema) teapot saucer kettle;

  copies = k: {
    data = k // {
      glaze = "blue";
    };
    description = k // {
      description = "other";
    };
    options = k // {
      options = k.options // {
        lid = str;
      };
    };
    parent = k // {
      parent = "saucer";
    };
    ancestors = k // {
      __kindAncestors = k.__kindAncestors // {
        x = saucer;
      };
    };
    stampless = removeAttrs k [ "__kindSelf" ];
  };
  served = k: {
    honest = k;
    unchanged = k // { };
    rebound = k // {
      inherit (k) options;
    };
  };

  entry = {
    id_hash = "e1";
  };
  ctxOf =
    kindOf: ids:
    sel.adapters.registry.mkContext {
      nodes = ids;
      data = _: { };
      parent = _: null;
      kindFor = kindOf;
      entryFor = _: entry;
    };
  one = v: ctxOf (_: v) [ "n" ];
  # `a` holds the honest kind and is met first, so `matching` decides the class at it
  pair =
    k: v:
    ctxOf (id: if id == "a" then k else v) [
      "a"
      "b"
    ];
  cell =
    v:
    sel.adapters.product.mkContext {
      nodeIds = [ "c" ];
      coordsFor = _: { d = entry; };
      kinds.d = v;
    };
  scoped =
    v:
    sel.adapters.scope.mkContext {
      node = _: {
        parent = null;
        kind = "teapot";
        kindValue = v;
        decls = { };
      };
      childrenIds = _: [ ];
      entryFor = _: entry;
    };

  tr =
    x:
    let
      r = builtins.tryEval (builtins.deepSeq x x);
    in
    if r.success then r.value else "REFUSED";
  readers = v: {
    kind = tr (sel.matches (sel.kind teapot) "n" (one v));
    notKind = tr (sel.matches (sel.not (sel.kind teapot)) "n" (one v));
    subkind = tr (sel.matches (sel.subkind teapot) "n" (one v));
    matching = tr (sel.matching (sel.kind teapot) (one v) [ "n" ]);
    matchingAfter = tr (
      sel.matching (sel.kind teapot) (pair teapot v) [
        "a"
        "b"
      ]
    );
    scope = tr (sel.matches (sel.kind teapot) "n" (scoped v));
  };
  # A coordinate reads the node's kind only at a sealed stamp, so the coordinate arm has its own
  # sealed kind: an option default is open content. At an unsealed kind the entry's stamp alone
  # decides, so `coord` and `sel.node` take an entry under a copied kind and nothing here says
  # otherwise.
  ladle =
    (genSchema.evalSchema { } [
      {
        config.schema.ladle.options.c = genMerge.mkOption {
          type = genMerge.types.str;
          default = "1";
        };
      }
    ]).ladle;
  coordReaders = v: tr (sel.matches (sel.adapters.product.coord "d" ladle entry) "c" (cell v));

  answers = {
    kind = true;
    notKind = false;
    subkind = true;
    matching = [ "n" ];
    matchingAfter = [
      "a"
      "b"
    ];
    scope = true;
  };
  refusals = builtins.mapAttrs (_: _: "REFUSED") answers;
in
{
  flake.tests.kind-copy = {
    test-a-changed-copy-is-refused = {
      expr = builtins.mapAttrs (_: readers) (copies teapot);
      expected = builtins.mapAttrs (_: _: refusals) (copies teapot);
    };

    test-the-honest-kind-and-a-content-equal-rebind-are-served = {
      expr = builtins.mapAttrs (_: readers) (served teapot);
      expected = builtins.mapAttrs (_: _: answers) (served teapot);
    };

    # `kettle` inherits `teapot`, so the hit is in the node's ancestor map: the node's own kind
    # value is what the copy changed.
    test-a-changed-copy-of-a-subkind-is-refused = {
      expr = builtins.mapAttrs (_: v: tr (sel.matches (sel.subkind teapot) "n" (one v))) (
        copies kettle // served kettle
      );
      expected =
        builtins.mapAttrs (_: _: "REFUSED") (copies kettle)
        // builtins.mapAttrs (_: _: true) (served kettle);
    };

    test-a-coordinate-kind-copy-is-refused-at-the-cell = {
      expr = {
        honest = coordReaders ladle;
        copy = coordReaders (ladle // { glaze = "blue"; });
      };
      expected = {
        honest = true;
        copy = "REFUSED";
      };
    };

    # The selector side of a coordinate takes the same door `sel.node` takes.
    test-a-coordinate-selector-over-a-copy-is-refused = {
      expr = {
        honest = tr (sel.matches (sel.adapters.product.coord "d" teapot entry) "c" (cell teapot));
        copy = tr (
          sel.matches (sel.adapters.product.coord "d" (teapot // { glaze = "blue"; }) entry) "c" (cell teapot)
        );
      };
      expected = {
        honest = true;
        copy = "REFUSED";
      };
    };

    # A node of another kind has its kind value unread: a copy of `saucer` whose added field throws
    # answers `false` under `sel.kind teapot`, and under `sel.subkind teapot`.
    test-a-node-of-another-kind-is-not-read = {
      expr =
        let
          v = saucer // {
            glaze = throw "PLANT-another-kind";
          };
        in
        {
          kind = tr (sel.matches (sel.kind teapot) "n" (one v));
          subkind = tr (sel.matches (sel.subkind teapot) "n" (one v));
          matching = tr (sel.matching (sel.kind teapot) (one v) [ "n" ]);
          matchingAfter = tr (
            sel.matching (sel.kind teapot) (pair teapot v) [
              "a"
              "b"
            ]
          );
        };
      expected = {
        kind = false;
        subkind = false;
        matching = [ ];
        matchingAfter = [ "a" ];
      };
    };

    # Two different copies of one kind share its mark. Neither answers for the other: `a` keeps the
    # map, so `subkind saucer` misses it and the conjunction stops there; `b` claims `saucer` in its
    # map, so the matcher reaches a hit on it and refuses, and the set form refuses with it.
    test-matching-reuses-no-copys-answer-for-another-copy = {
      expr =
        let
          a = kettle // {
            glaze = "a";
          };
          b = kettle // {
            __kindAncestors = kettle.__kindAncestors // {
              ${saucer.__mint.minted} = saucer;
            };
          };
          s = sel.and [
            (sel.subkind saucer)
            (sel.subkind teapot)
          ];
          ctx = ctxOf (id: if id == "a" then a else b) [
            "a"
            "b"
          ];
        in
        {
          first = tr (sel.matches s "a" ctx);
          second = tr (sel.matches s "b" ctx);
          together = tr (
            sel.matching s ctx [
              "a"
              "b"
            ]
          );
        };
      expected = {
        first = false;
        second = "REFUSED";
        together = "REFUSED";
      };
    };

    # A node whose kind carries no ancestor map is one `subkind` cannot answer for. Behind a node of
    # the same kind the selector does not meet, the set form refuses as the per-node filter does,
    # whether the map was removed from the kind value or a hand projection never carried one.
    test-matching-refuses-a-node-with-no-ancestor-map = {
      expr =
        let
          s = sel.subkind teapot;
          over =
            ctx:
            let
              ids = [
                "a"
                "b"
              ];
            in
            {
              perNode = tr (builtins.filter (i: sel.matches s i ctx) ids);
              matching = tr (sel.matching s ctx ids);
            };
          honest = ctxOf (_: saucer) [
            "a"
            "b"
          ];
          hand = honest // {
            data =
              i:
              let
                d = honest.data i;
              in
              if i == "a" then
                d
              else
                d
                // {
                  __identity = d.__identity // {
                    # no map under either spelling: the adapters' `value`, or a hand-carried `ancestors`
                    kind = removeAttrs d.__identity.kind [
                      "ancestors"
                      "value"
                    ];
                  };
                };
          };
        in
        {
          dropped = over (
            ctxOf (i: if i == "a" then saucer else removeAttrs saucer [ "__kindAncestors" ]) [
              "a"
              "b"
            ]
          );
          handProjection = over hand;
        };
      expected =
        let
          refused = {
            perNode = "REFUSED";
            matching = "REFUSED";
          };
        in
        {
          dropped = refused;
          handProjection = refused;
        };
    };

    # `matching` reuses one node's answer for another of its class. A kind no selector meets is not
    # compared, so a field of it that `abort`s stays unread, as under the per-node filter.
    test-matching-reads-no-kind-the-selector-does-not-meet = {
      expr =
        let
          v = saucer // {
            glaze = abort "PLANT-unmet-kind";
          };
        in
        sel.matching (sel.not (sel.kind teapot))
          (ctxOf (_: v) [
            "a"
            "b"
          ])
          [
            "a"
            "b"
          ];
      expected = [
        "a"
        "b"
      ];
    };
  };
}
