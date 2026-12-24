{ pkgs, ... }:
{
  home.packages = with pkgs; [
    age
    bandwhich

    # Terminal monitoring and diagnostics
    bottom
    btop
    glances
    curl
    difftastic
    dig
    dua
    dust
    dysk
    fastfetch
    file
    gdu
    glow
    gping
    iperf3
    jless
    jq
    killall
    lsd
    ncdu
    neovim
    netcat
    nmap
    ouch
    pstree
    python3
    sshs
    wget
    xh
    yq
  ];
}
