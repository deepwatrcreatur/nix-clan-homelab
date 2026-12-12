# Lints the Intel Mac bootstrap playbook (ansible/darwin-bootstrap), which
# runs only by hand, before a new hackintosh needs it, and runs its EFI
# backup against fake disks (checks/darwin-efi-backup-test.sh).
{
  perSystem =
    { pkgs, ... }:
    {
      checks.darwin-bootstrap-lint =
        pkgs.runCommand "darwin-bootstrap-lint"
          {
            nativeBuildInputs = [
              pkgs.ansible
              pkgs.ansible-lint
            ];
          }
          ''
            export HOME=$TMPDIR ANSIBLE_LOCAL_TEMP=$TMPDIR/ansible-tmp
            cp -r ${../ansible/darwin-bootstrap} playbook
            chmod -R u+w playbook
            cd playbook
            ansible-playbook site.yml -i localhost, --syntax-check
            ansible-lint --offline --nocolor --profile production site.yml
            cd ..
            bash ${../checks/darwin-efi-backup-test.sh} ${../ansible/darwin-bootstrap} ${../checks/darwin-efi-backup-test.yml}
            touch $out
          '';
    };
}
