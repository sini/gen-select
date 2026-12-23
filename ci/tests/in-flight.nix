{ genSelect, ... }:
let
  s = genSelect;
  mk =
    adapter: nodes: inFlight: poison:
    let
      parent =
        i:
        if poison then
          throw "parent forced"
        else if i == "a" then
          null
        else
          "a";
      data = _: { ok = true; };
    in
    s.adapters.${adapter}.mkContext (
      {
        inherit inFlight;
      }
      // {
        registry = { inherit nodes parent data; };
        product = {
          nodeIds = nodes;
          inherit parent;
          coordsFor = _: { };
          dataFor = data;
        };
        scope = {
          node = i: { parent = parent i; };
          project = data;
          childrenIds =
            i:
            if poison then
              throw "children forced"
            else if i == "a" then
              builtins.tail nodes
            else
              [ ];
        };
      }
      .${adapter}
    );
  t =
    x:
    let
      r = builtins.tryEval (builtins.deepSeq x x);
    in
    if r.success then r.value else "R";
  sib = s.when (i: c: c.siblings i == [ ]);
  up = s.not (s.within s.star);
  down = s.not (s.has s.star);
  ids = [
    "a"
    "b"
  ];
  row =
    adapter: names:
    let
      c = mk adapter ids names false;
      m = q: i: t (s.matches q i c);
      many = q: t (s.matching q c ids);
    in
    [
      (m (s.not (s.parentMatches s.star)) "b")
      (m up "b")
      (m down "a")
      (m sib "b")
      (m (s.within s.star) "b")
      (m (s.has s.star) "a")
      (m (s.not (s.attrs { })) "b")
      (many up)
      (many down)
    ];
  all = [
    "parent"
    "children"
    "siblings"
    "ancestors"
  ];
  protected = [
    "R"
    "R"
    "R"
    "R"
    true
    true
    false
    "R"
    "R"
  ];
  check =
    adapter:
    let
      grow =
        names:
        map (nodes: t (s.matches sib "b" (mk adapter nodes names false))) [
          ids
          (ids ++ [ "c" ])
        ];
      poison = mk adapter ids [ "parent" ] true;
    in
    {
      frozen = {
        expr = row adapter [ ];
        expected = [
          false
          false
          false
          true
          true
          true
          false
          [ "a" ]
          [ "b" ]
        ];
      };
      parent = {
        expr = row adapter [ "parent" ];
        expected =
          if adapter == "scope" then
            [
              "R"
              "R"
              false
              "R"
              true
              true
              false
              "R"
              [ "b" ]
            ]
          else
            protected;
      };
      children = {
        expr = row adapter [ "children" ];
        expected = [
          false
          false
          "R"
          "R"
          true
          true
          false
          [ "a" ]
          "R"
        ];
      };
      full = {
        expr = row adapter all;
        expected = protected;
      };
      growing = {
        expr = [
          (grow [ ])
          (grow [ "children" ])
        ];
        expected = [
          [
            true
            false
          ]
          [
            "R"
            "R"
          ]
        ];
      };
      lazy = {
        expr = builtins.deepSeq poison.inFlight (s.matches (s.not (s.attrs { ok = true; })) "b" poison);
        expected = false;
      };
    };
in
{
  flake.tests.in-flight = builtins.listToAttrs (
    builtins.concatMap
      (
        adapter:
        let
          cases = check adapter;
        in
        map (k: {
          name = "test-${adapter}-${k}";
          value = cases.${k};
        }) (builtins.attrNames cases)
      )
      [
        "registry"
        "scope"
        "product"
      ]
  );
}
