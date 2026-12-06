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
CPU frequency can fall back to a reported maximum.
Capacities use GiB. Disk usage covers the root filesystem or configured ZFS dataset.
On macOS, capacity minus shared free space includes APFS data volumes and snapshots.

## Checks

```bash
python3 -m pip install pre-commit==4.7.0 shellcheck-py==0.11.0.1
make check
```

Checks include Bash syntax, ShellCheck, workflow linting, file hygiene, and tests.
If you don't use shared Git hooks, run `pre-commit install` to enable pre-commit
and Conventional Commit message checks locally.

Set `REPORT_BASH` to test a specific interpreter, such as `/opt/homebrew/bin/bash`
or `/bin/bash`. Python is only needed for checks.

PRs to `master` and pushes to `master` run `make check` on Linux and macOS.
CI also checks that new non-merge commit messages follow Conventional Commits,
such as `fix: correct memory usage`. PR titles and branch names may use release
names such as `dev/1.0.2`; they do not determine version bumps.

## Releases

Require both lint/test checks before merging into `master`. Merge or rebase to
preserve the checked commit messages. If squash-merging, give the resulting commit
a Conventional Commit message describing the combined changes, including any
breaking changes.

semantic-release determines version bumps from commit messages on `master` since
the previous release: `fix:` and `perf:` release a patch, `feat:` a minor, and `!`
or `BREAKING CHANGE:` a major. The highest applicable bump wins; other types
normally don't trigger a release.

After a successful `master` check, if the commits warrant a release,
semantic-release tags a version, updates `CHANGELOG.md`, and publishes a GitHub
release with `machine_report.sh` attached.
Add a repo-scoped PAT as `SEMANTIC_RELEASE_TOKEN` with Contents read/write access;
its owner must be allowed to push the changelog commit under your branch rules.

## License

[BSD-3-Clause](LICENSE). Copyright © 2024, U.S. Graphics, LLC.
