# Diagnosing Mach port leaks on the Intel hackintoshes

On 2026-12-22 at 23:38:30, `pyrite`'s `WindowServer` (PID 209, running ~95 h
since boot) was killed by the kernel with exit reason `namespace: 30`
(`OS_REASON_PORT_SPACE`), `code: 0xc40000000004aaaa` (`305,834` Mach ports,
macOS's per-task Mach port ceiling). `loginwindow` immediately tore down the
GUI session (`directLogoutReason:WindowServerExited`), returning to the login
screen without rebooting the machine.

## Monitoring (`mach-ports-report`)

`modules/_darwin/mach-port-monitor.nix` (imported by
`modules/_darwin/intel-hackintosh.nix`, so active on both `pyrite` and
`amethyst`) runs a root `launchd` daemon (`org.nixos.mach-port-monitor`) every
five minutes, writing CSVs to `/var/log/mach-port-monitor/`:

| File | Contents |
| --- | --- |
| `summary.csv` | `WindowServer` PID, Mach port count and RSS, `bluetoothd` restart count, `HIDIdleTime`, console lock state, and screen-saver state |
| `processes.csv` | Top 20 processes by `#PORTS` (plus `WindowServer` if below top 20) |
| `ws-lsmp-*.txt.gz` | Automatic `lsmp -p <WindowServer PID>` snapshots captured once per PID at `20k`, `50k`, `100k`, `150k`, `200k`, and `250k` ports |

Run `mach-ports-report [hours]` (default: 24) to view the timeline and the
processes with the largest port growth. Check `idle_s`, `locked` and `saver`
around jumps in `ws_ports` to see whether growth happens while the screen saver
(`Computer Name.appex`) is active.

To summarize a captured `lsmp` snapshot by peer process:

```sh
gzcat /var/log/mach-port-monitor/ws-lsmp-*.txt.gz | awk '/send/ {print $NF}' | sort | uniq -c | sort -rn | head -n 25
```

## Stopping the `bluetoothd` / `BlueTool` crash loop (OpenCore)

Both Bluetooth-less hackintoshes (`pyrite` on `iMac20,1` and `amethyst` on
`MacPro7,1`) show the same ghost UART Bluetooth controller
(`Chipset: BCM_4350C2`, `Transport: UART`, `Address: NULL`) because Apple's
`com.apple.iokit.IOBluetoothFamily` attaches `IOBluetoothHCIController`
expecting `/dev/cu.BLTH`. Every 31 s, `BlueTool -R` fails to open
`/dev/cu.BLTH` and `bluetoothd` exits `1` and respawns (>11,000 runs in 4 days
on `pyrite`, >9,400 runs in 3.5 days on `amethyst`). Each restart leaks ~4 Mach
ports into `WirelessRadioManagerd` (~450 ports/hour) and ~2 ports into
`audioaccessoryd`, and forces `WindowServer` to disconnect and reconnect
`com.apple.server.bluetooth.general.xpc`.

(`amethyst`'s `WindowServer` stayed at ~3,700 ports across 9,494 `bluetoothd`
restarts, indicating the `WindowServer` leak on `pyrite` has an additional
`pyrite`-specific trigger that `mach-port-monitor` + `lsmp` will isolate.)

Because SIP is enabled (`csr-active-config = 00000000`), `nix-darwin` cannot
disable `/System/Library/LaunchDaemons/com.apple.bluetoothd.plist`. Instead,
block `IOBluetoothFamily` (which has 0 kernel dependents on both hosts) in
OpenCore's `EFI/OC/config.plist` under `Kernel -> Block`:

```xml
<dict>
    <key>Arch</key>
    <string>Any</string>
    <key>Comment</key>
    <string>Disable Bluetooth stack on Bluetooth-less hackintosh</string>
    <key>Enabled</key>
    <true/>
    <key>Identifier</key>
    <string>com.apple.iokit.IOBluetoothFamily</string>
    <key>MaxKernel</key>
    <string></string>
    <key>MinKernel</key>
    <string></string>
    <key>Strategy</key>
    <string>Exclude</string>
</dict>
```

After rebooting, verify with `kextstat | grep IOBluetooth` (empty) and
`launchctl print system/com.apple.bluetoothd | grep runs` (no longer climbing
every 31 s).
