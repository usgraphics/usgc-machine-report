#!/usr/bin/env bash
# TR-100 Machine Report
#
# BSD 3-Clause License
#
# Copyright (c) 2024, U.S. Graphics, LLC.
#
# Redistribution and use in source and binary forms, with or without
# modification, are permitted provided that the following conditions are met:
#
# 1. Redistributions of source code must retain the above copyright notice, this
#    list of conditions and the following disclaimer.
#
# 2. Redistributions in binary form must reproduce the above copyright notice,
#    this list of conditions and the following disclaimer in the documentation
#    and/or other materials provided with the distribution.
#
# 3. Neither the name of the copyright holder nor the names of its
#    contributors may be used to endorse or promote products derived from
#    this software without specific prior written permission.
#
# THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
# AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
# IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
# DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE
# FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
# DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR
# SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER
# CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY,
# OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
# OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.

# Global variables
MAX_NAME_LEN=13

MIN_DATA_LEN=20
MAX_DATA_LEN=32

BORDERS_AND_PADDING=7

# Basic configuration, change as needed
report_title="UNITED STATES GRAPHICS COMPANY"
last_login_ip_present=0
zfs_present=0
zfs_filesystem="zroot/ROOT/os"

# Utilities
max_length() {
    local max_len=$MIN_DATA_LEN
    local len
    local str

    for str in "$@"; do
        len=${#str}
        if (( len > max_len )); then
            max_len=$len
        fi
    done

    if [ "$max_len" -lt "$MAX_DATA_LEN" ]; then
        printf '%s' "$max_len"
    else
        printf '%s' "$MAX_DATA_LEN"
    fi
}

# All data strings must go here
set_current_len() {
    CURRENT_LEN=$(max_length                                     \
        "$report_title"                                          \
        "$os_name"                                               \
        "$os_kernel"                                             \
        "$net_hostname"                                          \
        "$net_machine_ip"                                        \
        "$net_client_ip"                                         \
        "$net_current_user"                                      \
        "$cpu_model"                                             \
        "${net_dns_ip[@]}"                                       \
        "$cpu_topology"                                         \
        "$cpu_hypervisor"                                        \
        "$cpu_freq"                                              \
        "$cpu_1min_bar_graph"                                    \
        "$cpu_5min_bar_graph"                                    \
        "$cpu_15min_bar_graph"                                   \
        "$disk_usage"                                            \
        "$disk_bar_graph"                                        \
        "$zfs_health"                                            \
        "$mem_usage"                                             \
        "${mem_bar_graph}"                                       \
        "$last_login_time"                                       \
        "$last_login_ip"                                         \
        "$sys_uptime"                                            \
    )
}

PRINT_HEADER() {
    local length=$((CURRENT_LEN+MAX_NAME_LEN+BORDERS_AND_PADDING))

    local top="┌"
    local bottom="├"
    for (( i = 0; i < length - 2; i++ )); do
        top+="┬"
        bottom+="┴"
    done
    top+="┐"
    bottom+="┤"

    printf '%s\n' "$top"
    printf '%s\n' "$bottom"
}

PRINT_CENTERED_DATA() {
    local max_len=$((CURRENT_LEN+MAX_NAME_LEN-BORDERS_AND_PADDING))
    local text="$1"
    local total_width=$((max_len + 12))

    local text_len=${#text}
    local padding_left=$(( (total_width - text_len) / 2 ))
    local padding_right=$(( total_width - text_len - padding_left ))

    printf "│%${padding_left}s%s%${padding_right}s│\n" "" "$text" ""
}

PRINT_DIVIDER() {
    # either "top" or "bottom", no argument means middle divider
    local side="$1"
    case "$side" in
        "top")
            local left_symbol="├"
            local middle_symbol="┬"
            local right_symbol="┤"
            ;;
        "bottom")
            local left_symbol="└"
            local middle_symbol="┴"
            local right_symbol="┘"
            ;;
        *)
            local left_symbol="├"
            local middle_symbol="┼"
            local right_symbol="┤"
    esac

    local length=$((CURRENT_LEN+MAX_NAME_LEN+BORDERS_AND_PADDING))
    local divider="$left_symbol"
    for (( i = 0; i < length - 3; i++ )); do
        divider+="─"
        if [ "$i" -eq 14 ]; then
            divider+="$middle_symbol"
        fi
    done
    divider+="$right_symbol"
    printf '%s\n' "$divider"
}

