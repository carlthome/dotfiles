{
  nixpkgs-unstable,
  nixpkgs-yabridge,
  ...
}:
{
  nixpkgs-unstable = import ./nixpkgs-unstable.nix { inherit nixpkgs-unstable; };
  yabridge-bitbridge = import ./yabridge-bitbridge.nix { inherit nixpkgs-yabridge; };
  nixpkgs-patches = import ./nixpkgs-patches.nix;
  modules-closure = import ./modules-closure.nix { };
  github-actions = import ./github-actions.nix;
}
