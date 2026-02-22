# Changelog

## 0.1.0

Initial release.

- NixOS module at `services.boot-gc`
- Configurable generation keep count (`keep`) and delay after boot (`delay`)
- `collectGarbage` option to skip the slow `nix-collect-garbage` store scan
- Always preserves the actually booted generation (via `/run/booted-system`)
- Runs at idle CPU and I/O priority
- Triggers after `graphical.target` via systemd timer
