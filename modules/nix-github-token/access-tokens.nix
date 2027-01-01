# cala-access-tokens (./access-tokens.sh): several GitHub token files → one
# nix.conf `access-tokens` line. Shared by this module, the live installer
# (iso/tools.nix) and build-pat-iso, so all three accept the same items.
{
  writeShellApplication,
  coreutils,
  gnugrep,
  gnused,
}:
writeShellApplication {
  name = "cala-access-tokens";
  runtimeInputs = [coreutils gnugrep gnused];
  text = builtins.readFile ./access-tokens.sh;
}
