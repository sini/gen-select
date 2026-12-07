# Standalone (non-flake) entry. Flake consumers should use the `.lib` output.
#
# THREE CHANNELS, ONE PRECEDENCE, AND NONE OF THEM IS A PROBE. A named formal per dependency wins;
# the `inputs` bag is next, tested by attrset membership so a supplied-but-throwing value throws as
# ITSELF rather than falling back; the default is resolved from `./flake.lock`, read as local
# data. An argument this root does not declare is refused by name through the shared check
# (`prelude.checkOptions`), catchably and before any other dependency is forced: loud, never a silent
# drop. The accepted set is the root's own formals (`functionArgs entry`), so it cannot drift from
# them. Only top-level names are checked: the `inputs` bag is open, and a misspelt bag key falls back
# to the lock default.
#
# THE PIN SOURCE IS THE ROOT `flake.lock`, NOT `ci/flake.lock` (ADR-0037 as amended 2026-09-15): a
# library's dependency graph and its test/oracle graph are SEPARATE, and the second must not enter
# the first — "whatever the optimal pattern is, it can no longer be DEFER TO THE TEST LOCK". The
# ci lock keeps every input it has, including any cycle it carries, and is the TEST graph's own
# pin source; no library code reads it any more. Each of the two dependencies is a root input of the
# root lock, so its path below is one segment.
#
# `src` AND `dep` ARE FORMALS, NOT `let` BINDINGS, AND THAT IS THE INJECTABLE RESOLVER SEAM — the
# one channel a cell can close. `src` is the only expression here that fetches; everything else
# reads the lock as data. A caller supplying `src = segs: throw "…"` therefore makes fetching
# IMPOSSIBLE for that application rather than merely absent, which is what `ci/tests/entry.nix`
# rests on. A `dep` bound in the `let` below would close over the `let`'s `src`, so the override
# would silently do nothing and the shim would fetch anyway, at rc 0.
#
# The `let` is OUTSIDE the lambda because a formal's default is evaluated in the FORMAL scope, which
# does not see a `let` in the body.
let
  lock = builtins.fromJSON (builtins.readFile ./flake.lock);
  # A direct edge IS the node key; a `follows` value is a PATH resolved segment by segment from this
  # lock's own root. Never by indexing `lock.nodes.<label>` — a last-segment shortcut reads a
  # different node. IT TAKES ITS LOCK AS AN ARGUMENT SO THAT THE ENTRY CELL CAN DRIVE THIS EXACT
  # BINDING ON A FIXTURE WHERE THE TWO RULES DISAGREE BY CONSTRUCTION; a resolver closed over this
  # library's own lock could only ever be compared against a second copy of itself. This is the ONE
  # declaration of the rule in this library — `ci/tests/entry.nix` reads this binding through the
  # record the body hands `wire`, instead of transcribing the fold a second time.
  resolve =
    lock:
    let
      following =
        node: inp:
        let
          v = (lock.nodes.${node}.inputs or { }).${inp};
        in
        if builtins.isString v then v else builtins.foldl' following lock.root v;
    in
    segs: builtins.foldl' following lock.root segs;
  # `fetch` IS THE SHIM'S WHOLE PATH-TO-STORE-PATH CONCERN, AND IT LEAVES THROUGH `wire`'s RECORD:
  # the resolver above, `node` (that resolver on this lock) and `locked` (a node's store path), so the
  # entry cells drive these exact bindings rather than a transcription of them.
  fetch = {
    inherit resolve;
    node = resolve lock;
    # A locked node's store path through the FIXED-OUTPUT form: upstream Nix returns a valid path without
    # consulting its git tarball cache. `github` only, over its exact key set; anything else refuses by
    # name rather than falling back to `fetchTree`.
    locked =
      locked:
      if
        builtins.attrNames locked == [
          "lastModified"
          "narHash"
          "owner"
          "repo"
          "rev"
          "type"
        ]
        && locked.type == "github"
      then
        builtins.fetchTarball {
          url = "https://github.com/${locked.owner}/${locked.repo}/archive/${locked.rev}.tar.gz";
          sha256 = locked.narHash;
        }
      else
        throw "gen-select: a locked node of type `${toString (locked.type or null)}` with attributes ${toString (builtins.attrNames locked)} has no fixed-output form here; refusing rather than falling back to fetchTree";
  };
  accepted = builtins.attrNames (builtins.functionArgs entry);
  entry =
    {
      inputs ? { },
      src ? segs: fetch.locked lock.nodes.${fetch.node segs}.locked,
      # Arity dispatch, because a dependency's root is a function at a shim'd library and a bare value
      # at a leaf, and neither `import p` nor `import p { }` is total over both.
      dep ?
        segs:
        let
          v = import (src segs);
        in
        if builtins.isFunction v then v { } else v,
      # `wire` IS THE THIRD SEAM, AND IT IS THE ONLY WAY ANYTHING LEAVES THIS FILE. Nix publishes
      # WHETHER a formal has a default and never WHAT it is, and a formal is an INPUT channel that
      # cannot carry a value outward at all — so the only place a formal NAME and its resolved PATH are
      # both in scope is this file's argument TO `wire`, and `fetch` leaves by that same argument
      # rather than by a fourth formal. What `./lib` actually receives is a different question: `wire`
      # RECEIVES `{ deps, fetch, lock }`, and passes on whatever it chooses to — here `deps` and nothing
      # else, but only because the default below reads `{ deps, fetch, lock }: import ./lib deps,`. A cell
      # injecting `dep = segs: segs` alongside `wire = args: args` reads this shim's own formal-to-path
      # map AND its own resolver directly, with nothing fetched, no path restated and no fold
      # transcribed; its `dep` answers prelude's own path with a real prelude, because the check below
      # applies it. The record destructures with no `...`, so a drifted body shape is loud at the
      # default; adding `wire` was a widening and breaks no caller, because no caller passes a name this
      # root does not declare (the shared check below refuses one by name).
      wire ?
        {
          deps,
          fetch,
          lock,
        }:
        import ./lib deps,
      algebra ? inputs.gen-algebra or (dep [ "gen-algebra" ]),
      # The one shared door check's home. It is resolved like every other dependency, and it is also
      # what refuses an undeclared argument below, so it is the one dependency forced before the check.
      prelude ? inputs.gen-prelude or (dep [ "gen-prelude" ]),
      ...
    }@args:
    # THE CHECK RUNS FIRST, with this root's own resolved `prelude`, so an unknown argument is refused
    # before `forced` resolves or fetches any other dependency.
    builtins.seq (prelude.checkOptions "gen-select" accepted args) (
      # THE BODY IS EAGER, AND THAT IS WHAT MAKES THE ENTRY CELL TOTAL RATHER THAN PARTIAL. `forced` forces
      # every wired dependency to WHNF before `./lib` sees it, so a default that cannot resolve is loud AT
      # THE BOUNDARY rather than wherever a consumer first reaches an attribute. Without it a force of this
      # root reaches none of its dependency paths: the body's own return value is already an attrset shell
      # in WHNF (`import ./lib deps` resolves to `lib/default.nix`'s outer `{ ... }`), so `builtins.seq` of
      # it never enters the lambda that binds `algebra`, and `builtins.deepSeq` on the flake's exported
      # surface cannot make up the difference either — it does not enter a lambda, and the standalone path
      # is not wrapped in it at all. With the eager body a WHNF force of the root reaches `algebra`,
      # whatever the published surface's shape.
      #
      # THE FORCE STOPS AT WHNF DELIBERATELY: `builtins.seq` of an attrset does not force its members, so
      # this reaches the dependency's root VALUE and never a member of it. A library that deliberately
      # refuses to build some member is therefore not an exception to it.
      let
        deps = { inherit algebra prelude; };
        forced = builtins.deepSeq (builtins.mapAttrs (_: builtins.typeOf) deps) null;
      in
      builtins.seq forced (wire {
        inherit deps fetch lock;
      })
    );
in
entry
