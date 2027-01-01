{
  util-linux,
  writeShellApplication,
}:
writeShellApplication {
  name = "require-synology-mount";
  runtimeInputs = [ util-linux ];
  text = builtins.readFile ./require-synology-mount.sh;
}
