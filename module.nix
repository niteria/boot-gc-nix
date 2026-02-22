# Boot-time garbage collection of old NixOS generations.
#
# Problem: NixOS keeps every generation forever by default, eating disk space.
# The usual solutions don't work well if you have long uptimes and rebuild often:
#
# - Time-based GC (--delete-older-than 7d): dangerous with long uptimes because
#   your running generation may be weeks old and would get its store paths deleted.
#
# - Count-based GC (--delete-generations +N): if you rebuild more than N times
#   between reboots, your running generation gets deleted.
#
# - Automatic nix.gc.automatic: runs on a schedule regardless of boot state,
#   so it has the same problems as above.
#
# This module solves it by only running GC after a successful graphical boot,
# with a configurable delay to give you time to notice problems and reboot.
# It always preserves the currently booted generation, even if it's older than
# the N most recent, so you can always boot back into a known-good system.
#
# The service runs at idle CPU and I/O priority to avoid impacting the system.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.boot-gc;
in
{
  options.services.boot-gc = {
    enable = lib.mkEnableOption "garbage collection of old NixOS generations after successful boot";

    keep = lib.mkOption {
      type = lib.types.int;
      default = 5;
      description = "Number of most recent generations to keep. The currently booted generation is always preserved regardless of this setting.";
    };

    delay = lib.mkOption {
      type = lib.types.str;
      default = "2h";
      description = "How long to wait after graphical.target before running GC. Gives you time to notice if the boot is broken and reboot before old generations are deleted.";
    };

    collectGarbage = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Whether to run nix-collect-garbage after deleting old generations. When false, only the generation profile links are removed (fast), but unreferenced store paths are left for a separate nix.gc.automatic schedule or manual cleanup.";
    };
  };

  config = lib.mkIf cfg.enable {
    systemd.timers.boot-gc = {
      description = "Delay GC until ${cfg.delay} after graphical boot";
      wantedBy = [ "graphical.target" ];
      timerConfig = {
        OnActiveSec = cfg.delay;
        Unit = "boot-gc.service";
      };
    };

    systemd.services.boot-gc = {
      description = "GC old NixOS generations after successful boot";
      after = [ "graphical.target" ];
      serviceConfig = {
        Type = "oneshot";
        Nice = 19;
        IOSchedulingClass = "idle";
        CPUSchedulingPolicy = "idle";
        ExecStart =
          let
            nix-env = "${pkgs.nix}/bin/nix-env";
            nix-collect-garbage = "${pkgs.nix}/bin/nix-collect-garbage";
            readlink = "${pkgs.coreutils}/bin/readlink";
            ln = "${pkgs.coreutils}/bin/ln";
            sed = "${pkgs.gnused}/bin/sed";
            echo = "${pkgs.coreutils}/bin/echo";
          in
          pkgs.writeShellScript "boot-gc" ''
            profile=/nix/var/nix/profiles/system

            # Use /run/booted-system, not /run/current-system.
            # /run/current-system is updated by every nixos-rebuild switch,
            # but /run/booted-system is set once at boot and never changes.
            booted_store=$(${readlink} -f /run/booted-system)

            ${echo} "boot-gc: booted system store path: $booted_store"

            # Find the generation number of the actually booted system
            booted_gen=""
            for link in "$profile"-*-link; do
              if [ "$(${readlink} -f "$link")" = "$booted_store" ]; then
                booted_gen=$(${echo} "$link" | ${sed} 's/.*-\([0-9]*\)-link/\1/')
                break
              fi
            done

            if [ -n "$booted_gen" ]; then
              ${echo} "boot-gc: booted generation: $booted_gen"
            else
              ${echo} "boot-gc: warning: could not determine booted generation"
            fi

            # Delete all but the N most recent generations
            ${echo} "boot-gc: deleting all but the ${toString cfg.keep} most recent generations"
            ${nix-env} --delete-generations +${toString cfg.keep} --profile "$profile"

            # If the booted generation was deleted, re-create its profile link
            if [ -n "$booted_gen" ] && ! [ -e "$profile-''${booted_gen}-link" ]; then
              ${echo} "boot-gc: re-creating profile link for booted generation $booted_gen"
              ${ln} -s "$booted_store" "$profile-''${booted_gen}-link"
            fi

            ${
              if cfg.collectGarbage then
                ''
                  ${echo} "boot-gc: running nix-collect-garbage"
                  ${nix-collect-garbage}
                ''
              else
                ''
                  ${echo} "boot-gc: skipping nix-collect-garbage (collectGarbage = false)"
                ''
            }
            ${echo} "boot-gc: done"
          '';
      };
    };
  };
}
