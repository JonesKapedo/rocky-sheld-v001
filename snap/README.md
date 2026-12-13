# Rocky Shield Snap Package

This directory contains the Snap packaging configuration for Rocky Shield.

## Building the Snap

To build the snap locally, you need:

1. **Snapcraft** installed:
   ```bash
   sudo snap install snapcraft --classic
   ```

2. **LXD** (recommended for isolated builds):
   ```bash
   sudo snap install lxd
   sudo lxd init --auto
   ```

### Build Commands

**Using LXD (recommended):**
```bash
snapcraft
```

**Using host (not recommended):**
```bash
snapcraft --use-lxd=false
```

This will produce a `.snap` file (e.g., `rocky-shield_4.0_amd64.snap`).

## Installing the Snap

### From local file:
```bash
sudo snap install rocky-shield_4.0_amd64.snap --dangerous
```

The `--dangerous` flag is required because the snap is not signed by the Snap Store.

### Usage After Installation

The snap provides three commands:

1. **`rocky-shield.shield`** - Run security scans
   ```bash
   sudo rocky-shield.shield          # Full scan
   sudo rocky-shield.shield quick    # Quick scan
   sudo rocky-shield.shield status   # Check status
   ```

2. **`rocky-shield.shield-monitor`** - Start the background monitor daemon
   ```bash
   sudo snap start rocky-shield.shield-monitor
   sudo snap stop rocky-shield.shield-monitor
   sudo snap logs rocky-shield.shield-monitor
   ```

3. **`rocky-shield.shield-gui`** - Launch the web dashboard
   ```bash
   rocky-shield.shield-gui
   ```
   Then open http://localhost:5000 in your browser.

## Data Location

The snap stores all data in:
```
/var/snap/rocky-shield/current/.rocky-shield/
├── logs/          # Scan and monitor logs
├── baseline/     # Package and file integrity baselines
├── quarantine/   # Quarantined suspicious files
└── autokill.enabled  # Auto-kill toggle file
```

## Offline Operation

This snap is designed to run **truly offline**:

- **No network plugs** for external connections (only `network-bind` for localhost)
- All dependencies bundled within the snap
- Python packages and system tools included
- No external API calls or cloud services

The snap uses the following confinement plugs for local system access:
- `process-control` - For killing malicious processes
- `system-observe` - For monitoring system state
- `network-observe` - For detecting suspicious network activity
- `network-bind` - For localhost web dashboard only
- `home` - For accessing user directories
- `log-observe` - For reading system logs
- `mount-observe` - For detecting mounted filesystems
- `hardware-observe` - For hardware state monitoring
- `upower-observe` - For power state monitoring

## Publishing to Snap Store

To publish to the Snap Store, first register the snap name:

```bash
snapcraft register rocky-shield
```

Then build and push:
```bash
snapcraft
snapcraft upload rocky-shield_4.0_amd64.snap
```

## Troubleshooting

### Permission denied errors
The snap requires `sudo` for most operations because it needs elevated permissions to:
- Kill processes
- Inspect system state
- Access system logs

### Monitor not starting
Check the snap logs:
```bash
sudo snap logs rocky-shield.shield-monitor -f
```

### GUI not accessible
Ensure the GUI is running:
```bash
rocky-shield.shield-gui
```
Then access http://localhost:5000

### View snap configuration
```bash
snap get rocky-shield
```

## Development

To iterate on the snap during development:

1. Make changes to the source files
2. Rebuild: `snapcraft`
3. Remove old snap: `sudo snap remove rocky-shield`
4. Install new snap: `sudo snap install rocky-shield_*.snap --dangerous`

For faster iteration, use `snapcraft try` to build a directory-based snap that can be mounted without reinstalling.
