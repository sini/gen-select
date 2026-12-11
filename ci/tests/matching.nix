# THE LABEL-PATH LEVER (den-hoag-f77c8 U1b, B3; design gate v1 G2). `matching selector ctx ids` is
# `filter (id: matches selector id ctx) ids`, deciding a `has`-free selector once per class of the
# (kind, label) path from the root. Each fixture is checked against the per-node filter, beside two
# cell-local mutant levers that must disagree with it: one keyed by the label path alone (unsound
# when two roots share a label and differ in kind), and one that puts `has` on the lever (unsound:
# `has` reads children, which the path does not decide).
{
  lib,
  genSelect,
  genSchema,
  genMerge,
  ...
}:
let
  sel = genSelect;
  inherit (genMerge) mkOption types;
  schema = genSchema.evalSchema { } [
    {
      config.schema.thimble.options.c = mkOption {
        type = types.str;
        default = "1";
      };
      config.schema.bobbin.options.c = mkOption {
        type = types.str;
        default = "1";
      };
      config.schema.needle.options.c = mkOption {
        type = types.str;
        default = "1";
      };
    }
  ];
  node = kind: label: parent: { inherit kind label parent; };
  tables = {
    # one root registry `hosts` (thimble), each host one nested `needles` child (needle): the control
    one = {
      "hosts/x" = node schema.thimble "hosts" null;
      "hosts/y" = node schema.thimble "hosts" null;
      "hosts/x/needles/m" = node schema.needle "needles" "hosts/x";
      "hosts/y/needles/m" = node schema.needle "needles" "hosts/y";
    };
    # two roots sharing the leaf label `hosts`, one thimble and one bobbin
    two = {
      "hosts/x" = node schema.thimble "hosts" null;
      "hosts/y" = node schema.bobbin "hosts" null;
    };
    # h0 holds one needle and h1 none: `has` reads children
    has = {
      "hosts/h0" = node schema.thimble "hosts" null;
      "hosts/h1" = node schema.thimble "hosts" null;
      "hosts/h0/needles/m" = node schema.needle "needles" "hosts/h0";
    };
  };
  fixture =
    name:
    let
      tbl = tables.${name};
      ids = builtins.attrNames tbl;
    in
    {
      inherit tbl ids;
      ctx =
        sel.adapters.registry.mkContext {
          nodes = ids;
          data = _: { };
          parent = id: tbl.${id}.parent;
          kindFor = id: tbl.${id}.kind;
          entryFor = _: { id_hash = throw "PLANT-identity-demanded"; };
        }
        // {
          children = id: builtins.filter (c: tbl.${c}.parent == id) ids;
          containedAs = id: tbl.${id}.label;
        };
    };
  perNode = f: s: builtins.filter (id: sel.matches s id f.ctx) f.ids;
  # A cell-local lever over a given class key: decide the first id met per class, reuse the answer.
  leverBy =
    key: f: s:
    let
      path =
        id:
        let
          r = f.tbl.${id};
        in
        (if r.parent == null then "" else path r.parent + "/") + key r;
      decided = builtins.mapAttrs (_: rep: sel.matches s rep f.ctx) (
        builtins.listToAttrs (
          map (id: {
            name = path id;
            value = id;
          }) f.ids
        )
      );
    in
    builtins.filter (id: decided.${path id}) f.ids;
  labelKey = r: r.label;
  kindLabelKey = r: "${r.kind.kind}:${r.label}";
  selectors = {
    kindThimble = sel.kind schema.thimble;
    labelled = sel.and [
      (sel.kind schema.thimble)
      (sel.containedAs "hosts")
    ];
    nested = sel.child {
      parent = sel.kind schema.thimble;
      child = sel.containedAs "needles";
    };
    hasNeedle = sel.has (sel.kind schema.needle);
  };
  # Two `host` kinds differing only at a sealed component (an option typed with a nixpkgs `lib.types`
  # type) mint ONE mark, and the matcher refuses the pair by name. Two roots under one label, one of
  # each kind, fall in one (mark, label) class.
  mkHost =
    t:
    (genSchema.evalSchema { } [ { config.schema.host.options.addr = mkOption { type = t; }; } ]).host;
  kS = mkHost lib.types.str;
  kI = mkHost lib.types.int;
  sealedPair =
    let
      tbl = {
        "hosts/a" = node kS "hosts" null;
        "hosts/b" = node kI "hosts" null;
      };
    in
    {
      inherit tbl;
      ids = builtins.attrNames tbl;
    };
  sealedCtx = sel.adapters.registry.mkContext {
    nodes = sealedPair.ids;
    data = _: { };
    parent = _: null;
    kindFor = id: sealedPair.tbl.${id}.kind;
    entryFor = _: { id_hash = throw "PLANT-identity-demanded"; };
  };
  refusedV = v: !(builtins.tryEval (builtins.deepSeq v v)).success;
  razor = name: s: sel.matching s (fixture name).ctx (fixture name).ids == perNode (fixture name) s;
