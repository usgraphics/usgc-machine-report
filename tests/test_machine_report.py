"""Run platform fixtures with real Bash/awk and isolated command/file inputs."""

import os
from pathlib import Path
import shlex
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "machine_report.sh").read_text()
BASH = os.environ.get("REPORT_BASH") or shutil.which("bash")
LOCALES = subprocess.check_output(["locale", "-a"], text=True).splitlines()
UTF8_LOCALE = next(
    name for name in LOCALES if name.lower().replace("-", "") in ("c.utf8", "en_us.utf8")
)
SYSTEM_FILES = (
    "/etc/os-release", "/usr/lib/os-release", "/etc/resolv.conf",
    "/proc/cpuinfo", "/proc/meminfo", "/proc/loadavg", "/proc/uptime",
    "/sys/devices/system/cpu",
)


class ReportTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="tr100-test-")
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.bin = self.root / "bin"
        self.bin.mkdir()
        # Only awk is real; unavailable optional tools cannot leak in from the host.
        (self.bin / "awk").symlink_to(shutil.which("awk"))
        self.env = {
            "PATH": str(self.bin), "LC_ALL": UTF8_LOCALE, "USER": "tester",
        }
        self.platform("Linux")
        self.command("id", {"-un": "tester"})
        self.command("hostname", {"-f": "host.test", "": "host.test"})
        self.command("who", {"am i": ""})
        self.command("getconf", {"_NPROCESSORS_ONLN": "8", "PAGESIZE": "4096"})
        self.command("date", {"+%s": "2000000000"})
        self.command("uptime", {
            "": "12:34:56 up 1 day, 2:03, 1 user, load average: 4.00, 2.00, 1.00",
        })
        self.command("df", {
            "-Pk /": "Filesystem 1024-blocks Used Available Capacity Mounted on\n"
                     "/dev/root 16777216 4194304 12582912 25% /",
        })

    def command(self, name, responses):
        """Create a command that fails for arguments not explicitly supplied."""
        code = "#!/bin/sh\ncase \"$*\" in\n"
        for args, response in responses.items():
            output, status = response if isinstance(response, tuple) else (response, 0)
            code += f"{shlex.quote(args)}) printf '%s\\n' {shlex.quote(output)}; exit {status};;\n"
        code += "*) exit 1;;\nesac\n"
        path = self.bin / name
        path.write_text(code)
        path.chmod(0o755)

    def platform(self, name, release="6.12-test"):
        self.command("uname", {
            "-s": name, "-r": release, "-n": "host.test", "-m": "x86_64",
        })

    def system_file(self, path, contents):
        target = self.root / path.lstrip("/")
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(contents)

    def sysctl(self, values):
        self.command("sysctl", {f"-n {key}": str(value) for key, value in values.items()})

    def linux(self):
        self.system_file("/etc/os-release",
                         'PRETTY_NAME="Debian GNU/Linux 12 (bookworm)"\n'
                         'VERSION="12 (bookworm)"\nVERSION_CODENAME=bookworm\n')
        self.system_file("/etc/resolv.conf", "nameserver 192.0.2.53\nnameserver 2001:db8::53\n")
        self.system_file("/proc/cpuinfo", "".join(
            f"processor : {i}\nmodel name : Fixture CPU\nphysical id : 0\ncpu MHz : 2400.0\n\n"
            for i in range(16)
        ))
        self.system_file("/proc/meminfo", "MemTotal: 16777216 kB\nMemAvailable: 8388608 kB\n")
        self.system_file("/proc/loadavg", "4.00 2.00 1.00 1/100 1234\n")
        self.system_file("/proc/uptime", "93780.25 100000.0\n")
        self.command("lscpu", {"": "CPU(s): 16\nModel name: Fixture CPU\n"
                                     "Socket(s): 2\nCore(s) per socket: 4\n"
                                     "Thread(s) per core: 2\nHypervisor vendor: KVM\n"
                                     "CPU max MHz: 3600.0"})
        self.command("ip", {"-o -4 addr show":
                          "1: lo inet 127.0.0.1/8 scope host lo\n"
                          "2: docker0 inet 172.17.0.1/16 scope global docker0\n"
                          "3: eth0 inet 192.0.2.10/24 scope global eth0"})
        self.command("lastlog", {"-u tester": "Username Port From Latest\n"
                                "tester pts/0 2001:db8::10 Fri Nov 1 10:20:30 +0000 2024"})

    def report(self, column_width=None):
        # Redirect OS data paths in a test copy, leaving deployment unchanged.
        source = SOURCE
        for path in SYSTEM_FILES:
            source = source.replace(path, str(self.root / path.lstrip("/")))
        if column_width is not None:
            # Exercise renderer boundaries while MAX_DATA_LEN remains unchanged.
            source = source.replace("\nset_current_len\n", f"\nCURRENT_LEN={column_width}\n")
        result = subprocess.run([BASH], input=source, env=self.env,
                                text=True, capture_output=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stderr, "")
        lines = result.stdout.splitlines()
        self.assertTrue(lines)
        self.assertEqual(len({len(line) for line in lines}), 1, result.stdout)
        rows = {}
        for line in lines:
            parts = line.split("│")
            if len(parts) == 4:
                rows[parts[1].strip()] = parts[2].strip()
                self.assertTrue(parts[2].strip(), line)
        return rows

    def test_linux_report(self):
        self.linux()
        self.env["SSH_CONNECTION"] = "2001:db8::20 12345 192.0.2.10 22"
        rows = self.report()
        expected = {
            "OS": "Debian GNU/Linux 12 (bookworm)",
            "PROCESSOR": "Fixture CPU", "CORES": "16 vCPU(s) / 2 Socket(s)",
            "HYPERVISOR": "KVM", "CPU FREQ": "2.40 GHz",
            "MACHINE IP": "192.0.2.10", "CLIENT  IP": "2001:db8::20",
            "DNS  IP 2": "2001:db8::53", "UPTIME": "1d 2h 3m",
            "MEMORY": "8.00/16.00 GiB [50.00%]",
            "VOLUME": "4.00/16.00 GiB [25.00%]",
            "LAST LOGIN": "Nov 1 10:20:30 2024", "": "2001:db8::10",
        }
        for name, value in expected.items():
            self.assertEqual(rows[name], value, name)
        width = len(rows["LOAD  1m"])
        self.assertEqual(rows["LOAD  1m"], "█" * int(width / 4) + "░" * (width - int(width / 4)))

    def test_linux_without_lscpu(self):
        self.linux()
        (self.bin / "lscpu").unlink()
        rows = self.report()
        self.assertEqual(rows["PROCESSOR"], "Fixture CPU")
        self.assertEqual(rows["CORES"], "16 vCPU(s) / 1 Socket(s)")
        self.assertEqual(rows["HYPERVISOR"], "N/A")

    def test_linux_sysfs_cpu_frequency(self):
        self.system_file("/proc/cpuinfo", "processor : 0\nHardware : ARM Cortex-A72\n")
        self.command("lscpu", {"": "CPU(s): 4\nCPU max MHz: 0.0"})
        for directory in ("cpu0/cpufreq", "cpufreq/policy4"):
            for attribute in ("cpuinfo_cur_freq", "scaling_cur_freq", "cpuinfo_max_freq"):
                with self.subTest(directory=directory, attribute=attribute):
                    path = f"/sys/devices/system/cpu/{directory}/{attribute}"
                    self.system_file(path, "1800000\n")
                    rows = self.report()
                    self.assertEqual(rows["CPU FREQ"], "1.80 GHz")
                    self.assertEqual(rows["PROCESSOR"], "ARM Cortex-A72")
                    (self.root / path.lstrip("/")).unlink()

    def test_linux_sysfs_frequency_priority_and_invalid_values(self):
        current = "/sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_cur_freq"
        scaling = "/sys/devices/system/cpu/cpufreq/policy4/scaling_cur_freq"
        maximum = "/sys/devices/system/cpu/cpufreq/policy4/cpuinfo_max_freq"
        self.system_file(current, "1700000\n")
        self.system_file(scaling, "1800000\n")
        self.system_file(maximum, "2400000\n")
        self.assertEqual(self.report()["CPU FREQ"], "1.70 GHz")
        self.system_file(current, "0\n")
        self.assertEqual(self.report()["CPU FREQ"], "1.80 GHz")
        for value in ("", "0", "0.0", "-1000", "unknown", "1800000 kHz"):
            with self.subTest(value=value):
                self.system_file(scaling, value)
                self.assertEqual(self.report()["CPU FREQ"], "2.40 GHz")
        self.system_file(maximum, "unknown\n")
        self.assertEqual(self.report()["CPU FREQ"], "N/A")

    def test_linux_frequency_preserves_proc_and_lscpu(self):
        self.linux()
        self.system_file("/sys/devices/system/cpu/cpufreq/policy0/scaling_cur_freq",
                         "1800000\n")
        self.assertEqual(self.report()["CPU FREQ"], "2.40 GHz")
        for value in ("", "0.0", "unknown", "2400 MHz"):
            with self.subTest(value=value):
                self.system_file("/proc/cpuinfo", f"processor : 0\ncpu MHz : {value}\n")
                self.assertEqual(self.report()["CPU FREQ"], "3.60 GHz")
        self.command("lscpu", {"": "CPU max MHz: 3600 MHz"})
        self.assertEqual(self.report()["CPU FREQ"], "1.80 GHz")

    def test_legacy_linux_memory(self):
        self.linux()
        self.system_file("/proc/meminfo",
                         "MemTotal: 8388608 kB\nMemFree: 1048576 kB\nBuffers: 524288 kB\n"
                         "Cached: 1048576 kB\nSReclaimable: 262144 kB\nShmem: 262144 kB\n")
        self.assertEqual(self.report()["MEMORY"], "5.50/8.00 GiB [68.75%]")

    def test_zero_and_missing_totals(self):
        self.linux()
        self.system_file("/proc/meminfo", "MemTotal: 0 kB\nMemAvailable: 0 kB\n")
        self.command("df", {"-Pk /": "Filesystem blocks used available capacity mount\n"
                           "/dev/root 0 0 0 0% /"})
        rows = self.report()
        for name in ("MEMORY", "USAGE", "VOLUME", "DISK USAGE"):
            self.assertEqual(rows[name], "N/A")
        self.system_file("/proc/meminfo", "MemTotal: 8388608 kB\n")
        self.assertEqual(self.report()["MEMORY"], "N/A")

    def test_overloaded_and_unavailable_load(self):
        self.linux()
        self.system_file("/proc/loadavg", "1000.00 0.00 2.00 1/100 1234\n")
        rows = self.report()
        self.assertEqual(set(rows["LOAD  1m"]), {"█"})
        self.assertEqual(set(rows["LOAD  5m"]), {"░"})
        self.command("getconf", {})
        self.system_file("/proc/cpuinfo", "")
        (self.bin / "lscpu").unlink()
        self.assertEqual(self.report()["LOAD  1m"], "N/A")

    def test_os_release_fallbacks(self):
        cases = (
            ('NAME="Example Linux"\nVERSION_ID="4.2"\n', "Example Linux 4.2"),
            ('NAME="Arch Linux"\n', "Arch Linux"),
            ('NAME="Example Linux"\nVERSION="4.2 (Current)"\n', "Example Linux 4.2 (Current)"),
        )
        for metadata, expected in cases:
            with self.subTest(expected=expected):
                self.system_file("/etc/os-release", metadata)
                self.assertEqual(self.report()["OS"], expected)
        (self.root / "etc/os-release").unlink()
        self.system_file("/usr/lib/os-release", 'PRETTY_NAME="Vendor Linux 1"\n')
        self.assertEqual(self.report()["OS"], "Vendor Linux 1")
        self.system_file("/etc/os-release", 'PRETTY_NAME="Local Linux 2"\n')
        self.assertEqual(self.report()["OS"], "Local Linux 2")

    def test_macos(self):
        self.platform("Darwin", "24.6.0")
        self.command("sw_vers", {"-productName": "macOS", "-productVersion": "15.8.2"})
        values = {
            "machdep.cpu.brand_string": "Apple Test CPU", "hw.logicalcpu": 8,
            "hw.packages": 1, "hw.memsize": 8589934592, "kern.hv_vmm_present": 0,
            "vm.loadavg": "{ 2.00 1.00 0.50 }",
            "kern.boottime": "{ sec = 1999906220, usec = 0 }",
        }
        self.sysctl(values)
        self.command("vm_stat", {"": "Mach Virtual Memory Statistics: (page size of 16384 bytes)\n"
                                "Pages free: 65536.\nPages inactive: 32768.\n"
                                "Pages speculative: 32768.\nPages wired down: 65536."})
        self.command("ifconfig", {"": "lo0: flags=8049<UP,LOOPBACK,RUNNING>\n"
                                 "    inet 127.0.0.1 netmask 0xff000000\n"
                                 "en0: flags=8863<UP,BROADCAST,RUNNING>\n"
                                 "    inet 192.0.2.11 netmask 0xffffff00"})
        self.command("last", {"-1 tester": "tester ttys000 Fri Nov 1 10:20 still logged in"})
        rows = self.report()
        self.assertEqual(rows["OS"], "macOS 15.8.2")
        self.assertEqual(rows["CORES"], "8 vCPU(s) / 1 Socket(s)")
        self.assertEqual(rows["MEMORY"], "6.00/8.00 GiB [75.00%]")
        self.assertEqual(rows["CPU FREQ"], "N/A")
        self.assertEqual(rows["MACHINE IP"], "192.0.2.11")
        self.assertEqual(rows["UPTIME"], "1d 2h 3m")
        self.assertEqual(rows["LAST LOGIN"], "Nov 1 10:20")
        values["hw.cpufrequency"] = 3200000000
        self.sysctl(values)
        self.assertEqual(self.report()["CPU FREQ"], "3.20 GHz")

    def test_macos_maximum_cpu_frequency_fallback(self):
        self.platform("Darwin")
        for current in (None, "", "0", "0.0", "unknown", "3200000000 Hz"):
            with self.subTest(current=current):
                values = {"hw.cpufrequency_max": 3200000000}
                if current is not None:
                    values["hw.cpufrequency"] = current
                self.sysctl(values)
                self.assertEqual(self.report()["CPU FREQ"], "3.20 GHz")
        self.sysctl({"hw.cpufrequency": 2800000000, "hw.cpufrequency_max": 3200000000})
        self.assertEqual(self.report()["CPU FREQ"], "2.80 GHz")
        for maximum in ("", "0", "0.0", "unknown"):
            with self.subTest(maximum=maximum):
                self.sysctl({"hw.cpufrequency_max": maximum})
                self.assertEqual(self.report()["CPU FREQ"], "N/A")

    def test_freebsd_and_dragonfly(self):
        values = {
            "hw.model": "AMD EPYC", "hw.ncpu": 16, "hw.clockrate": 2600,
            "hw.physmem": 17179869184, "hw.pagesize": 4096,
            "vm.stats.vm.v_free_count": 524288, "vm.stats.vm.v_inactive_count": 262144,
            "vm.loadavg": "{ 1.00 0.50 0.25 }", "kern.vm_guest": "bhyve",
            "kern.boottime": "{ sec = 1999906220, usec = 0 }",
        }
        self.sysctl(values)
        self.command("freebsd-version", {"-u": "14.3-RELEASE-p1"})
        for name, release in (("FreeBSD", "14.3-RELEASE"), ("DragonFly", "6.4.1")):
            with self.subTest(platform=name):
                self.platform(name, release)
                rows = self.report()
                expected_os = "FreeBSD 14.3-RELEASE-p1" if name == "FreeBSD" else "DragonFly 6.4.1"
                self.assertEqual(rows["OS"], expected_os)
                self.assertEqual(rows["CORES"], "16 vCPU(s)")
                self.assertEqual(rows["CPU FREQ"], "2.60 GHz")
                self.assertEqual(rows["HYPERVISOR"], "bhyve")
                self.assertEqual(rows["MEMORY"], "13.00/16.00 GiB [81.25%]")
                self.assertEqual(rows["UPTIME"], "1d 2h 3m")

    def test_openbsd_and_netbsd(self):
        self.sysctl({"hw.model": "Fixture CPU", "hw.ncpu": 4,
                     "hw.physmem64": 8589934592, "hw.pagesize": 4096})
        self.command("vmstat", {"-s": "4096 bytes per page\n262144 pages free\n"
                               "262144 pages inactive\n524288 pages active"})
        for name in ("OpenBSD", "NetBSD"):
            with self.subTest(platform=name):
                self.platform(name, "7.0")
                rows = self.report()
                self.assertEqual(rows["OS"], f"{name} 7.0")
                self.assertEqual(rows["MEMORY"], "6.00/8.00 GiB [75.00%]")
                self.assertEqual(rows["CORES"], "4 vCPU(s)")

    def test_zfs_capacity_and_full_pool(self):
        self.linux()
        self.command("zpool", {"list -H -o health zroot": "ONLINE"})
        for available, expected in (
            (1073741824, "3.00/4.00 GiB [75.00%]"),
            (0, "3.00/3.00 GiB [100.00%]"),
        ):
            with self.subTest(available=available):
                self.command("zfs", {
                    "get -o value -Hp used zroot/ROOT/os": "3221225472",
                    "get -o value -Hp available zroot/ROOT/os": str(available),
                })
                rows = self.report()
                self.assertEqual(rows["VOLUME"], expected)
                self.assertEqual(rows["ZFS HEALTH"], "ONLINE")
                if available == 0:
                    self.assertEqual(set(rows["DISK USAGE"]), {"█"})

    def test_zfs_missing_dataset_uses_df(self):
        self.linux()
        self.command("zfs", {})
        rows = self.report()
        self.assertEqual(rows["VOLUME"], "4.00/16.00 GiB [25.00%]")
        self.assertNotIn("ZFS HEALTH", rows)

    def test_unknown_platform_and_missing_tools(self):
        self.platform("OtherOS", "1.2.3")
        for name in ("getconf", "df", "uptime", "hostname"):
            (self.bin / name).unlink()
        rows = self.report()
        self.assertEqual(rows["OS"], "OtherOS 1.2.3")
        self.assertEqual(rows["HOSTNAME"], "host.test")
        self.assertEqual(rows["MACHINE IP"], "No IP found")
        for name in ("MEMORY", "VOLUME", "CORES", "CPU FREQ", "LOAD  1m", "UPTIME", "LAST LOGIN"):
            self.assertEqual(rows[name], "N/A")

    def test_bsd_uptime_format_without_sysctl(self):
        self.platform("OpenBSD", "7.0")
        self.command("uptime", {
            "": "12:34PM up 1 day, 2:03, 1 user, load averages: 4.00, 2.00, 1.00",
        })
        rows = self.report()
        self.assertEqual(rows["UPTIME"], "1 day, 2:03")
        self.assertEqual(set(rows["LOAD  1m"]), {"█", "░"})

    def test_ipv6_only_network(self):
        self.command("ifconfig", {"": "lo0: flags=8049<UP,LOOPBACK>\n"
                                 "    inet6 ::1 prefixlen 128\n"
                                 "en0: flags=8863<UP,BROADCAST>\n"
                                 "    inet6 fe80::1%en0 prefixlen 64\n"
                                 "    inet6 2001:db8::12 prefixlen 64"})
        self.assertEqual(self.report()["MACHINE IP"], "2001:db8::12")

    def test_macos_dns_uses_scutil_and_removes_duplicates(self):
        self.platform("Darwin")
        self.system_file("/etc/resolv.conf", "nameserver 192.0.2.99\n")
        self.command("scutil", {"--dns":
            "DNS configuration\nresolver #1\n"
            "  search domain[0] : example.test\n"
            "  nameserver[0] : 192.0.2.53\n"
            "  nameserver[1] : 2001:db8::53\n"
            "resolver #2\n  nameserver[0] : fe80::1%en0\n"
            "DNS configuration (for scoped queries)\n"
            "resolver #1\n  nameserver[0] : 192.0.2.53\n"
            "  nameserver[1] : 2001:db8::53\n"})
        rows = self.report()
        self.assertEqual([value for name, value in rows.items() if name.startswith("DNS")],
                         ["192.0.2.53", "2001:db8::53", "fe80::1%en0"])

    def test_macos_dns_falls_back_to_resolv_conf(self):
        self.platform("Darwin")
        self.system_file("/etc/resolv.conf",
                         "# Local resolver\nnameserver 192.0.2.53\n"
                         "nameserver 192.0.2.53\nnameserver 2001:db8::53\n"
                         "nameserver\n")
        for response in (None, "", "No DNS configuration available", "nameserver[0] :",
                         ("nameserver[0] : 192.0.2.99", 1)):
            with self.subTest(response=response):
                if response is not None:
                    self.command("scutil", {"--dns": response})
                rows = self.report()
                self.assertEqual([value for name, value in rows.items() if name.startswith("DNS")],
                                 ["192.0.2.53", "2001:db8::53"])
        (self.root / "etc/resolv.conf").unlink()
        self.assertFalse(any(name.startswith("DNS") for name in self.report()))

    def test_linux_dns_ignores_scutil(self):
        self.linux()
        self.command("scutil", {"--dns": "nameserver[0] : 192.0.2.99"})
        rows = self.report()
        self.assertEqual(rows["DNS  IP 1"], "192.0.2.53")
        self.assertEqual(rows["DNS  IP 2"], "2001:db8::53")

    def test_never_logged_in(self):
        self.command("lastlog", {"-u tester": "Username Port From Latest\n"
                                "tester **Never logged in**"})
        self.assertEqual(self.report()["LAST LOGIN"], "Never logged in")

    def test_linux_prefers_lastlog2(self):
        self.linux()
        for host in ("192.0.2.21", "2001:db8::21", ""):
            with self.subTest(host=host):
                self.command("lastlog2", {"-u tester": "Username Port From Latest\n"
                             f"tester pts/1 {host} Sun Dec 6 11:22:33 +0000 2026"})
                rows = self.report()
                self.assertEqual(rows["LAST LOGIN"], "Dec 6 11:22:33 2026")
                if host:
                    self.assertEqual(rows[""], host)
                else:
                    self.assertNotIn("", rows)
        (self.bin / "lastlog").unlink()
        self.assertEqual(self.report()["LAST LOGIN"], "Dec 6 11:22:33 2026")

    def test_linux_lastlog2_never_logged_in(self):
        self.linux()
        self.command("lastlog2", {"-u tester": "Username Port From Latest\n"
                                 "tester **Never logged in**"})
        rows = self.report()
        self.assertEqual(rows["LAST LOGIN"], "Never logged in")
        self.assertNotIn("", rows)

    def test_linux_lastlog2_falls_back_on_unusable_records(self):
        self.command("last", {"-1 tester":
            "tester pts/0 192.0.2.20 Fri Nov 1 10:21 - 11:20 (00:59)\n"
            "\nwtmp begins Fri Nov 1 00:00:00 2024"})
        for response in ("", "Username Port From Latest", "tester pts/1 (unknown)",
                         "other-user **Never logged in**",
                         ("tester pts/1 192.0.2.21 Sun Dec 6 11:22:33 +0000 2026", 1)):
            with self.subTest(response=response):
                self.linux()
                self.command("lastlog2", {"-u tester": response})
                rows = self.report()
                self.assertEqual(rows["LAST LOGIN"], "Nov 1 10:20:30 2024")
                self.assertEqual(rows[""], "2001:db8::10")
                self.command("lastlog", {"-u tester": ("Cannot read login database", 1)})
                rows = self.report()
                self.assertEqual(rows["LAST LOGIN"], "Nov 1 10:21")
                self.assertEqual(rows[""], "192.0.2.20")
        (self.bin / "last").unlink()
        rows = self.report()
        self.assertEqual(rows["LAST LOGIN"], "N/A")
        self.assertNotIn("", rows)

    def test_macos_login_ignores_lastlog2(self):
        self.platform("Darwin")
        self.command("lastlog2", {"-u tester": "tester **Never logged in**"})
        self.command("last", {"-1 tester": "tester ttys000 Fri Nov 1 10:20 still logged in"})
        self.assertEqual(self.report()["LAST LOGIN"], "Nov 1 10:20")

    def test_linux_without_lastlog_uses_last(self):
        self.linux()
        (self.bin / "lastlog").unlink()
        self.command("last", {
            "-1 tester": "tester pts/0 192.0.2.20 Fri Nov 1 10:20 - 11:20 (01:00)\n"
                         "\nwtmp begins Fri Nov 1 00:00:00 2024",
        })
        rows = self.report()
        self.assertEqual(rows["LAST LOGIN"], "Nov 1 10:20")
        self.assertEqual(rows[""], "192.0.2.20")

    def test_linux_without_login_tools(self):
        self.linux()
        (self.bin / "lastlog").unlink()
        rows = self.report()
        self.assertEqual(rows["LAST LOGIN"], "N/A")
        self.assertNotIn("", rows)

    def test_data_and_graphs_at_column_boundaries(self):
        # Upstream #23/#25: exact-fit data and graphs must survive truncation rules.
        self.linux()
        for locale in (UTF8_LOCALE, "C"):
            self.env["LC_ALL"] = locale
            for width in (20, 31, 32):
                for size in (width - 1, width, width + 1, width + 20):
                    with self.subTest(locale=locale, width=width, size=size):
                        value = "x" * size
                        self.command("hostname", {"-f": value})
                        rows = self.report(column_width=width)
                        expected = value if size <= width else "x" * (width - 3) + "..."
                        self.assertEqual(rows["HOSTNAME"], expected)
                        for name in ("LOAD  1m", "LOAD  5m", "LOAD 15m", "DISK USAGE", "USAGE"):
                            self.assertEqual(len(rows[name]), width, name)
                            self.assertLessEqual(set(rows[name]), {"█", "░"}, name)

    def test_long_values_remain_aligned(self):
        self.command("hostname", {"-f": "a-very-long-hostname-that-exceeds-the-report-width.test"})
        rows = self.report()
        self.assertTrue(rows["HOSTNAME"].endswith("..."))
        self.assertEqual(len(rows["HOSTNAME"]), 32)

    def test_graphs_in_plain_c_locale(self):
        self.linux()
        self.env["LC_ALL"] = "C"
        rows = self.report()
        self.assertEqual(set(rows["LOAD  1m"]), {"█", "░"})
        self.assertNotIn("...", rows["USAGE"])

    def test_macos_shared_apfs_capacity(self):
        self.platform("Darwin", "24.6.0")
        self.command("df", {"-Pk /":
            "Filesystem 1024-blocks Used Available Capacity Mounted on\n"
            "/dev/disk3s1s1 104857600 1048576 41943040 3% /"})
        rows = self.report()
        self.assertEqual(rows["VOLUME"], "60.00/100.00 GiB [60.00%]")
        width = len(rows["DISK USAGE"])
        self.assertEqual(rows["DISK USAGE"].count("█"), int(width * 0.6))
        # Linux keeps df's used-block count instead of counting reserved blocks.
        self.platform("Linux")
        self.assertEqual(self.report()["VOLUME"], "1.00/100.00 GiB [1.00%]")


if __name__ == "__main__":
    print(f"Testing with {BASH}")
    unittest.main()
