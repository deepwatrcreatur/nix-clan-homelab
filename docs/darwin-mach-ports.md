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
every 31 s). Verified on `amethyst`: `WirelessRadioManagerd` dropped from
46,067 to 62 ports and `audioaccessoryd` from 23,171 to 123 ports (flat over
10+ hours); `bluetoothd` stays at `runs = 1` with a smaller Wi-Fi-coex retry
timer leak (~1,440 ports/h into `bluetoothd` and ~720/h into `airportd`), which
self-resets harmlessly when `bluetoothd` reaches 305k.

## Root cause of `pyrite`'s `WindowServer` leak: Sony OLED TV HDMI HPD loop

On 2026-12-24 at 00:42:51, `mach-port-monitor` caught `WindowServer` climbing
from `5,300` to `70,028` ports in 4.5 hours (~14,500 ports/h) and captured
automatic `lsmp` snapshots at 20k and 50k. Every ~20 s while in standby, the
Sony OLED TV (`SONY TV *30`, display ID `0x766e4141`) dropped and re-asserted
HDMI HPD, causing `AppleGraphicsDevicePolicy` + `WindowServer` to reconfigure
the BenQ RD280U and broadcast display-change notifications to every GUI app
(`corebrightnessd`, `spindump`, `OpenBot`, `Rex`, `ChatGPT`, `Spotlight`,
`Hammerspoon`, `WeatherMenu`, `Sill`, `Karabiner`, etc. each gained ~3–7k
ports).

To stop the standby HPD bounce:
- On the Sony TV, disable **Bravia Sync / Control for HDMI** on that input and
  **Remote Start** / network standby polling.
- If the TV still pulses HPD in standby, put a 4K60 HDR **HDMI EDID emulator /
  pass-through** inline between the RX 6600 and the TV so macOS sees a constant
  HPD/EDID signal while the TV sleeps.
