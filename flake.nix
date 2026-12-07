{
  description = "gen-select: selector algebra for attributed graph positions";

  # TWO dependencies: gen-algebra, for the identity-regime discipline `selectorEq` reads, and
  # gen-prelude, for the one shared door check (`prelude.door`, `checkOptions`, `checkRequired`)
  # that the adapters' `mkContext` doors and the root entry refuse through. The zero-inputs claim
  # was retired deliberately — see `lib/default.nix` for why the vendored copies stopped being
  # worth their price. Neither dependency declares inputs of its own, so a consumer of gen-select
  # gains two leaves and no transitive closure; no nixpkgs.lib enters either way.
  inputs = {
    gen-algebra.url = "github:sini/gen-algebra";
    gen-prelude.url = "github:sini/gen-prelude";
  };

  outputs =
    { gen-algebra, gen-prelude, ... }:
    {
      lib = import ./. {
        algebra = gen-algebra.lib;
        prelude = gen-prelude.lib;
      };
    };
}