in
{
  flake.tests.matching = {
    # The published lever equals the per-node filter on every fixture and selector.
    test-matching-equals-the-per-node-filter = {
      expr = builtins.mapAttrs (
        _: s:
        map (n: razor n s) [
          "one"
          "two"
          "has"
        ]
      ) selectors;
      expected = builtins.mapAttrs (_: _: [
        true
        true
        true
      ]) selectors;
    };
    test-two-roots-sharing-a-label-select-by-kind = {
      expr = sel.matching selectors.kindThimble (fixture "two").ctx (fixture "two").ids;
      expected = [ "hosts/x" ];
    };
    # RED arm: keyed by the label path alone, the lever selects both roots.
    test-mutant-keyed-by-label-alone-disagrees = {
      expr = {
        sel = leverBy labelKey (fixture "two") selectors.kindThimble;
        razor =
          leverBy labelKey (fixture "two") selectors.kindThimble
          == perNode (fixture "two") selectors.kindThimble;
      };
      expected = {
        sel = [
          "hosts/x"
          "hosts/y"
        ];
        razor = false;
      };
    };
    # GREEN reference: keyed by (kind, label), the cell-local lever agrees on every fixture.
    test-reference-keyed-by-kind-and-label-agrees = {
      expr =
        map
          (
            n:
            leverBy kindLabelKey (fixture n) selectors.kindThimble == perNode (fixture n) selectors.kindThimble
          )
          [
            "one"
            "two"
            "has"
          ];
      expected = [
        true
        true
        true
      ];
    };
    # `has` cannot ride the lever: a mutant that puts it there disagrees; `matching` matches per node.
    test-has-on-the-lever-disagrees = {
      expr = {
        mutant =
          leverBy kindLabelKey (fixture "has") selectors.hasNeedle
          == perNode (fixture "has") selectors.hasNeedle;
        matching = sel.matching selectors.hasNeedle (fixture "has").ctx (fixture "has").ids;
      };
      expected = {
        mutant = false;
        matching = [ "hosts/h0" ];
      };
    };
    # Same mark, different sealed subjects: the per-node matcher refuses the second root by name, so
    # `matching` must too, not reuse the first root's answer. A selector of another kind's mark
    # decides both `false` without a refusal, per node and in the set alike.
    test-a-sealed-collision-in-one-class-is-not-reused = {
      expr = {
        marksEqual = (sel.kind kS).identity == (sel.kind kI).identity;
        perNode = refusedV (builtins.filter (id: sel.matches (sel.kind kS) id sealedCtx) sealedPair.ids);
        matching = refusedV (sel.matching (sel.kind kS) sealedCtx sealedPair.ids);
        otherMark = sel.matching (sel.kind schema.needle) sealedCtx sealedPair.ids;
      };
      expected = {
        marksEqual = true;
        perNode = true;
        matching = true;
        otherMark = [ ];
      };
    };
    # A selector the door refuses never reaches the lever.
    test-a-refused-selector-is-refused-by-matching = {
      expr =
        !(builtins.tryEval (
          builtins.deepSeq (sel.matching (sel.when (_: _: true)) (fixture "one").ctx (fixture "one").ids) null
        )).success;
      expected = true;
    };
  };
}