PRINT_DATA() {
    local name="$1"
    local data="$2"
    local max_data_len=$CURRENT_LEN

    if (( ${#name} > MAX_NAME_LEN )); then
        name="${name:0:MAX_NAME_LEN-3}..."
    fi

    # A graph that exactly fills its column must not be truncated.
    if (( ${#data} > max_data_len )); then
        data="${data:0:max_data_len-3}..."
    fi

    printf '│ %-*s │ %s%*s │\n' "$MAX_NAME_LEN" "$name" "$data" \
        "$((max_data_len - ${#data}))" ""
}

PRINT_GRAPH() {
    if [ "$2" = "N/A" ]; then
        PRINT_DATA "$1" "$2"
    else
        # Graphs already fill the column, even when a C locale counts UTF-8 bytes.
        printf '│ %-*s │ %s │\n' "$MAX_NAME_LEN" "$1" "$2"
    fi
}

PRINT_FOOTER() {
    local length=$((CURRENT_LEN+MAX_NAME_LEN+BORDERS_AND_PADDING))
    local footer="└"
    for (( i = 0; i < length - 3; i++ )); do
        footer+="─"
        if [ "$i" -eq 14 ]; then
            footer+="┴"
        fi
    done
    footer+="┘"
    printf '%s\n' "$footer"
}

is_number() {
    [[ $1 =~ ^[0-9]+([.][0-9]+)?$ ]]
}

is_positive_number() {
    is_number "$1" && [[ $1 =~ [1-9] ]]
}

format_usage() {
    local used=$1 total=$2 divisor=$3
    if ! is_number "$used" || ! is_number "$total"; then
        printf 'N/A'
        return
    fi
    LC_ALL=C awk -v used="$used" -v total="$total" -v divisor="$divisor" '
        BEGIN {
            if (total <= 0) { printf "N/A"; exit }
            printf "%.2f/%.2f GiB [%.2f%%]", used / divisor, total / divisor, used / total * 100
        }'
}

bar_graph() {
    local num_blocks
    local width=$CURRENT_LEN
    local graph=""
    local used=$1
    local total=$2
    local i

    if ! is_number "$used" || ! is_number "$total"; then
        printf 'N/A'
        return
    fi

    num_blocks=$(LC_ALL=C awk -v used="$used" -v total="$total" -v width="$width" '
        BEGIN {
            if (total <= 0) { print "N/A"; exit }
            blocks = int(used / total * width)
            if (blocks > width) blocks = width
            printf "%d", blocks
        }')
    if [ "$num_blocks" = "N/A" ]; then
        printf 'N/A'
        return
    fi

    for (( i = 0; i < num_blocks; i++ )); do
        graph+="█"
    done
    for (( i = num_blocks; i < width; i++ )); do
        graph+="░"
    done
    printf "%s" "${graph}"
}

get_ip_addr() {
    local ipv4_address="" ipv6_address="" interfaces

    if command -v ip >/dev/null 2>&1; then
        ipv4_address=$(ip -o -4 addr show 2>/dev/null | awk '
            $2 !~ /^lo[0-9]*$/ && $2 !~ /^docker/ {
                split($4, a, "/"); if (!found++) print a[1]
            }')
        if [ -z "$ipv4_address" ]; then
            ipv6_address=$(ip -o -6 addr show scope global 2>/dev/null | awk '
                $2 !~ /^lo[0-9]*$/ && $2 !~ /^docker/ {
                    split($4, a, "/"); if (!found++) print a[1]
                }')
        fi
    fi

    if [ -z "$ipv4_address$ipv6_address" ] && command -v ifconfig >/dev/null 2>&1; then
        interfaces=$(ifconfig 2>/dev/null)
        ipv4_address=$(awk '
            /^[^[:space:]]/ {iface=$1; sub(/:$/, "", iface)}
            iface !~ /^lo[0-9]*$/ && iface !~ /^docker/ && /inet / {
                address=$2; sub(/^addr:/, "", address)
                if (address !~ /^127[.]/ && !found++) print address
            }' <<< "$interfaces")
        if [ -z "$ipv4_address" ]; then
            ipv6_address=$(awk '
                /^[^[:space:]]/ {iface=$1; sub(/:$/, "", iface)}
                iface !~ /^lo[0-9]*$/ && iface !~ /^docker/ && /inet6 / {
                    address=($2 == "addr:" ? $3 : $2); sub(/\/.*/, "", address)
                    if (address != "::1" && address !~ /^fe80:/ && !found++) print address
                }' <<< "$interfaces")
        fi
    fi

    printf '%s' "${ipv4_address:-${ipv6_address:-No IP found}}"
}

# sysctl keys vary between macOS and BSDs; try the supported names in order.
read_sysctl() {
    local key value
    command -v sysctl >/dev/null 2>&1 || return
    for key in "$@"; do
        value=$(LC_ALL=C sysctl -n "$key" 2>/dev/null) || continue
        if [ -n "$value" ]; then
            printf '%s' "$value"
            return
        fi
    done
}

# Operating System Information
os_type=$(uname -s)
os_kernel="$os_type $(uname -r)"
os_name=$os_kernel
case "$os_type" in
    Linux)
        for release_file in /etc/os-release /usr/lib/os-release; do
            if [ -r "$release_file" ]; then
                os_name=$(
                    unset PRETTY_NAME NAME VERSION VERSION_ID
                    # shellcheck disable=SC1090
                    . "$release_file"
                    os_version=${VERSION:-$VERSION_ID}
                    printf '%s' "${PRETTY_NAME:-${NAME:-Linux}${os_version:+ $os_version}}"
                )
                break
            fi
        done
        ;;
    Darwin)
        if command -v sw_vers >/dev/null 2>&1; then
            os_product=$(sw_vers -productName 2>/dev/null)
            os_version=$(sw_vers -productVersion 2>/dev/null)
            if [ -n "$os_product" ]; then
                os_name="$os_product${os_version:+ $os_version}"
            fi
        fi
        ;;
    FreeBSD)
        if command -v freebsd-version >/dev/null 2>&1; then
            os_version=$(freebsd-version -u 2>/dev/null)
            os_name="FreeBSD ${os_version:-$(uname -r)}"
        fi
        ;;
esac

# Network Information
net_current_user=$(id -un 2>/dev/null)
net_current_user=${net_current_user:-${USER:-N/A}}
net_hostname=$(hostname -f 2>/dev/null)
if [ -z "$net_hostname" ]; then net_hostname=$(hostname 2>/dev/null); fi
if [ -z "$net_hostname" ]; then net_hostname=$(uname -n); fi
net_hostname=${net_hostname:-Not Defined}

net_machine_ip=$(get_ip_addr)
net_client_ip=${SSH_CONNECTION%% *}
if [ -z "$net_client_ip" ]; then net_client_ip=${SSH_CLIENT%% *}; fi
if [ -z "$net_client_ip" ]; then
    net_client_ip=$(who am i 2>/dev/null | awk '{gsub(/[()]/, "", $5); print $5}')
fi
net_client_ip=${net_client_ip:-Not connected}
net_dns_servers=""
if [ "$os_type" = Darwin ] && command -v scutil >/dev/null 2>&1; then
    # macOS keeps scoped and supplemental resolvers outside resolv.conf.
    net_dns_info=$(LC_ALL=C scutil --dns 2>/dev/null) || net_dns_info=""
    net_dns_servers=$(awk '
        $1 ~ /^nameserver\[[0-9]+\]$/ && $2 == ":" && NF >= 3 {print $3}
    ' <<< "$net_dns_info")
fi
if [ -z "$net_dns_servers" ] && [ -r /etc/resolv.conf ]; then
    net_dns_servers=$(awk '$1 == "nameserver" && NF >= 2 {print $2}' /etc/resolv.conf)
fi
net_dns_ip=()
while IFS= read -r dns_ip; do
    net_dns_ip+=("$dns_ip")
done < <(awk 'NF && !seen[$0]++' <<< "$net_dns_servers")

# CPU Information
cpu_model="" cpu_hypervisor="" cpu_cores="" cpu_sockets="" cpu_freq_mhz=""
case "$os_type" in
    Linux)
        if command -v lscpu >/dev/null 2>&1; then
            cpu_info=$(LC_ALL=C lscpu 2>/dev/null)
            cpu_model=$(awk -F: '$1 == "Model name" {sub(/^[[:space:]]+/, "", $2); print $2; exit}' <<< "$cpu_info")
            cpu_hypervisor=$(awk -F: '$1 == "Hypervisor vendor" {sub(/^[[:space:]]+/, "", $2); print $2; exit}' <<< "$cpu_info")
            cpu_cores=$(awk -F: '$1 == "CPU(s)" {print $2 + 0; exit}' <<< "$cpu_info")
            cpu_sockets=$(awk -F: '$1 == "Socket(s)" {print $2 + 0; exit}' <<< "$cpu_info")
            cpu_freq_mhz=$(awk -F: '$1 == "CPU max MHz" {
                gsub(/^[[:space:]]+|[[:space:]]+$/, "", $2); print $2; exit
            }' <<< "$cpu_info")
            if [ -n "$cpu_info" ]; then cpu_hypervisor=${cpu_hypervisor:-Bare Metal}; fi
        fi
        if [ -r /proc/cpuinfo ]; then
            if [ -z "$cpu_model" ]; then
                cpu_model=$(awk -F: '/^(model name|Hardware|Processor)[[:space:]]*:/ {
                    sub(/^[[:space:]]+/, "", $2); print $2; exit
                }' /proc/cpuinfo)
            fi
            if [ -z "$cpu_cores" ]; then
                cpu_cores=$(awk '/^processor[[:space:]]*:/ {n++} END {if (n) print n}' /proc/cpuinfo)
            fi
            if [ -z "$cpu_sockets" ]; then
                cpu_sockets=$(awk -F: '/^physical id[[:space:]]*:/ {sockets[$2]=1}
                    END {for (id in sockets) n++; if (n) print n}' /proc/cpuinfo)
            fi
            cpu_current_mhz=$(awk -F: '/^cpu MHz[[:space:]]*:/ {
                gsub(/^[[:space:]]+|[[:space:]]+$/, "", $2); print $2; exit
            }' /proc/cpuinfo)
            if is_positive_number "$cpu_current_mhz"; then cpu_freq_mhz=$cpu_current_mhz; fi
        fi
        if ! is_positive_number "$cpu_freq_mhz"; then
            # CPUFreq exposes kHz; prefer hardware readings, then scaling or maximum.
            for cpu_freq_source in cpuinfo_cur_freq scaling_cur_freq cpuinfo_max_freq; do
                for cpu_freq_file in /sys/devices/system/cpu/cpufreq/policy[0-9]*/"$cpu_freq_source" \
                                     /sys/devices/system/cpu/cpu[0-9]*/cpufreq/"$cpu_freq_source"; do
                    [ -r "$cpu_freq_file" ] || continue
                    read -r cpu_freq_khz 2>/dev/null < "$cpu_freq_file"
                    if is_positive_number "$cpu_freq_khz"; then
                        cpu_freq_mhz=$(LC_ALL=C awk -v khz="$cpu_freq_khz" 'BEGIN {print khz / 1000}')
                        break 2
                    fi
                done
            done
        fi
        ;;
    Darwin|FreeBSD|OpenBSD|NetBSD|DragonFly)
        cpu_model=$(read_sysctl machdep.cpu.brand_string hw.model)
        cpu_cores=$(read_sysctl hw.logicalcpu hw.ncpu)
        cpu_sockets=$(read_sysctl hw.packages)
        for cpu_freq_key in hw.cpufrequency hw.cpufrequency_max; do
            cpu_freq_hz=$(read_sysctl "$cpu_freq_key")
            if is_positive_number "$cpu_freq_hz"; then
                cpu_freq_mhz=$(LC_ALL=C awk -v hz="$cpu_freq_hz" 'BEGIN {print hz / 1000000}')
                break
            fi
        done
        if ! is_positive_number "$cpu_freq_mhz"; then
            cpu_freq_mhz=$(read_sysctl dev.cpu.0.freq hw.clockrate hw.cpuspeed)
        fi
        cpu_guest=$(read_sysctl kern.vm_guest kern.hv_vmm_present)
        case "$cpu_guest" in
            none|0) cpu_hypervisor="Bare Metal" ;;
            1) cpu_hypervisor="Virtual Machine" ;;
            *) cpu_hypervisor=$cpu_guest ;;
        esac
        ;;
esac
if ! is_number "$cpu_cores" || [ "$cpu_cores" = 0 ]; then
    cpu_cores=$(getconf _NPROCESSORS_ONLN 2>/dev/null)
fi
cpu_model=${cpu_model:-$(uname -m)}
cpu_hypervisor=${cpu_hypervisor:-N/A}
cpu_topology="N/A"
if is_number "$cpu_cores" && [ "$cpu_cores" != 0 ]; then
    cpu_topology="$cpu_cores vCPU(s)"
    if is_number "$cpu_sockets" && [ "$cpu_sockets" != 0 ]; then
        cpu_topology+=" / $cpu_sockets Socket(s)"
    fi
fi
cpu_freq="N/A"
if is_number "$cpu_freq_mhz"; then
    cpu_freq=$(LC_ALL=C awk -v mhz="$cpu_freq_mhz" 'BEGIN {
        if (mhz > 0) printf "%.2f GHz", mhz / 1000; else printf "N/A"
    }')
fi

# Load averages: procfs on Linux, sysctl on BSDs, then portable uptime output.
uptime_info=$(LC_ALL=C uptime 2>/dev/null)
load_avg_1min="" load_avg_5min="" load_avg_15min=""
if [ "$os_type" = Linux ] && [ -r /proc/loadavg ]; then
    read -r load_avg_1min load_avg_5min load_avg_15min _ < /proc/loadavg
elif [ "$os_type" != Linux ]; then
    read -r load_avg_1min load_avg_5min load_avg_15min < <(
        read_sysctl vm.loadavg | awk '{gsub(/[{}]/, ""); print $1, $2, $3}')
fi
if ! is_number "$load_avg_1min"; then
    read -r load_avg_1min load_avg_5min load_avg_15min < <(
        awk '/load averages?:/ {
            sub(/^.*load averages?:[[:space:]]*/, ""); gsub(/,/, ""); print $1, $2, $3
        }' <<< "$uptime_info")
fi

# Memory Information (KiB internally; available memory is a platform estimate).
mem_total="" mem_available="" mem_used=""
case "$os_type" in
    Linux)
        if [ -r /proc/meminfo ]; then
            read -r mem_total mem_available < <(LC_ALL=C awk '
                {memory[$1]=$2}
                END {
                    if (!("MemTotal:" in memory)) exit
                    printf "%.0f", memory["MemTotal:"]
                    if ("MemAvailable:" in memory) available=memory["MemAvailable:"]
                    else if ("MemFree:" in memory)
                        available=memory["MemFree:"] + memory["Buffers:"] + memory["Cached:"] + memory["SReclaimable:"] - memory["Shmem:"]
                    else exit
                    printf " %.0f\n", (available < 0 ? 0 : available)
                }' /proc/meminfo)
        fi
        ;;
    Darwin)
        mem_bytes=$(read_sysctl hw.memsize)
        mem_available=$(LC_ALL=C vm_stat 2>/dev/null | awk '
            NR == 1 {for (i=1; i<=NF; i++) if ($i == "of") pagesize=$(i+1)}
            /^Pages (free|inactive|speculative):/ {gsub(/[.]/, "", $NF); pages+=$NF; found=1}
            END {if (pagesize > 0 && found) printf "%.0f", pages * pagesize / 1024}')
        ;;
    FreeBSD|DragonFly)
        mem_bytes=$(read_sysctl hw.physmem hw.realmem)
        mem_pagesize=$(read_sysctl vm.stats.vm.v_page_size hw.pagesize)
        mem_free_pages=$(read_sysctl vm.stats.vm.v_free_count)
        mem_inactive_pages=$(read_sysctl vm.stats.vm.v_inactive_count)
        mem_cache_pages=$(read_sysctl vm.stats.vm.v_cache_count)
        if is_number "$mem_pagesize" && is_number "$mem_free_pages"; then
            mem_available=$(LC_ALL=C awk -v size="$mem_pagesize" -v free="$mem_free_pages" \
                -v inactive="$mem_inactive_pages" -v cache="$mem_cache_pages" \
                'BEGIN {printf "%.0f", (free + inactive + cache) * size / 1024}')
        fi
        ;;
    OpenBSD|NetBSD)
        mem_bytes=$(read_sysctl hw.physmem64 hw.physmem)
        mem_pagesize=$(read_sysctl hw.pagesize)
        if ! is_number "$mem_pagesize"; then mem_pagesize=$(getconf PAGESIZE 2>/dev/null); fi
        mem_available=$(LC_ALL=C vmstat -s 2>/dev/null | awk -v size="$mem_pagesize" '
            /pages (free|inactive)$/ {pages+=$1; found=1}
            /bytes per page$/ {size=$1}
            END {if (size > 0 && found) printf "%.0f", pages * size / 1024}')
        ;;
esac
if [ "$os_type" != Linux ] && is_number "$mem_bytes"; then
    mem_total=$(LC_ALL=C awk -v bytes="$mem_bytes" 'BEGIN {printf "%.0f", bytes / 1024}')
fi
if is_number "$mem_total" && is_number "$mem_available"; then
    mem_used=$(LC_ALL=C awk -v total="$mem_total" -v available="$mem_available" '
        BEGIN {if (available > total) available=total; printf "%.0f", total - available}')
fi
mem_usage=$(format_usage "$mem_used" "$mem_total" 1048576)

# Disk Information
if command -v zfs >/dev/null 2>&1 &&
    zfs_available=$(zfs get -o value -Hp available "$zfs_filesystem" 2>/dev/null) &&
    zfs_used=$(zfs get -o value -Hp used "$zfs_filesystem" 2>/dev/null) &&
    is_number "$zfs_available" && is_number "$zfs_used"; then
    zfs_present=1
    zfs_health=$(zpool list -H -o health "${zfs_filesystem%%/*}" 2>/dev/null)
    zfs_health=${zfs_health:-N/A}
    zfs_total=$(LC_ALL=C awk -v used="$zfs_used" -v available="$zfs_available" 'BEGIN { printf "%.0f", used + available }')
    disk_usage=$(format_usage "$zfs_used" "$zfs_total" 1073741824)
else
    # Thanks https://github.com/AnarchistHoneybun
    root_partition="/"
    read -r root_total root_used root_available < <(
        LC_ALL=C df -Pk "$root_partition" 2>/dev/null | awk 'NR==2 {print $2, $3, $4}')
    if [ "$os_type" = Darwin ] && is_number "$root_total" && is_number "$root_available"; then
        # APFS reports this volume's usage but shares capacity and free space.
        # Include sibling volumes and snapshots by subtracting shared free space.
        root_used=$(LC_ALL=C awk -v total="$root_total" -v available="$root_available" '
            BEGIN {if (available <= total) printf "%.0f", total - available}')
    fi
    disk_usage=$(format_usage "$root_used" "$root_total" 1048576)
fi

# Last login and Uptime
last_login="" last_login_ip="" last_login_time=""
last_login_tools=(lastlog last)
if [ "$os_type" = Linux ]; then
    last_login_tools=(lastlog2 "${last_login_tools[@]}")
fi
for login_tool in "${last_login_tools[@]}"; do
    command -v "$login_tool" >/dev/null 2>&1 || continue
    if [ "$login_tool" = last ]; then
        last_login=$(LC_ALL=C last -1 "$net_current_user" 2>/dev/null) || continue
    else
        last_login=$(LC_ALL=C "$login_tool" -u "$net_current_user" 2>/dev/null) || continue
    fi
    IFS='|' read -r last_login_ip last_login_time < <(awk -v user="$net_current_user" '
        $1 == user {
            if (index($0, "**Never logged in**")) {
                print "|Never logged in"; exit
            }
            for (i=2; i<=NF; i++) {
                if ($i ~ /^(Mon|Tue|Wed|Thu|Fri|Sat|Sun)$/) {
                    host=(i > 3 ? $(i-1) : "")
                    date=$(i+1) " " $(i+2) " " $(i+3)
                    if ($(i+5) ~ /^[0-9][0-9][0-9][0-9]$/) date=date " " $(i+5)
                    print host "|" date; exit
                }
            }
        }' <<< "$last_login")
    if [ -n "$last_login_time" ]; then break; fi
done
last_login_time=${last_login_time:-N/A}
if [[ "$last_login_ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ || "$last_login_ip" == *:* ]]; then
    last_login_ip_present=1
fi

uptime_seconds=""
if [ "$os_type" = Linux ] && [ -r /proc/uptime ]; then
    read -r uptime_seconds _ < /proc/uptime
else
    boot_seconds=$(read_sysctl kern.boottime | awk '
        /^[0-9]+$/ {print; exit}
        {for (i=1; i<=NF; i++) if ($i == "sec") {gsub(/,/, "", $(i+2)); print $(i+2); exit}}')
    if is_number "$boot_seconds"; then
        uptime_seconds=$(LC_ALL=C awk -v now="$(date +%s)" -v boot="$boot_seconds" '
            BEGIN {if (now >= boot) printf "%.0f", now - boot}')
    fi
fi
if is_number "$uptime_seconds"; then
    sys_uptime=$(LC_ALL=C awk -v seconds="$uptime_seconds" 'BEGIN {
        days=int(seconds / 86400); hours=int(seconds / 3600) % 24; minutes=int(seconds / 60) % 60
        if (days) printf "%dd ", days
        if (hours) printf "%dh ", hours
        printf "%dm", minutes
    }')
else
    sys_uptime=$(awk '/[[:space:]]up[[:space:]]/ {
        sub(/^.*[[:space:]]up[[:space:]]+/, "")
        sub(/,[[:space:]]*[0-9]+[[:space:]]+users?.*$/, ""); print
    }' <<< "$uptime_info")
    sys_uptime=${sys_uptime:-N/A}
fi

# Set current length before graphs get calculated
set_current_len

# Create graphs
cpu_1min_bar_graph=$(bar_graph "$load_avg_1min" "$cpu_cores")
cpu_5min_bar_graph=$(bar_graph "$load_avg_5min" "$cpu_cores")
cpu_15min_bar_graph=$(bar_graph "$load_avg_15min" "$cpu_cores")

mem_bar_graph=$(bar_graph "$mem_used" "$mem_total")

if [ $zfs_present -eq 1 ]; then
    disk_bar_graph=$(bar_graph "$zfs_used" "$zfs_total")
else
    disk_bar_graph=$(bar_graph "$root_used" "$root_total")
fi

# Machine Report
PRINT_HEADER
PRINT_CENTERED_DATA "$report_title"
PRINT_CENTERED_DATA "TR-100 MACHINE REPORT"
PRINT_DIVIDER "top"
PRINT_DATA "OS" "$os_name"
PRINT_DATA "KERNEL" "$os_kernel"
PRINT_DIVIDER
PRINT_DATA "HOSTNAME" "$net_hostname"
PRINT_DATA "MACHINE IP" "$net_machine_ip"
PRINT_DATA "CLIENT  IP" "$net_client_ip"

for dns_num in "${!net_dns_ip[@]}"; do
    PRINT_DATA "DNS  IP $((dns_num + 1))" "${net_dns_ip[dns_num]}"
done

PRINT_DATA "USER" "$net_current_user"
PRINT_DIVIDER
PRINT_DATA "PROCESSOR" "$cpu_model"
PRINT_DATA "CORES" "$cpu_topology"
PRINT_DATA "HYPERVISOR" "$cpu_hypervisor"
PRINT_DATA "CPU FREQ" "$cpu_freq"
PRINT_GRAPH "LOAD  1m" "$cpu_1min_bar_graph"
PRINT_GRAPH "LOAD  5m" "$cpu_5min_bar_graph"
PRINT_GRAPH "LOAD 15m" "$cpu_15min_bar_graph"

if [ $zfs_present -eq 1 ]; then
    PRINT_DIVIDER
    PRINT_DATA "VOLUME" "$disk_usage"
    PRINT_GRAPH "DISK USAGE" "$disk_bar_graph"
    PRINT_DATA "ZFS HEALTH" "$zfs_health"
else
    PRINT_DIVIDER
    PRINT_DATA "VOLUME" "$disk_usage"
    PRINT_GRAPH "DISK USAGE" "$disk_bar_graph"
fi

PRINT_DIVIDER
PRINT_DATA "MEMORY" "$mem_usage"
PRINT_GRAPH "USAGE" "${mem_bar_graph}"
PRINT_DIVIDER
PRINT_DATA "LAST LOGIN" "$last_login_time"

if [ $last_login_ip_present -eq 1 ]; then
    PRINT_DATA "" "$last_login_ip"
fi

PRINT_DATA "UPTIME" "$sys_uptime"
PRINT_DIVIDER "bottom"
