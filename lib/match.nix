# `kindEq` and `entityEq` are ./default.nix's one kind relation (gen-schema's `kindEq` subject
# through `algebra.sealedCollisionEq`) and one entity relation, handed in so that the matcher and
# `selectorEq` cannot disagree.
{
  kindKey,
  kindEq,
  entityEq,
  selectorKind,
  nodeStamped,
  stamped,
  served,
}:
let
  # Datafun (Arntzenius & Krishnaswami 2016) splits the typing context into a
  # discrete ∆ and a monotone Γ and types every non-monotone operation (¬, =,
  # a caller-supplied function — Fig. 4, lines 349-354) under a CLEARED Γ.
  # gen has no type-level ∆/Γ split, so this clears the *value* instead: a
  # context declares which of its accessors read a graph still under
  # construction (`ctx.inFlight`), and a non-monotone position evaluates
  # under a context in which exactly those accessors refuse by name. A
  # context that declares nothing in flight is unchanged (`discreteCtx` is
  # the identity when `inFlight` is absent or `[ ]`).
  #
  # Two guards ahead of the clearing itself, both closing a way the
  # declaration could fail without saying so: a non-list `inFlight` (e.g. a
  # bare string) would otherwise reach `builtins.listToAttrs` and abort with
  # an uncatchable interpreter error rather than a named, `tryEval`-catchable
  # refusal (ADR-0025 item 1; the house rule this file already states at
  # adapters/scope.nix's `entryFor` throw); an accessor name outside the
  # closed six-name set (e.g. a typo) would otherwise add a dead key and
  # clear nothing — byte-identical to declaring no mechanism at all. Both
  # are named refusals, checked in that order (type first, membership
  # second), before any accessor is cleared.
  discreteCtx =
    ctx: tag:
    let
      inFlight = ctx.inFlight or [ ];
      accessors = [
        "data"
        "parent"
        "children"
        "ancestors"
        "siblings"
        "containedAs"
      ];
      unknown = builtins.filter (acc: !(builtins.elem acc accessors)) inFlight;
    in
    if !(builtins.isList inFlight) then
      throw "gen-select: sel.${tag}'s context declares `inFlight` as a ${builtins.typeOf inFlight}, not a list of accessor names. `inFlight` must be a list drawn from ${toString accessors}."
    else if unknown != [ ] then
      throw "gen-select: sel.${tag}'s context declares `inFlight` naming an accessor gen-select does not have (${toString unknown}); the accessor set is ${toString accessors}."
    else if inFlight == [ ] then
      ctx
    else
      ctx
      // builtins.listToAttrs (
        map (acc: {
          name = acc;
          value =
            _:
            throw "gen-select: sel.${tag} observes the in-flight accessor `${acc}` at a NON-MONOTONE position. A selector may not observe a graph under construction negatively: a query observes reached declarations only, so negation reads only what an earlier stratum settled (Datafun's discrete/monotone separation). Either evaluate this selector against the materialized projection, or freeze the inputs this accessor depends on before removing their declarations from `inFlight`.";
        }) inFlight
      )
      // {
        inFlight = [ ];
      };

  # The node's projected kind KEY for `sel.node` at a sealed stamp, or a refusal by name. The guards
  # are the `sel.kind` arm's; that arm keeps its inline copy because routing it through this call
  # measured +46 to +80 bytes per node on kindMatch. A record that omits `kind`
  # is kind-blind exactly as `kind = null` is: before (β) `sel.node` never read the field, so an
  # entity-only hand projection had no reason to carry it, and a bare `.kind` would abort
  # uncatchably on it rather than refuse by name.
  nodeKindKey =
    tag: id: data:
    let
      k = data.__identity.kind or null;
    in
    if k == null then
      throw "gen-select: sel.${tag} matched against a kind-blind projection (node ${id} is entity-backed but __identity.kind is null or absent). Pass the registry adapter's `kind` argument, supply a `kindFor`, or use a kind-bearing projection."
    else if builtins.isString k then
      # A name compared against a minted identity never matches: the A1 silent never-match.
      throw
        "gen-select: sel.${tag} matched against a projection whose __identity.kind for node ${id} is the kind name \"${k}\"; a kind name is a reference, not a kind declaration. Project the kind's key (the registry adapter's `kind`/`kindFor` take the kind value)."
    else if !(builtins.isAttrs k && k ? identity && k ? name && k ? sealed) then
      throw "gen-select: sel.${tag} matched against a projection whose __identity.kind for node ${id} is not a kind key ({ identity; name; sealed; }, what the registry adapter projects from a kind value); got ${builtins.typeOf k}."
    else
      k;

  matchOne =
    selector: id: ctx:
    let
      # A non-selector is a wrong-form argument, refused by name and catchably (grammar R10 rule 2:
      # `star`, `attrs` and `any` are other members' names too, and handing one of those here must
      # not abort on the `__sel` read).
      tag =
        if builtins.isAttrs selector && selector ? __sel then
          selector.__sel
        else
          throw "gen-select.matches: got ${builtins.typeOf selector}${
            if builtins.isAttrs selector then " with no `__sel`" else ""
          }, expected a selector (a record built by gen-select's constructors)";
    in
    if tag == "star" then
      true

    else if tag == "attrs" then
      let
        a = selector.a;
        data = (discreteCtx ctx "attrs").data id;
      in
      builtins.all (k: data ? ${k} && data.${k} == a.${k}) (builtins.attrNames a)

    else if tag == "and" then
      builtins.all (s: matchOne s id ctx) selector.selectors

    else if tag == "any" then
      builtins.any (s: matchOne s id ctx) selector.selectors

    else if tag == "not" then
      !(matchOne selector.selector id (discreteCtx ctx "not"))

    else if tag == "has" then
      builtins.any (childId: matchOne selector.selector childId ctx) (ctx.children id)

    else if tag == "within" then
      builtins.any (ancId: matchOne selector.selector ancId ctx) (ctx.ancestors id)

    else if tag == "parentMatches" then
      let
        p = (discreteCtx ctx "parentMatches").parent id;
      in
      if p == null then false else matchOne selector.selector p ctx

    else if tag == "entity" then
      # Identity match against the projected __identity record. Absence of the
      # key marks an identity-blind context — a projection gap, loud not silent (the
      # 2026-06-09 readiness audit's A1 silent-never-match failure class). `null` is a
      # well-formed "not entity-backed" node and matches nothing without throwing.
      let
        data = (discreteCtx ctx "node").data id;
      in
      if !(data ? __identity) then
        throw "gen-select: sel.node matched against an identity-blind context (its `data ${id}` has no __identity key). Use adapters.scope.mkContext / adapters.registry.mkContext, or project __identity."
      else if data.__identity == null then
        false
      else if data.__identity.id_hash != selector.id_hash then
        false
      # Equal stamps share one sealed key set (./default.nix `entityEq`); empty, the stamp is the whole
      # identity and the node's kind is not read, so a kind-blind context still answers. The
      # selector's kind is admitted by shape first (./default.nix `selectorKind`).
      else if (selectorKind "gen-select: sel.node" "sel.node kind entry" selector).sealed == { } then
        true
      else
        let
          k = nodeKindKey "node" id data;
        in
        # the served case answers here, as in the `kind` arm; the node is named on the refusing path only
        if k.identity == selector.kind.identity && (builtins.tryEval (served k selector.kind)).value then
          true
        else
          assert k.identity != selector.kind.identity || nodeStamped "gen-select: sel.node: node ${id}" k;
          entityEq "gen-select: sel.node" {
            inherit (data.__identity) id_hash;
            kind = k;
          } selector

    else if tag == "kind" then
      # Kind match — like entity, plus a kind-blind guard: an entity-backed node whose
      # kind the context cannot name (`kind == null`) is a projection gap, not a
      # mismatch. gen-schema instances carry no kind field of their own, so a kind-blind
      # projection would otherwise make every sel.kind silently inert (A1 with the
      # __identity key present, which the identity-blind branch cannot catch).
      let
        data = (discreteCtx ctx "kind").data id;
      in
      if !(data ? __identity) then
        throw "gen-select: sel.kind matched against an identity-blind context (its `data ${id}` has no __identity key). Use adapters.scope.mkContext / adapters.registry.mkContext, or project __identity."
      else if data.__identity == null then
        false
      else if (data.__identity.kind or null) == null then
        # `or null`: a hand projection whose record omits `kind` is kind-blind, and must refuse by
        # name here rather than abort uncatchably on the attribute access.
        throw
          "gen-select: sel.kind matched against a kind-blind projection (node ${id} is entity-backed but __identity.kind is null or absent). Pass the registry adapter's `kind` argument, supply a `kindFor`, or use a kind-bearing projection."
      else if builtins.isString data.__identity.kind then
        # A name compared against a minted identity never matches: the A1 silent never-match.
        # Keeping a name comparison beside the identity one is the silent site-local fallback
        # ADR-0034's rider forbids, so a projection that still carries a name is refused by name.
        throw
          "gen-select: sel.kind matched against a projection whose __identity.kind for node ${id} is the kind name \"${data.__identity.kind}\"; a kind name is a reference, not a kind declaration. Project the kind's key (the registry adapter's `kind`/`kindFor` take the kind value)."
      else if
        !(
          builtins.isAttrs data.__identity.kind
          && data.__identity.kind ? identity
          && data.__identity.kind ? name
          && data.__identity.kind ? sealed
        )
      then
        throw "gen-select: sel.kind matched against a projection whose __identity.kind for node ${id} is not a kind key ({ identity; name; sealed; }, what the registry adapter projects from a kind value); got ${builtins.typeOf data.__identity.kind}."
      else if data.__identity.kind.identity != selector.identity then
        false
      else if (builtins.tryEval (served data.__identity.kind selector)).value then
        true
      else
        assert nodeStamped "gen-select: sel.kind: node ${id}" data.__identity.kind;
        kindEq "gen-select: sel.kind" data.__identity.kind selector

    else if tag == "subkind" then
      # The `kind` arm's guards, then the node's kind or one of its transitive ancestors decided as
      # `sel.kind` decides. The ancestor map is keyed by mark: a miss is `false`, and a
      # hit is decided by `kindEq`, so a same-named parent at another mark never matches and an
      # open-content twin in the lineage is refused by name rather than admitted by its mark. One
      # lookup per node, and one `sealedCollisionEq` on a hit only. A projection with no map cannot
      # answer, so it is refused by name, never read as "no ancestors".
      let
        data = (discreteCtx ctx "subkind").data id;
      in
      if !(data ? __identity) then
        throw "gen-select: sel.subkind matched against an identity-blind context (its `data ${id}` has no __identity key). Use adapters.scope.mkContext / adapters.registry.mkContext, or project __identity."
      else if data.__identity == null then
        false
      else
        let
          k = nodeKindKey "subkind" id data;
          ancestors = k.ancestors or (k.value.__kindAncestors or null);
        in
        if !(builtins.isAttrs ancestors) then
          throw "gen-select: sel.subkind matched against a projection whose __identity.kind for node ${id} carries no ancestor map (`ancestors`, gen-schema's `__kindAncestors`), so whether the node's kind is a subkind cannot be answered. Project the kind with the registry or scope adapter, from a gen-schema that publishes `__kindAncestors`."
        else if k.identity == selector.identity then
          if (builtins.tryEval (served k selector)).value then
            true
          else
            assert nodeStamped "gen-select: sel.subkind: node ${id}" k;
            kindEq "gen-select: sel.subkind" k selector
        else
          let
            a = ancestors.${selector.identity} or null;
          in
          if a == null then
            false
          else
            assert stamped k || nodeStamped "gen-select: sel.subkind: node ${id}" k;
            kindEq "gen-select: sel.subkind" (kindKey a) selector

    else if tag == "coord" then
      # Product-coordinate match (Imrich & Klavžar, Handbook of Product Graphs): a cell
      # is a coordinate tuple; this tests membership of the sub-product fixing one
      # coordinate. Coordinate-blind context throws, the identity-blind twin; a
      # cell lacking the dimension is a legitimate heterogeneous union → false; a
      # coordinate value without id_hash throws on the `.id_hash` access (malformed).
      # At an equal stamp the coordinate is decided as `entity` decides: the
      # selector's kind admitted by shape, the empty-sealed shortcut, then `entityEq` against the
      # context's per-dimension kind (`adapters.product.mkContext`'s `kinds`, published as the
      # context field `coordKinds`). That kind is read only there, so the per-cell cost is unchanged.
      let
        data = (discreteCtx ctx "coord").data id;
      in
      if !(data ? __coords) then
        throw "gen-select: coord matched against a coordinate-blind context (its `data ${id}` has no __coords key). Use adapters.product.mkContext, or project __coords."
      else if !(data.__coords ? ${selector.dim}) then
        false
      else
        let
          c = data.__coords.${selector.dim};
        in
        # A coordinate value without id_hash is a malformed projection, not a mismatch.
        if c ? id_hash then
          if c.id_hash != selector.id_hash then
            false
          else if
            (selectorKind "gen-select: adapters.product.coord" "adapters.product.coord dim kind entry" selector)
            .sealed == { }
          then
            true
          else
            let
              k = (ctx.coordKinds or { }).${selector.dim} or null;
              kind =
                if k == null then
                  throw "gen-select: adapters.product.coord matched against a kind-blind product context (dimension '${selector.dim}' of node ${id} has no kind, and the selector's kind has sealed components). Pass adapters.product.mkContext's `kinds`."
                else if !(builtins.isAttrs k && k ? identity && k ? name && k ? sealed) then
                  throw "gen-select: adapters.product.coord matched against a context whose `coordKinds.${selector.dim}` is not a kind key ({ identity; name; sealed; }, what adapters.product.mkContext projects from `kinds`); got ${builtins.typeOf k}."
                else
                  k;
            in
            if
              kind.identity == selector.kind.identity && (builtins.tryEval (served kind selector.kind)).value
            then
              true
            else
              assert
                kind.identity != selector.kind.identity
                || nodeStamped "gen-select: adapters.product.coord: node ${id}" kind;
              entityEq "gen-select: adapters.product.coord" {
                inherit (c) id_hash;
                inherit kind;
              } selector
        else
          throw "gen-select: coord matched a malformed coordinate value for dimension '${selector.dim}' on node ${id} (no id_hash). Coordinates must be registry entries."

    else if tag == "containedAs" then
      # The label of the node's incoming containment edge, read through the context's own accessor
      # (the scope adapter's `containedAs`, which its caller supplies from gen-scope's query). A
      # context without one is label-blind and refused by name, as `coord` refuses a coordinate-blind
      # one. The accessor is trusted: the label is not authenticated here, its provider is.
      let
        c = discreteCtx ctx "containedAs";
      in
      if !(c ? containedAs) then
        throw "gen-select: sel.containedAs matched against a label-blind context (it has no `containedAs` accessor). Use adapters.scope.mkContext, or supply `containedAs` (id -> label | null)."
      else
        let
          l = c.containedAs id;
        in
        if l == null then
          false
        else if builtins.isString l then
          l == selector.label
        else
          throw "gen-select: sel.containedAs read a label for node ${id} that is a ${builtins.typeOf l}, not a string or null."

    else if tag == "when" then
      selector.fn id (discreteCtx ctx "when")

    else
      throw "gen-select: unknown selector tag '${tag}'";

  # ── THE DECLARED-STRUCTURE DOOR ──
  #
  # A closed allow-list over the tags `matchOne` dispatches on (gen-select owns the tag set). Each
  # admitted tag carries its shape and what it reads: a leaf (`star`), a leaf reading the node's kind
  # (`kind`) or its incoming label (`label`), one sub-selector (`one`, or `children` for `has`, which
  # reads the node's children) or a list (`list`).
  # Membership is computed from this record, never inferred from a tag's spelling, so a tag added to
  # `matchOne` is refused here until it is ruled in. `child` and `descendant` are already `and` with
  # `parentMatches` / `within` by the time a selector exists, so they need no entry.
  doorShape = {
    star = "leaf";
    kind = "kind";
    subkind = "kind";
    containedAs = "label";
    and = "list";
    any = "list";
    not = "one";
    has = "children";
    within = "one";
    parentMatches = "one";
  };
  # The tags refused with their reason: each reads something other than declared structure.
  doorRefused = {
    when = "it applies a caller's function to the node and its context";
    attrs = "it reads the node's data values";
    entity = "it forces the node's identity-key values";
    coord = "it forces the cell's coordinate identity values";
  };

  # One visit per selector node, and no node or value read: the walk never sees a context, and a
  # refused tag's payload (a `when`'s closure, an `attrs` record) is never touched. Answers what the
  # selector reads, for the label-path lever below: `children` (a `has` anywhere: matched per node),
  # `kind` (a `kind` or `subkind` leaf) and `label` (a `containedAs` leaf). The record is built only
  # after every sub-selector's own walk is forced (`seq`), so reaching WHNF walks the whole tree.
  doorWalk =
    s:
    let
      tag =
        if builtins.isAttrs s && s ? __sel then
          s.__sel
        else
          throw "gen-select.declaredOnly: got ${builtins.typeOf s}${
            if builtins.isAttrs s then " with no `__sel`" else ""
          }, expected a selector (a record built by gen-select's constructors)";
      shape =
        doorShape.${tag} or (throw (
          if doorRefused ? ${tag} then
            "gen-select.declaredOnly: refused a `${tag}` selector: ${doorRefused.${tag}}, so it is not a selector over declared structure."
          else
            "gen-select.declaredOnly: refused the selector tag `${tag}`: it is not on the declared-structure allow-list (${toString (builtins.attrNames doorShape)}); a tag is admitted only once it is ruled in."
        ));
      leaf = {
        children = false;
        kind = shape == "kind";
        label = shape == "label";
        # the kind selectors the walk met: `matching` compares kind values only for nodes they can hit
        marks = if shape == "kind" then [ s ] else [ ];
        sub = builtins.elem tag [ "subkind" ];
      };
      join = a: b: {
        children = a.children || b.children;
        kind = a.kind || b.kind;
        label = a.label || b.label;
        marks = a.marks ++ b.marks;
        sub = a.sub || b.sub;
      };
      one =
        let
          r = doorWalk s.selector;
        in
        builtins.seq r (if shape == "children" then r // { children = true; } else r);
      list =
        builtins.foldl'
          (
            acc: x:
            let
              r = doorWalk x;
            in
            builtins.seq r (join acc r)
          )
          {
            children = false;
            kind = false;
            label = false;
            marks = [ ];
            sub = false;
          }
          s.selectors;
    in
    builtins.seq shape (
      if shape == "list" then
        list
      else if shape == "one" || shape == "children" then
        one
      else
        leaf
    );

  declaredOnly = selector: builtins.seq (doorWalk selector) selector;

  # ── THE LABEL-PATH LEVER ──
  #
  # A selector the door admits, with no `has`, reads only the kind and the incoming label of a node
  # and of its ancestors. So it answers alike for every node with the same (kind, label) path from
  # the root: it is decided once per class, at the first id met, and the answer is reused. Kind is
  # the projected kind key's `identity` (what `sel.kind` compares); label is `containedAs`. A
  # component the selector never reads is left out of the key, so a kind-only selector does not
  # demand a label accessor it never uses. A selector with `has` reads children and is matched per
  # node: the (kind, label) key does not decide it. Keyed by the label path alone, the lever is
  # unsound (two roots under one label but of different kinds).
  #
  # A node whose kind refuses by name refuses here when the selector reads kind, also where the
  # per-node matcher would have short-circuited past it: louder, never a different answer. A node
  # whose kinds share the representative's marks but not its sealed subjects or its kind value (a
  # `//` copy, or another construction) is matched per node.
  matching =
    selector: ctx: ids:
    let
      w = doorWalk selector;
      wanted = builtins.listToAttrs (
        map (s: {
          name = s.identity;
          value = null;
        }) w.marks
      );
      # The node's projected kind key, or null (not entity-backed, kind-blind or malformed). These
      # local names shadow outer ones on purpose: they reuse symbols the library already interns, so
      # the load cost stays at its admitted figure.
      kindKey =
        id:
        let
          i = (ctx.data id).__identity or null;
          k = if builtins.isAttrs i then i.kind or null else null;
        in
        if builtins.isAttrs k && k ? identity then k else null;
      # one record per node: its class key and what a class's answer is reused on
      keys = builtins.listToAttrs (
        map (id: {
          name = id;
          value = nodeOf id;
        }) ids
      );
      # may a wanted mark be among the kind's ancestors? A record with no map is the matcher's to refuse
      meets =
        {
          ancestors ? null,
          value ? null,
          ...
        }:
        if ancestors == null && value != null then mapOf value else inMap ancestors;
      mapOf =
        {
          __kindAncestors ? null,
          ...
        }:
        inMap __kindAncestors;
      inMap = m: !builtins.isAttrs m || builtins.intersectAttrs wanted m != { };
      nodeOf =
        id:
        let
          p = ctx.parent id;
          up = keys.${p} or (nodeOf p);
          k = kindKey id;
        in
        {
          key =
            (if p == null then "" else up.key)
            + "/"
            + (
              if !w.kind then
                ""
              else if k != null then
                k.identity
              else if ((ctx.data id).__identity or null) == null then
                "-"
              else
                "?"
            )
            + (
              if w.label then
                "|" + (if ctx ? containedAs then builtins.toJSON (ctx.containedAs id) else "?")
              else
                ""
            );
          # null where no kind selector meets the node's kind or an ancestor of it: nothing reads it
          sealed =
            let
              here =
                if k == null || !(wanted ? ${k.identity} || w.sub && meets k) then
                  null
                else if stamped k then
                  k.sealed
                else
                  # a changed copy: its own id, so no other node shares its answer
                  id;
            in
            assert builtins.seq here true;
            (if p == null then [ ] else up.sealed) ++ [ here ];
        };
      # `listToAttrs` keeps the entry occurrence of a name: the entry id met on each class.
      entry = builtins.listToAttrs (
        map (id: {
          name = keys.${id}.key;
          value = id;
        }) ids
      );
      decided = builtins.mapAttrs (_: rep: matchOne selector rep ctx) entry;
      # `pos`: the ids the selector holds of, reusing a class's answer where the record are its own.
      matches =
        id:
        let
          k = keys.${id}.key;
        in
        if !w.kind || keys.${id}.sealed == keys.${entry.${k}}.sealed then
          decided.${k}
        else
          matchOne selector id ctx;
    in
    if !(builtins.isList ids) then
      throw "gen-select.matching: `ids` must be a list of node ids; got ${builtins.typeOf ids}."
    else
      builtins.seq w (
        if w.children then
          builtins.filter (id: matchOne selector id ctx) ids
        else
          builtins.filter matches ids
      );
in
{
  matches = matchOne;
  inherit declaredOnly matching;
}
