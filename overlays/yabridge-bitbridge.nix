{ nixpkgs-yabridge }:
final: _prev:
let
  # New Wine WoW64 builds cannot build yabridge's 32-bit bitbridge. Keep this
  # compatibility package set isolated to hosts that still need 32-bit VSTs.
  bitbridgePackages = nixpkgs-yabridge.legacyPackages.${final.stdenv.hostPlatform.system};
in
{
  inherit (bitbridgePackages) yabridge yabridgectl;
}
