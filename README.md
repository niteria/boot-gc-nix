# boot-gc-nix

A NixOS module that garbage collects old generations after a successful boot.

## Problem

NixOS keeps every generation forever by default, eating disk space. The usual
solutions don't work well if you have long uptimes and rebuild often:

- **Time-based GC** (`--delete-older-than 7d`): dangerous with long uptimes
  because your running generation may be weeks old and would get its store
  paths deleted.

- **Count-based GC** (`--delete-generations +N`): if you rebuild more than N
  times between reboots, your running generation gets deleted.

- **`nix.gc.automatic`**: runs on a schedule regardless of boot state, so it
  has the same problems as above.

## Solution

This module runs GC only after a successful graphical boot, with a configurable
delay to give you time to notice problems and reboot. It always preserves the
currently booted generation, even if it's older than the N most recent, so you
can always boot back into a known-good system.

The service runs at idle CPU and I/O priority to avoid impacting the system.

## Usage

Add the flake input:

```nix
{
  inputs = {
    boot-gc.url = "github:niteria/boot-gc-nix";
  };
}
```

Add the module to your NixOS configuration:

```nix
{
  modules = [
    boot-gc.nixosModules.default
  ];
}
```

Enable and configure in your host config:

```nix
{
  services.boot-gc = {
    enable = true;
    keep = 5;     # keep the 5 most recent generations (default)
    delay = "2h"; # wait 2 hours after graphical.target before GC (default)
  };
}
```

## Options

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `services.boot-gc.enable` | bool | `false` | Enable boot-time garbage collection. |
| `services.boot-gc.keep` | int | `5` | Number of most recent generations to keep. The currently booted generation is always preserved regardless of this setting. |
| `services.boot-gc.delay` | string | `"2h"` | How long to wait after `graphical.target` before running GC. Gives you time to notice if the boot is broken and reboot before old generations are deleted. |
| `services.boot-gc.collectGarbage` | bool | `true` | Whether to run `nix-collect-garbage` after deleting old generations. When `false`, only generation profile links are removed (fast), but unreferenced store paths remain until cleaned up separately. |

## How it works

1. The system boots and reaches `graphical.target` (display manager is running).
2. A systemd timer waits for the configured delay (default 2 hours).
3. If you haven't rebooted by then, the GC service runs at idle priority:
   - Identifies the actually booted generation via `/run/booted-system`.
   - Deletes all but the N most recent generations.
   - If the booted generation was among the deleted (because it's older than
     the N most recent), re-creates its profile link to protect it.
   - If `collectGarbage` is `true` (default), runs `nix-collect-garbage` to
     free store paths.

### Separating generation cleanup from store GC

Deleting old generations is fast (just removes symlinks), but
`nix-collect-garbage` is slow (scans the entire store). If you don't want the
store scan on every boot, set `collectGarbage = false` and use a separate
schedule for store cleanup:

```nix
{
  services.boot-gc = {
    enable = true;
    collectGarbage = false; # only delete generation links on boot
  };

  # Separate, less frequent store cleanup
  nix.gc = {
    automatic = true;
    dates = "monthly";
    options = "--delete-old";
  };
}
```

## Caveats

- **GRUB menu not updated by GC.** After the GC service deletes old generations,
  the GRUB boot menu may still list entries for those deleted generations until
  your next `nixos-rebuild switch`. Selecting a stale entry would fail to boot,
  but you can just pick a valid one instead.

- **`graphical.target` means display manager started**, not that your desktop
  session is fully working. If the display manager starts but your window
  manager crashes, the GC timer will still be armed. The delay gives you time
  to notice and reboot before GC runs.

- **Headless systems** that don't reach `graphical.target` will never trigger
  the GC timer. For headless use, you'd need to change the `wantedBy` target
  (not currently exposed as an option).

## Manual trigger

To run the GC immediately without waiting for the timer:

```bash
sudo systemctl start boot-gc.service
```

This blocks until the GC completes (can take several minutes). To watch
progress in real time, run in another terminal:

```bash
journalctl -u boot-gc.service -f
```

This is useful when you need to free space right now, or on headless systems
where the timer never activates.

## Debugging

The service logs to the systemd journal. To see what it did:

```bash
journalctl -u boot-gc.service
```

To check the timer status:

```bash
systemctl status boot-gc.timer
```

## License

MIT
