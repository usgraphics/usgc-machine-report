# TR-100 Machine Report

A single Bash script that prints a compact machine summary. Originally built for
[United States Graphics Company](https://x.com/usgraphics).

<img src="https://github.com/usgraphics/TR-100/assets/8161031/2a8412dd-09de-45ff-8dfb-e5c6b6f19212" width="500" />

## Setup

```bash
bash machine_report.sh
cp machine_report.sh ~/.machine_report.sh
```

To show the report in interactive sessions, add this to `.bashrc` or `.bash_profile`:

```bash
if [[ $- == *i* ]]; then
    bash ~/.machine_report.sh
fi
```

## Support and customization

- Bash 3.2 and 5, including Homebrew Bash. Direct execution uses `bash` from `PATH`.
- Linux, macOS, and BSD collectors; unavailable stats show `N/A`.
- Requires `awk` and standard system tools. `lscpu` and ZFS tools are optional.
- Edit the script directly to change the title, layout, or `zfs_filesystem`.

CPU counts are logical CPUs; memory usage is estimated from available pages.
Capacities use GiB. Disk usage covers the root filesystem or configured ZFS dataset.
On macOS, capacity minus shared free space includes APFS data volumes and snapshots.

## Checks

```bash
bash -n machine_report.sh
shellcheck machine_report.sh
python3 tests/test_machine_report.py
```

Set `REPORT_BASH` to test a specific interpreter, such as `/opt/homebrew/bin/bash`
or `/bin/bash`. Tests require Python 3.8+; running the report does not.

Native checks: macOS with Bash 5.3 and 3.2. Linux/BSD checks use fixtures.

## License

[BSD-3-Clause](LICENSE). Copyright © 2024, U.S. Graphics, LLC.
