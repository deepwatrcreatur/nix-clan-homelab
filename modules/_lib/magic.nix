{ lib }:
let
  inherit (builtins) hashString;
  inherit (lib.lists) elemAt range;
  inherit (lib.strings) concatStringsSep substring;
  inherit (lib.trivial) fromHexString mod;

  # Homelab-scoped collision avoidance salt
  # Derived for deepwatercreature homelab fleet addressing
  HOMELAB_MAC_SALT = "d33pw4t3rcr34tur3_h0m3l4b_fl33t_m4c_s33d_2026_un1qu3_s4lt_v1_d3ntr1d3";
in
{
  /**
    Derives a deterministic, locally-administered unicast MAC address from a string identifier.
    Guarantees bit 0 (multicast) is 0 and bit 1 (locally administered) is 1.

    # Example

    ```nix
    mac "elitedesk-lan"
    # => "xx:xx:xx:xx:xx:xx"
    ```
  */
  mac =
    name:
    let
      hash = hashString "sha256" (HOMELAB_MAC_SALT + name);
      firstChar = substring 0 1 hash;
      secondNibble = mod (fromHexString (substring 1 1 hash)) 4;
      secondChar = elemAt [ "2" "6" "a" "e" ] secondNibble;
      head = "${firstChar}${secondChar}";
      tail = map (i: substring (i * 2) 2 hash) (range 1 5);
    in
    concatStringsSep ":" ([ head ] ++ tail);

  /**
    Derives a deterministic RFC 4193 IPv6 Unique Local Address (ULA) prefix from a string identifier.

    # Example

    ```nix
    ula "homelab-lan"
    # => "fdxx:xxxx:xxxx"
    ```
  */
  ula =
    name:
    let
      hash = hashString "sha256" (HOMELAB_MAC_SALT + name);
    in
    "fd${substring 0 2 hash}:${substring 2 4 hash}:${substring 6 4 hash}";
}
