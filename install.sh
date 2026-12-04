#!/bin/bash

# mieru-xboard 交互式管理脚本
# 用于配置和管理 mieru 服务端与 Xboard 中间件

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_FILE="${SCRIPT_DIR}/config.json"

# 颜色定义
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

# 打印函数
print_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

print_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

# 显示主菜单
show_menu() {
    clear
    echo -e "${GREEN}========================================${NC}"
    echo -e "${GREEN}   mieru-xboard 服务管理工具${NC}"
    echo -e "${GREEN}========================================${NC}"
    echo ""
    echo -e "${CYAN}服务状态：${NC}"
    echo "  mita:      $(systemctl is-active mita 2>/dev/null || echo '未安装')"
    echo "  xb-mieru:  $(systemctl is-active xb-mieru 2>/dev/null || echo '未安装')"
    echo ""
    echo -e "${CYAN}版本：${NC}"
    echo "  mita:      $(get_mita_version)"
    echo ""
    echo -e "${YELLOW}请选择操作：${NC}"
    echo ""
    echo "  1) 安装服务"
    echo "  2) 启动服务"
    echo "  3) 停止服务"
    echo "  4) 重启服务"
    echo "  5) 查看服务状态"
    echo "  6) 查看实时日志"
    echo "  7) 设置开机自启"
    echo "  8) 取消开机自启"
    echo "  9) 修改配置"
    echo "  10) 卸载服务"
    echo "  11) 显示所有管理命令"
    echo "  12) 按 IP 管理服务器上传限速"
    echo "  13) 检查并更新 mita 和中间件"
    echo "  14) 一键开启 BBR"
    echo "  15) 修改时区和时间自动校准"
    echo ""
    echo "  0) 退出"
    echo ""
    echo -e "${GREEN}========================================${NC}"
}

# 获取用户输入配置
get_user_input() {
    echo ""
    print_info "请输入以下配置信息："
    echo ""

    # Xboard URL
    read -p "Xboard 面板地址 (例如 https://example.com): " XBOARD_URL
    if [[ -z "$XBOARD_URL" ]]; then
        print_error "Xboard 地址不能为空"
        return 1
    fi
    XBOARD_URL="${XBOARD_URL%/}"

    # Token
    read -r -p "节点通讯密钥 (Token): " XBOARD_TOKEN
    if [[ -z "$XBOARD_TOKEN" ]]; then
        print_error "Token 不能为空"
        return 1
    fi

    # Node ID
    read -p "节点 ID: " NODE_ID
    if [[ -z "$NODE_ID" ]]; then
        print_error "节点 ID 不能为空"
        return 1
    fi

    # 拉取间隔
    read -p "配置拉取间隔 (秒, 默认 60): " PULL_INTERVAL
    PULL_INTERVAL=${PULL_INTERVAL:-60}

    # 推送间隔
    read -p "流量推送间隔 (秒, 默认 60): " PUSH_INTERVAL
    PUSH_INTERVAL=${PUSH_INTERVAL:-60}

    echo ""
    print_info "配置信息确认："
    echo "  - Xboard 地址: ${XBOARD_URL}"
    echo "  - 节点 ID: ${NODE_ID}"
    echo "  - 拉取间隔: ${PULL_INTERVAL} 秒"
    echo "  - 推送间隔: ${PUSH_INTERVAL} 秒"
    echo ""

    read -p "确认以上配置? (y/n): " CONFIRM
    if [[ "$CONFIRM" != "y" && "$CONFIRM" != "Y" ]]; then
        print_error "用户取消操作"
        return 1
    fi
    return 0
}

# 生成配置文件
generate_config() {
    local output=${1:-$CONFIG_FILE}
    print_info "生成配置文件..."

    cat > "$output" << EOF || return 1
{
    "xboard_url": "${XBOARD_URL}",
    "token": "${XBOARD_TOKEN}",
    "node_id": ${NODE_ID},
    "mita_uds": "/var/run/mita/mita.sock",
    "pull_interval": ${PULL_INTERVAL},
    "push_interval": ${PUSH_INTERVAL}
}
EOF

    print_success "配置文件已生成: ${CONFIG_FILE}"
}

# 创建 systemd 服务文件
create_systemd_services() {
    print_info "创建 systemd 服务..."

    # mita 服务
    cat > /etc/systemd/system/mita.service << EOF || return 1
[Unit]
Description=mieru Server (mita)
After=network.target

[Service]
Type=simple
ExecStart=${SCRIPT_DIR}/mita run
Environment=MITA_INSECURE_UDS=1
RuntimeDirectory=mita
Restart=on-failure
RestartSec=5s
LimitNOFILE=1048576

[Install]
WantedBy=multi-user.target
EOF

    # 中间件服务
    cat > /etc/systemd/system/xb-mieru.service << EOF || return 1
[Unit]
Description=Xboard-mieru Bridge
After=network.target mita.service
Requires=mita.service

[Service]
Type=simple
ExecStart=${SCRIPT_DIR}/mieru-xboard-bridge -config ${CONFIG_FILE}
Restart=on-failure
RestartSec=5s
LimitNOFILE=1048576

[Install]
WantedBy=multi-user.target
EOF

    systemctl daemon-reload || return 1
    systemctl enable mita xb-mieru || return 1
    print_success "systemd 服务已创建并设置开机自启"
}

# 启动服务
start_services() {
    print_info "启动服务..."
    systemctl start mita || true
    sleep 1
    systemctl start xb-mieru || true
    sleep 1

    if systemctl is-active --quiet mita; then
        print_success "mita 服务已启动"
    else
        print_error "mita 服务启动失败"
    fi

    if systemctl is-active --quiet xb-mieru; then
        print_success "xb-mieru 服务已启动"
    else
        print_error "xb-mieru 服务启动失败"
    fi
}

# 停止服务
stop_services() {
    print_info "停止服务..."
    systemctl stop xb-mieru 2>/dev/null || true
    systemctl stop mita 2>/dev/null || true
    print_success "服务已停止"
}

# 重启服务
restart_services() {
    print_info "重启服务..."
    systemctl restart mita || true
    sleep 2
    systemctl restart xb-mieru || true
    sleep 2

    if systemctl is-active --quiet mita && systemctl is-active --quiet xb-mieru; then
        print_success "服务重启成功"
    else
        print_error "服务重启失败"
    fi
}

# 查看服务状态
show_service_status() {
    echo ""
    echo -e "${CYAN}=== mita 服务状态 ===${NC}"
    systemctl status mita --no-pager -l
    echo ""
    echo -e "${CYAN}=== xb-mieru 服务状态 ===${NC}"
    systemctl status xb-mieru --no-pager -l
}

# 查看实时日志
view_logs() {
    echo ""
    echo -e "${YELLOW}选择要查看的日志：${NC}"
    echo "  1) mita 日志"
    echo "  2) xb-mieru 日志"
    echo "  3) 同时查看两个日志"
    echo "  0) 返回"
    echo ""
    read -p "请选择: " LOG_CHOICE

    case $LOG_CHOICE in
        1)
            journalctl -u mita -f
            ;;
        2)
            journalctl -u xb-mieru -f
            ;;
        3)
            journalctl -u mita -u xb-mieru -f
            ;;
        0)
            return
            ;;
        *)
            print_error "无效选择"
            ;;
    esac
}

# 设置开机自启
enable_autostart() {
    print_info "设置开机自启..."
    systemctl enable mita
    systemctl enable xb-mieru
    print_success "已设置开机自启"
}

# 取消开机自启
disable_autostart() {
    print_info "取消开机自启..."
    systemctl disable mita
    systemctl disable xb-mieru
    print_success "已取消开机自启"
}

# 修改配置
modify_config() {
    if [[ ! -f "${CONFIG_FILE}" ]]; then
        print_error "配置文件不存在，请先安装服务"
        return 1
    fi

    echo ""
    print_info "当前配置："
    cat "${CONFIG_FILE}"
    echo ""

    if ! get_user_input; then
        return 1
    fi

    generate_config

    print_info "重启服务以应用新配置..."
    restart_services
}

# 卸载服务
uninstall_services() {
    print_warning "即将卸载服务并删除配置文件"
    read -p "确认卸载? (y/n): " CONFIRM

    if [[ "$CONFIRM" != "y" && "$CONFIRM" != "Y" ]]; then
        print_info "取消卸载"
        return
    fi

    print_info "卸载服务..."
    systemctl stop xb-mieru 2>/dev/null || true
    systemctl stop mita 2>/dev/null || true
    systemctl disable xb-mieru 2>/dev/null || true
    systemctl disable mita 2>/dev/null || true

    rm -f /etc/systemd/system/mita.service
    rm -f /etc/systemd/system/xb-mieru.service
    rm -f "${CONFIG_FILE}"

    systemctl daemon-reload
    print_success "卸载完成"
}

# 显示所有管理命令
show_all_commands() {
    echo ""
    echo -e "${GREEN}========================================${NC}"
    echo -e "${GREEN}   所有管理命令列表${NC}"
    echo -e "${GREEN}========================================${NC}"
    echo ""
    echo -e "${CYAN}【服务管理】${NC}"
    echo ""
    echo "  启动服务:"
    echo "    systemctl start mita"
    echo "    systemctl start xb-mieru"
    echo ""
    echo "  停止服务:"
    echo "    systemctl stop mita"
    echo "    systemctl stop xb-mieru"
    echo ""
    echo "  重启服务:"
    echo "    systemctl restart mita"
    echo "    systemctl restart xb-mieru"
    echo ""
    echo "  查看服务状态:"
    echo "    systemctl status mita"
    echo "    systemctl status xb-mieru"
    echo ""
    echo -e "${CYAN}【开机自启】${NC}"
    echo ""
    echo "  设置开机自启:"
    echo "    systemctl enable mita"
    echo "    systemctl enable xb-mieru"
    echo ""
    echo "  取消开机自启:"
    echo "    systemctl disable mita"
    echo "    systemctl disable xb-mieru"
    echo ""
    echo "  查看是否已设置开机自启:"
    echo "    systemctl is-enabled mita"
    echo "    systemctl is-enabled xb-mieru"
    echo ""
    echo -e "${CYAN}【日志查看】${NC}"
    echo ""
    echo "  查看实时日志:"
    echo "    journalctl -u mita -f"
    echo "    journalctl -u xb-mieru -f"
    echo ""
    echo "  查看最近100行日志:"
    echo "    journalctl -u mita -n 100"
    echo "    journalctl -u xb-mieru -n 100"
    echo ""
    echo "  查看今天的日志:"
    echo "    journalctl -u mita --since today"
    echo "    journalctl -u xb-mieru --since today"
    echo ""
    echo -e "${CYAN}【手动运行】${NC}"
    echo ""
    echo "  手动运行 mita (调试模式):"
    echo "    cd ${SCRIPT_DIR}"
    echo "    MITA_INSECURE_UDS=1 ./mita run"
    echo ""
    echo "  手动运行中间件 (调试模式):"
    echo "    cd ${SCRIPT_DIR}"
    echo "    ./mieru-xboard-bridge -config config.json"
    echo ""
    echo -e "${CYAN}【mita 管理命令】${NC}"
    echo ""
    echo "  查看 mita 配置:"
    echo "    ${SCRIPT_DIR}/mita describe config"
    echo ""
    echo "  查看 mita 用户:"
    echo "    ${SCRIPT_DIR}/mita get users"
    echo ""
    echo "  查看 mita 连接:"
    echo "    ${SCRIPT_DIR}/mita get connections"
    echo ""
    echo "  查看 mita 指标:"
    echo "    ${SCRIPT_DIR}/mita get metrics"
    echo ""
    echo "  热重载 mita 配置:"
    echo "    ${SCRIPT_DIR}/mita reload"
    echo ""
    echo -e "${CYAN}【配置文件】${NC}"
    echo ""
    echo "  配置文件位置:"
    echo "    ${CONFIG_FILE}"
    echo ""
    echo "  查看配置文件:"
    echo "    cat ${CONFIG_FILE}"
    echo ""
    echo "  mita 配置目录:"
    echo "    /etc/mita/"
    echo ""
    echo -e "${GREEN}========================================${NC}"
}

# nftables 只发现目的地址，不负责丢包；限速由 tc HTB 完成
write_htb_worker() {
    cat <<'PYTHON'
import ipaddress
import json
import os
import signal
import socket
import subprocess
import sys
import time
from pathlib import Path

ROOT = "7b10:"
TABLE = "xb_mieru_htb"
STATE = Path(os.environ.get("RUNTIME_DIRECTORY", "/run/xb-mieru-htb")) / "interfaces.json"
rate = int(sys.argv[1])
owned = {}
classes = {}
reported = {}
stopping = False


def run(*args, data=None):
    result = subprocess.run(args, input=data, text=True, capture_output=True, timeout=5)
    if result.returncode:
        raise RuntimeError(result.stderr.strip() or " ".join(args) + " 执行失败")
    return result.stdout


def tc(*args):
    return run("tc", *args)


def roots():
    result = {}
    for qdisc in json.loads(tc("-j", "qdisc", "show")):
        result.setdefault(qdisc["dev"], []).append(qdisc)
    return result


def is_owned(qdiscs):
    return any(q.get("root") and q["kind"] == "htb" and q["handle"] == ROOT for q in qdiscs)


def save_state():
    temp = STATE.with_suffix(".tmp")
    temp.write_text(json.dumps(owned))
    temp.replace(STATE)


def cleanup():
    if STATE.exists():
        owned.update(json.loads(STATE.read_text()))
    links = dict(socket.if_nameindex())
    qdiscs = roots()
    for dev, index in list(owned.items()):
        if links.get(index) == dev and is_owned(qdiscs.get(dev, [])):
            tc("qdisc", "del", "dev", dev, "root", "handle", ROOT)
        del owned[dev]
        save_state()
    run("nft", "-f", "-", data=f"add table inet {TABLE}\ndelete table inet {TABLE}\n")


def add_class(dev, minor):
    classid = f"{ROOT}{minor:x}"
    burst = max(65536, rate * 1250)
    limit = min(4194304, max(131072, rate * 12500))
    tc("class", "add", "dev", dev, "parent", ROOT, "classid", classid, "htb",
       "rate", f"{rate}mbit", "ceil", f"{rate}mbit", "burst", str(burst),
       "cburst", str(burst), "quantum", "1514")
    try:
        tc("qdisc", "add", "dev", dev, "parent", classid, "bfifo", "limit", str(limit))
    except (RuntimeError, subprocess.TimeoutExpired):
        tc("class", "del", "dev", dev, "classid", classid)
        raise
    return classid


def filter_args(dev, address, minor):
    proto = "ip" if address.version == 4 else "ipv6"
    priority = "10" if address.version == 4 else "11"
    return ("dev", dev, "parent", ROOT, "protocol", proto, "pref", priority,
            "handle", str(minor), "flower")


def reconcile():
    sets = json.loads(run("nft", "-j", "list", "table", "inet", TABLE))["nftables"]
    targets = {}
    for entry in sets:
        item = entry.get("set", {})
        for element in item.get("elem", []):
            dev, addr = element["elem"]["val"]["concat"]
            targets.setdefault(dev, set()).add(ipaddress.ip_address(addr))
    links = {name: index for index, name in socket.if_nameindex()}
    qdiscs = roots()
    for dev in list(owned):
        if owned[dev] != links.get(dev) or not is_owned(qdiscs.get(dev, [])):
            del owned[dev]
            classes.pop(dev, None)
            save_state()
    for dev in set(targets) | set(owned):
        if stopping:
            break
        if dev not in links:
            continue
        try:
            if dev not in owned:
                # 不覆盖已有自定义根队列或多队列下的自定义子队列
                if any(q["handle"] != "0:" and q["kind"] not in ("ingress", "clsact")
                       for q in qdiscs.get(dev, [])):
                    raise RuntimeError("已有自定义队列，跳过该接口")
                tc("qdisc", "add", "dev", dev, "root", "handle", ROOT, "htb", "default", "0")
                owned[dev] = links[dev]
                save_state()
                classes[dev] = {}
                try:
                    # 尚未发现的 IP 共用临时队列，非 IP 报文不受限
                    add_class(dev, 1)
                    for proto, priority in (("ip", "20"), ("ipv6", "21")):
                        tc("filter", "add", "dev", dev, "parent", ROOT, "protocol", proto,
                           "pref", priority, "flower", "skip_hw", "classid", ROOT + "1")
                except (RuntimeError, subprocess.TimeoutExpired):
                    tc("qdisc", "del", "dev", dev, "root", "handle", ROOT)
                    del owned[dev]
                    del classes[dev]
                    save_state()
                    raise
            active = classes[dev]
            desired = targets.get(dev, set())
            for address in active.keys() - desired:
                minor = active[address]
                tc("filter", "del", *filter_args(dev, address, minor))
                tc("class", "del", "dev", dev, "classid", f"{ROOT}{minor:x}")
                del active[address]
            used = set(active.values())
            free = (minor for minor in range(2, 65535) if minor not in used)
            for address in desired - active.keys():
                if stopping:
                    break
                minor = next(free)
                classid = add_class(dev, minor)
                try:
                    tc("filter", "add", *filter_args(dev, address, minor), "skip_hw",
                       "dst_ip", str(address), "classid", classid)
                except (RuntimeError, subprocess.TimeoutExpired):
                    tc("class", "del", "dev", dev, "classid", classid)
                    raise
                active[address] = minor
            reported.pop(dev, None)
        except (RuntimeError, subprocess.TimeoutExpired) as error:
            message = str(error)
            if reported.get(dev) != message:
                print(f"{dev}: {message}", file=sys.stderr, flush=True)
                reported[dev] = message


def request_stop(*_):
    global stopping
    stopping = True


if len(sys.argv) > 2 and sys.argv[2] == "cleanup":
    cleanup()
    sys.exit(0)

signal.signal(signal.SIGTERM, request_stop)
signal.signal(signal.SIGINT, request_stop)
try:
    # 启动前检查内核队列和过滤器支持，避免服务启动成功但无法整形
    probe = f"xbhtb{os.getpid()}"
    run("ip", "link", "add", probe, "type", "dummy")
    try:
        tc("qdisc", "add", "dev", probe, "root", "handle", ROOT, "htb", "default", "1")
        add_class(probe, 1)
        for address in map(ipaddress.ip_address, ("192.0.2.1", "2001:db8::1")):
            tc("filter", "add", *filter_args(probe, address, 2), "skip_hw",
               "dst_ip", str(address), "classid", ROOT + "1")
    finally:
        run("ip", "link", "del", probe)
    run("nft", "-f", "-", data=f"""
add table inet {TABLE}
delete table inet {TABLE}
table inet {TABLE} {{
    set seen4 {{ type ifname . ipv4_addr; flags dynamic,timeout; timeout 2m; size 8192; }}
    set seen6 {{ type ifname . ipv6_addr; flags dynamic,timeout; timeout 2m; size 8192; }}
    chain upload {{
        type filter hook postrouting priority 110; policy accept;
        oifname != "lo" update @seen4 {{ oifname . ip daddr }}
        oifname != "lo" update @seen6 {{ oifname . ip6 daddr }}
    }}
}}
""")
    if os.environ.get("NOTIFY_SOCKET"):
        run("systemd-notify", "--ready")
    while not stopping:
        reconcile()
        time.sleep(1)
finally:
    cleanup()
PYTHON
}

stop_legacy_upload_limit() {
    if [[ -f /etc/systemd/system/xb-mieru-upload-limit.service ]]; then
        systemctl disable --now xb-mieru-upload-limit.service || return 1
    fi
    printf '%s\n' 'add table inet xb_mieru_upload' 'delete table inet xb_mieru_upload' | nft -f -
}

# 列出 $@ 中不存在的命令，以空格分隔
missing_tools() {
    local tool list=""
    for tool in "$@"; do
        command -v "$tool" >/dev/null || list="${list:+${list} }${tool}"
    done
    echo "${list}"
}

# 检查上传限速依赖，结果写入全局变量 LIMIT_PM（包管理器）和 LIMIT_PKGS（待安装的软件包）
# 依赖齐全时两者为空；无法自动安装时输出提示并返回 1
resolve_limit_deps() {
    local route_pkg="" missing
    LIMIT_PM=""
    LIMIT_PKGS=()
    missing=$(missing_tools tc ip nft python3)
    [[ -n "${missing}" ]] || return 0
    if ! command -v systemd-notify >/dev/null; then
        print_error "系统缺少 systemd，无法自动安装上传限速依赖"
        return 1
    fi
    if command -v apt-get >/dev/null; then
        LIMIT_PM="apt-get"
        route_pkg="iproute2"
    elif command -v dnf >/dev/null; then
        LIMIT_PM="dnf"
        route_pkg="iproute"
    elif command -v yum >/dev/null; then
        LIMIT_PM="yum"
        route_pkg="iproute"
    else
        print_error "缺少 ${missing}，且无法识别包管理器，请手动安装 iproute2（红帽系为 iproute）、nftables 和 python3"
        return 1
    fi
    [[ -z "$(missing_tools tc ip)" ]] || LIMIT_PKGS+=("${route_pkg}")
    [[ -z "$(missing_tools nft)" ]] || LIMIT_PKGS+=("nftables")
    [[ -z "$(missing_tools python3)" ]] || LIMIT_PKGS+=("python3")
}

# 用系统包管理器安装上传限速依赖
install_limit_deps() {
    print_info "正在安装依赖: ${LIMIT_PKGS[*]}"
    case "${LIMIT_PM}" in
        apt-get)
            export DEBIAN_FRONTEND=noninteractive
            apt-get install -y "${LIMIT_PKGS[@]}" && return 0
            # 本地软件源索引缺失时安装会失败，更新索引后重试一次
            apt-get update && apt-get install -y "${LIMIT_PKGS[@]}"
            ;;
        dnf|yum)
            "${LIMIT_PM}" install -y "${LIMIT_PKGS[@]}"
            ;;
    esac
}

configure_upload_limit() {
    local rate confirm worker
    resolve_limit_deps || return 1
    read -r -p "每网卡、每个目的 IP 的上传限速 (整数 Mbit/s，1–10000): " rate || return 1
    if [[ ! $rate =~ ^[1-9][0-9]{0,4}$ ]] || (( rate > 10000 )); then
        print_error "请输入 1–10000 之间的整数"
        return 1
    fi
    print_warning "IPv4/IPv6 出站流量（含 SSH 和转发）会按目的 IP 排队；已有自定义队列的接口会跳过。"
    if (( ${#LIMIT_PKGS[@]} > 0 )); then
        print_info "缺少依赖，确认后将自动安装: ${LIMIT_PKGS[*]}"
    fi
    read -r -p "确认应用 ${rate} Mbit/s 并设置开机恢复？(y/N): " confirm || return 1
    [[ $confirm == [yY] ]] || return 0

    if (( ${#LIMIT_PKGS[@]} > 0 )) && ! install_limit_deps; then
        print_error "依赖安装失败，上传限速未启用"
        return 1
    fi
    worker=$(mktemp /etc/.xb-mieru-htb.XXXXXX) || return 1
    if ! write_htb_worker > "$worker" || ! mv -f -- "$worker" /etc/xb-mieru-htb.py; then
        rm -f -- "$worker"
        return 1
    fi
    if ! cat > /etc/systemd/system/xb-mieru-htb.service << EOF
[Unit]
Description=Xboard-mieru per-IP HTB upload shaping
After=nftables.service firewalld.service network.target

[Service]
Type=notify
NotifyAccess=all
RuntimeDirectory=xb-mieru-htb
ExecStart=python3 /etc/xb-mieru-htb.py ${rate}
ExecStopPost=python3 /etc/xb-mieru-htb.py ${rate} cleanup
Restart=on-failure
RestartSec=5s

[Install]
WantedBy=multi-user.target
EOF
    then
        return 1
    fi
    if ! systemctl daemon-reload || ! systemctl restart xb-mieru-htb.service; then
        print_error "HTB 启动失败，请查看 journalctl -u xb-mieru-htb.service"
        return 1
    fi
    if ! stop_legacy_upload_limit; then
        print_error "旧 nftables 丢包规则未能清除，已停止本次 HTB 切换"
        systemctl stop xb-mieru-htb.service || true
        return 1
    fi
    if ! systemctl enable xb-mieru-htb.service; then
        print_error "HTB 已启动，但未能设置开机恢复"
        return 1
    fi
    print_success "HTB 已启动：每网卡、每个 IPv4/IPv6 目的 IP ${rate} Mbit/s，开机自动恢复"
}

upload_limit_menu() {
    local choice
    if (( EUID != 0 )); then
        print_error "请使用 root 或 sudo 管理系统限速"
        return 1
    fi
    echo "  1) 设置或修改 HTB 上传限速"
    echo "  2) 查看限速状态及队列统计"
    echo "  3) 关闭上传限速"
    echo "  0) 返回"
    read -r -p "请选择: " choice || return 1
    case $choice in
        1) configure_upload_limit ;;
        2)
            systemctl status xb-mieru-htb.service --no-pager -l || true
            if command -v tc >/dev/null; then tc -s qdisc show; fi
            ;;
        3)
            if [[ -f /etc/systemd/system/xb-mieru-htb.service ]]; then
                systemctl disable --now xb-mieru-htb.service || return 1
            fi
            if command -v nft >/dev/null || [[ -f /etc/systemd/system/xb-mieru-upload-limit.service ]]; then
                stop_legacy_upload_limit || return 1
            fi
            print_success "已关闭上传限速及开机恢复"
            ;;
        0) return 0 ;;
        *) print_error "无效选择" ;;
    esac
}

# mieru 服务端程序（mita）的版本显示与更新，来源为 GitHub 官方发布
MITA_REPO="enfein/mieru"
BRIDGE_REPO="lazytew02/xb_node"

get_mita_version() {
    if [[ ! -x "${SCRIPT_DIR}/mita" ]]; then
        echo "未安装"
    else
        "${SCRIPT_DIR}/mita" version 2>/dev/null || echo "未知"
    fi
}

# 下载 $1 到标准输出，$2 为总超时秒数
fetch_url() {
    if command -v curl >/dev/null; then
        curl -fsSL --connect-timeout 10 -m "$2" "$1"
    else
        wget -q -O - --timeout=20 "$1"
    fi
}

release_arch() {
    local missing
    if (( EUID != 0 )); then
        print_error "请使用 root 或 sudo 安装或更新服务" >&2
        return 1
    fi
    if [[ "$(uname -s)" != Linux ]]; then
        print_error "安装和更新仅支持 Linux/systemd" >&2
        return 1
    fi
    missing=$(missing_tools systemctl python3 tar sha256sum mktemp cp mv chmod mkdir rm flock)
    if [[ -n "$missing" ]]; then
        print_error "缺少依赖: ${missing}，请手动安装" >&2
        return 1
    fi
    if ! command -v curl >/dev/null && ! command -v wget >/dev/null; then
        print_error "缺少 curl 或 wget，请手动安装其中一个" >&2
        return 1
    fi
    case "$(uname -m)" in
        x86_64|amd64) echo amd64 ;;
        aarch64|arm64) echo arm64 ;;
        *) print_error "不支持的 CPU 架构: $(uname -m)" >&2; return 1 ;;
    esac
}

# 锁定脚本目录，防止两次安装或更新交叉替换文件。不创建锁文件。
lock_release_operation() {
    if ! { exec {release_lock_fd}<"$SCRIPT_DIR" && flock -n "$release_lock_fd"; }; then
        print_error "无法锁定安装目录，请检查目录权限或等待另一次安装/更新结束"
        return 1
    fi
}

latest_release_assets() {
    local repo=$1 arch=$2 json=$3
    if ! fetch_url "https://api.github.com/repos/${repo}/releases/latest" 30 > "$json" \
        || ! online_release_assets "$json" "$repo" "$arch"; then
        print_error "查询 ${repo} 正式发布失败，请检查发布资产、GitHub 网络访问或 API 限额" >&2
        return 1
    fi
}

online_release_assets() {
    python3 - "$@" <<'PYTHON'
import json
import re
import sys
from urllib.parse import urlparse

path, repo, arch = sys.argv[1:]
try:
    with open(path) as source:
        release = json.load(source)
    tag = release["tag_name"]
    if not isinstance(tag, str) or not re.fullmatch(r"[A-Za-z0-9_.-]+", tag):
        raise ValueError("发布 tag 无效")
    if release.get("draft") or release.get("prerelease"):
        raise ValueError("不是正式发布")
    assets = release["assets"]
    if repo == "enfein/mieru":
        if not re.fullmatch(r"v?\d+\.\d+\.\d+", tag):
            raise ValueError("mita 版本格式无效")
        name = f"mita_{tag.lstrip('v')}_linux_{arch}.tar.gz"
        names = [name, name + ".sha256.txt"]
    else:
        candidates = [f"mieru-xboard-bridge_linux_{arch}",
                      f"mieru-xboard-bridge-linux-{arch}",
                      f"mieru-xboard-bridge_{arch}",
                      f"mieru-xboard-bridge-{arch}", "mieru-xboard-bridge"]
        names = [next((name for name in candidates
                       if any(a.get("name") == name for a in assets)), "")]
    print(tag)
    for name in names:
        matches = [a for a in assets if a.get("name") == name]
        if not name or len(matches) != 1:
            raise ValueError(f"缺少或重复的发布文件: {name}")
        asset = matches[0]
        url = asset["browser_download_url"]
        parsed = urlparse(url)
        if (parsed.scheme != "https" or parsed.netloc != "github.com"
                or not parsed.path.startswith(f"/{repo}/releases/download/{tag}/")
                or parsed.path.rsplit("/", 1)[-1] != name
                or parsed.query or parsed.fragment):
            raise ValueError("发布文件下载地址无效")
        print(url)
        if repo != "enfein/mieru":
            digest = asset.get("digest")
            if digest and not re.fullmatch(r"sha256:[0-9a-fA-F]{64}", digest):
                raise ValueError("发布文件 digest 格式无效")
            print(digest or "-")
except (OSError, ValueError, KeyError, TypeError, StopIteration) as error:
    print(f"解析 GitHub 发布失败: {error}", file=sys.stderr)
    sys.exit(1)
PYTHON
}

online_verify_elf() {
    python3 - "$1" "$2" <<'PYTHON'
import sys

try:
    with open(sys.argv[1], "rb") as source:
        header = source.read(64)
    machine = {"amd64": 62, "arm64": 183}[sys.argv[2]]
    if (len(header) < 64 or header[:4] != b"\x7fELF" or header[4] != 2
            or header[5] != 1 or int.from_bytes(header[18:20], "little") != machine):
        raise ValueError("不是当前架构的 64 位小端 ELF 程序")
except (OSError, ValueError) as error:
    print(f"ELF 架构校验失败 ({sys.argv[1]}): {error}", file=sys.stderr)
    sys.exit(1)
PYTHON
}

online_require_fresh_services() {
    local service state
    for service in mita xb-mieru; do
        state=$(systemctl show "${service}.service" --property=LoadState --value) || {
            print_error "无法查询 systemd 服务状态"
            return 1
        }
        if [[ "$state" != "not-found" ]] || systemctl is-active --quiet "$service"; then
            print_error "${service} 服务已安装或正在运行，拒绝重装；请使用菜单 13 检查更新"
            return 1
        fi
    done
}

# 下载到调用方的同文件系统暂存目录，校验通过后才允许替换程序。
download_mita() {
    local tmp=$1 arch=$2 tag=$3 url=$4 checksum_url=$5 expected member version
    print_info "下载并校验 mita ${tag} (${arch})..."
    if ! fetch_url "$url" 600 > "$tmp/mita.tar.gz" \
        || ! fetch_url "$checksum_url" 60 > "$tmp/mita.sha256.txt"; then
        print_error "mita 下载失败，未替换程序"
        return 1
    fi
    expected=$(python3 - "$tmp/mita.sha256.txt" "${url##*/}" <<'PYTHON'
import re
import sys
try:
    text = open(sys.argv[1]).read().strip()
    match = re.fullmatch(r"([0-9a-fA-F]{64})(?:[ \t]+\*?([^\r\n]+))?", text)
    if not match or (match[2] and match[2] not in (sys.argv[2], "./" + sys.argv[2])):
        raise ValueError("官方 checksum 格式或文件名不符")
    print(match[1])
except (OSError, ValueError) as error:
    print(error, file=sys.stderr)
    sys.exit(1)
PYTHON
    ) || return 1
    if ! printf '%s  %s\n' "$expected" "$tmp/mita.tar.gz" | sha256sum -c -; then
        print_error "mita 官方 SHA256 校验失败，未替换程序"
        return 1
    fi
    member=$(python3 - "$tmp/mita.tar.gz" <<'PYTHON'
import sys
import tarfile
try:
    with tarfile.open(sys.argv[1], "r:gz") as archive:
        matches = [m for m in archive.getmembers() if m.name.split("/")[-1] == "mita"]
        if len(matches) != 1 or not matches[0].isfile() or matches[0].name.startswith("/") or ".." in matches[0].name.split("/"):
            raise ValueError("发布包必须包含唯一的普通 mita 文件")
        print(matches[0].name)
except (OSError, ValueError, tarfile.TarError) as error:
    print(f"发布包无效: {error}", file=sys.stderr)
    sys.exit(1)
PYTHON
    ) || return 1
    if ! tar -xOzf "$tmp/mita.tar.gz" -- "$member" > "$tmp/mita" \
        || ! online_verify_elf "$tmp/mita" "$arch" \
        || ! chmod 755 "$tmp/mita"; then
        print_error "mita 解包或架构校验失败，未替换程序"
        return 1
    fi
    version=$("$tmp/mita" version) || { print_error "mita 无法运行"; return 1; }
    if [[ "$version" != "${tag#v}" ]]; then
        print_error "mita 版本不符: ${version}，未替换程序"
        return 1
    fi
}

download_bridge() {
    local tmp=$1 arch=$2 tag=$3 url=$4 digest=$5
    local file="$tmp/mieru-xboard-bridge"
    print_info "下载并校验中间件 ${tag} (${arch})..."
    if ! fetch_url "$url" 600 > "$file"; then
        print_error "中间件下载失败，未替换程序"
        return 1
    fi
    if [[ "$digest" == "-" ]]; then
        print_warning "中间件发布未提供 SHA256 digest，无法校验发布摘要"
    elif ! printf '%s  %s\n' "${digest#sha256:}" "$file" | sha256sum -c -; then
        print_error "中间件 SHA256 digest 校验失败，未替换程序"
        return 1
    fi
    if ! online_verify_elf "$file" "$arch" || ! chmod 755 "$file"; then
        print_error "中间件架构或权限校验失败，未替换程序"
        return 1
    fi
}

backup_binary() {
    local file=$1 backup
    backup=$(mktemp "${file}.bak.XXXXXX") || return 1
    if ! cp -p -- "$file" "$backup"; then
        rm -f -- "$backup"
        return 1
    fi
    printf '%s\n' "$backup"
}

# install_services 的 EXIT trap 调用此函数，撤销本次已生效的安装步骤。
rollback_install() {
    local file failed=0
    if (( units_changed )); then
        systemctl stop xb-mieru mita || failed=1
        systemctl disable mita xb-mieru || failed=1
        rm -f -- /etc/systemd/system/mita.service /etc/systemd/system/xb-mieru.service || failed=1
        systemctl daemon-reload || failed=1
    fi
    if (( config_changed )); then
        if [[ -e "$tmp/config.old" ]]; then
            if ! mv -fT -- "$tmp/config.old" "$CONFIG_FILE"; then
                print_error "无法恢复配置，备份保存在 ${tmp}/config.old"
                keep_tmp=1
                failed=1
            fi
        else
            rm -f -- "$CONFIG_FILE" || failed=1
        fi
    fi
    for file in "${replaced[@]}"; do
        [[ ! -e "$tmp/$file" ]] || continue
        if [[ -n "${backups[$file]:-}" ]]; then
            if ! mv -fT -- "${backups[$file]}" "${SCRIPT_DIR}/${file}"; then
                print_error "无法恢复 ${file}，备份保存在 ${backups[$file]}"
                failed=1
            fi
        else
            rm -f -- "${SCRIPT_DIR}/${file}" || failed=1
        fi
    done
    if (( failed )); then
        print_error "安装回滚不完整，请检查程序、配置和 systemd 服务状态"
    elif (( ${#replaced[@]} )); then
        print_info "已撤销本次安装"
    fi
}

install_services() (
    local arch tmp confirm file backup metadata config_changed=0 units_changed=0 keep_tmp=0
    local -a mita_release bridge_release replaced=()
    local -A backups=()
    arch=$(release_arch) || return 1
    lock_release_operation || return 1
    online_require_fresh_services || return 1
    for file in mita mieru-xboard-bridge; do
        if [[ -e "${SCRIPT_DIR}/${file}" || -L "${SCRIPT_DIR}/${file}" ]]; then
            if [[ ! -f "${SCRIPT_DIR}/${file}" || -L "${SCRIPT_DIR}/${file}" ]]; then
                print_error "${file} 不是普通文件，拒绝覆盖"
                return 1
            fi
            read -r -p "已存在 ${file}，确认备份后覆盖？(y/N): " confirm || return 1
            [[ "$confirm" == [yY] ]] || { print_info "已取消安装"; return 0; }
        fi
    done
    get_user_input || return 1
    # 先验证配置，再联网，避免无效 JSON 在安装后才暴露。
    python3 - "$XBOARD_URL" "$NODE_ID" "$PULL_INTERVAL" "$PUSH_INTERVAL" <<'PYTHON' || return 1
import sys
from urllib.parse import urlparse
url = urlparse(sys.argv[1])
if url.scheme not in ("http", "https") or not url.netloc or any(
        not value.isascii() or not value.isdecimal() or int(value) <= 0
        for value in sys.argv[2:]):
    sys.exit("配置无效：地址必须为 HTTP(S)，节点 ID 和间隔必须为正整数")
PYTHON
    NODE_ID=$(python3 -c 'import sys; print(int(sys.argv[1]))' "$NODE_ID") || return 1
    PULL_INTERVAL=$(python3 -c 'import sys; print(int(sys.argv[1]))' "$PULL_INTERVAL") || return 1
    PUSH_INTERVAL=$(python3 -c 'import sys; print(int(sys.argv[1]))' "$PUSH_INTERVAL") || return 1
    tmp=$(mktemp -d "${SCRIPT_DIR}/.online-install.XXXXXX") || return 1
    trap 'if (( $? != 0 )); then rollback_install; fi; if (( ! keep_tmp )); then rm -rf -- "$tmp"; fi' EXIT
    trap 'exit 1' HUP INT TERM
    print_info "正在查询 GitHub 最新正式发布..."
    metadata=$(latest_release_assets "$MITA_REPO" "$arch" "$tmp/mita-release.json") || return 1
    mapfile -t mita_release <<< "$metadata"
    metadata=$(latest_release_assets "$BRIDGE_REPO" "$arch" "$tmp/bridge-release.json") || return 1
    mapfile -t bridge_release <<< "$metadata"
    download_mita "$tmp" "$arch" "${mita_release[@]}" || return 1
    download_bridge "$tmp" "$arch" "${bridge_release[@]}" || return 1
    online_require_fresh_services || return 1
    for file in mita mieru-xboard-bridge; do
        if [[ -e "${SCRIPT_DIR}/${file}" || -L "${SCRIPT_DIR}/${file}" ]]; then
            if [[ ! -f "${SCRIPT_DIR}/${file}" || -L "${SCRIPT_DIR}/${file}" ]]; then
                print_error "${file} 不是普通文件，拒绝覆盖"
                return 1
            fi
            backup=$(backup_binary "${SCRIPT_DIR}/${file}") || { print_error "备份 ${file} 失败"; return 1; }
            backups[$file]=$backup
            print_info "旧程序已备份: ${backup}"
        fi
    done
    XBOARD_URL=$(python3 -c 'import json,sys; print(json.dumps(sys.argv[1], ensure_ascii=False)[1:-1])' "$XBOARD_URL") || return 1
    XBOARD_TOKEN=$(python3 -c 'import json,sys; print(json.dumps(sys.argv[1], ensure_ascii=False)[1:-1])' "$XBOARD_TOKEN") || return 1
    if [[ -e "$CONFIG_FILE" || -L "$CONFIG_FILE" ]]; then
        if [[ ! -f "$CONFIG_FILE" || -L "$CONFIG_FILE" ]] || ! cp -p -- "$CONFIG_FILE" "$tmp/config.old"; then
            print_error "配置文件不是普通文件或无法备份，安装已取消"
            return 1
        fi
    fi
    (umask 077; generate_config "$tmp/config.new") || { print_error "生成配置失败"; return 1; }
    mkdir -p /var/run/mita /etc/mita /var/lib/mita || return 1
    for file in mita mieru-xboard-bridge; do
        replaced+=("$file")
        mv -fT -- "$tmp/$file" "${SCRIPT_DIR}/${file}" || { print_error "替换 ${file} 失败"; return 1; }
    done
    config_changed=1
    mv -fT -- "$tmp/config.new" "$CONFIG_FILE" || { print_error "替换配置失败"; return 1; }
    units_changed=1
    create_systemd_services || { print_error "创建 systemd 服务失败"; return 1; }
    if ! systemctl start mita || ! systemctl start xb-mieru \
        || ! systemctl is-active --quiet mita || ! systemctl is-active --quiet xb-mieru; then
        print_error "服务启动失败，请检查 journalctl -u mita -u xb-mieru"
        return 1
    fi
    print_success "安装完成：mita ${mita_release[0]#v}，中间件 ${bridge_release[0]}，目录 ${SCRIPT_DIR}"
)

# 判断 $1 是否比 $2 新，例如 3.41.0 比 3.40.0 新
version_newer() {
    [[ -n "$1" && "$1" != "$2" && "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -n 1)" == "$1" ]]
}

check_service_binary() {
    local service=$1 file=$2 state exec_start
    state=$(systemctl show "${service}.service" --property=LoadState --value) || state=""
    [[ "$state" == not-found ]] && return 0
    if [[ "$state" != loaded ]] \
        || ! exec_start=$(systemctl show "${service}.service" --property=ExecStart --value) \
        || [[ "$exec_start" != "{ path=${file} ; "* || "$exec_start" == *'} ; {'* ]]; then
        print_error "无法确认 ${service} 的 ExecStart 指向 ${file}，拒绝替换或重启"
        return 1
    fi
}

service_activity() {
    local state
    state=$(systemctl show "$1.service" --property=ActiveState --value) || state=""
    case "$state" in
        active) echo active ;;
        inactive|failed) echo stopped ;;
        *) print_error "无法确认 $1 的运行状态，请待服务状态稳定后再更新" >&2; return 1 ;;
    esac
}

restart_checked() {
    systemctl "$1" "$2" || return 1
    # Type=simple 的启动命令可能在程序退出前就返回成功。
    sleep 2
    systemctl is-active --quiet "$2"
}

recover_bridge() {
    if systemctl is-active --quiet xb-mieru; then
        restart_checked restart xb-mieru
    else
        restart_checked start xb-mieru
    fi
}

rollback_update() {
    local failed=0
    print_warning "${service} 更新失败，正在恢复旧程序和服务状态"
    if ! mv -fT -- "$backup" "$file"; then
        print_error "无法恢复 ${file}，旧程序备份保存在 ${backup}；未尝试运行未回滚的程序"
        return 1
    fi
    if [[ "$activity" == active ]] && ! restart_checked restart "$service"; then
        print_error "旧程序已恢复，但无法恢复 ${service} 的运行状态"
        failed=1
    fi
    if [[ "$bridge_activity" == active ]]; then
        if ! systemctl is-active --quiet mita || ! recover_bridge; then
            print_error "无法恢复 xb-mieru 的运行状态"
            failed=1
        fi
    fi
    if (( ! failed )); then
        print_info "已恢复旧程序和更新前的服务状态"
    fi
}

replace_service_binary() (
    local service=$1 staged=$2 file="${SCRIPT_DIR}/${2##*/}" activity bridge_activity=stopped backup
    if [[ ! -f "$file" || -L "$file" ]]; then
        print_error "${file} 不是普通文件，拒绝替换"
        return 1
    fi
    check_service_binary "$service" "$file" || return 1
    activity=$(service_activity "$service") || return 1
    if [[ "$activity" == active ]]; then
        if [[ "$service" == mita ]]; then
            bridge_activity=$(service_activity xb-mieru) || return 1
            if [[ "$bridge_activity" == active ]]; then
                check_service_binary xb-mieru "${SCRIPT_DIR}/mieru-xboard-bridge" || return 1
            fi
        elif ! systemctl is-active --quiet mita; then
            print_error "mita 未运行，拒绝重启 xb-mieru，以免连带启动 mita"
            return 1
        fi
    fi
    backup=$(backup_binary "$file") || { print_error "备份 ${file} 失败"; return 1; }
    trap 'if (( $? != 0 )) && [[ ! -e "$staged" ]]; then rollback_update; fi' EXIT
    trap 'exit 1' HUP INT TERM
    mv -fT -- "$staged" "$file" || { print_error "替换 ${file} 失败"; return 1; }
    if [[ "$activity" == active ]] && ! restart_checked restart "$service"; then
        print_error "${service} 新版本启动失败，请查看 journalctl -u ${service}"
        return 1
    fi
    if [[ "$bridge_activity" == active ]] && ! recover_bridge; then
        print_error "mita 重启后恢复 xb-mieru 失败，请查看 journalctl -u xb-mieru"
        return 1
    fi
    print_success "${service} 已更新，旧程序备份为 ${backup}"
)

update_mita() {
    local tmp=$1 arch=$2 current latest metadata confirm
    local -a release
    print_info "检查 mita 最新正式发布..."
    metadata=$(latest_release_assets "$MITA_REPO" "$arch" "$tmp/mita-release.json") || return 1
    mapfile -t release <<< "$metadata"
    if [[ ! -x "${SCRIPT_DIR}/mita" || -L "${SCRIPT_DIR}/mita" ]]; then
        print_error "未找到可更新的 mita 普通可执行文件，请检查安装目录"
        return 1
    fi
    current=$(get_mita_version)
    latest="${release[0]#v}"
    if [[ ! "$current" =~ ^v?[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        print_error "无法识别本地 mita 版本，拒绝更新以免降级"
        return 1
    fi
    current=${current#v}
    print_info "mita 当前版本: ${current}，最新正式版本: ${latest}"
    if ! version_newer "$latest" "$current"; then
        print_success "本地 mita 版本不低于最新正式版本，无需更新"
        return 0
    fi
    read -r -p "确认将 mita 从 ${current} 更新到 ${latest}？运行中的服务可能短暂中断 (y/N): " confirm || return 1
    [[ "$confirm" == [yY] ]] || { print_info "已取消 mita 更新"; return 0; }
    download_mita "$tmp" "$arch" "${release[@]}" || return 1
    replace_service_binary mita "$tmp/mita"
}

update_bridge() {
    local tmp=$1 arch=$2 file="${SCRIPT_DIR}/mieru-xboard-bridge" metadata confirm hash digest
    local -a release
    print_info "检查中间件最新正式发布..."
    metadata=$(latest_release_assets "$BRIDGE_REPO" "$arch" "$tmp/bridge-release.json") || return 1
    mapfile -t release <<< "$metadata"
    if [[ ! -f "$file" || -L "$file" ]] || ! hash=$(sha256sum < "$file"); then
        print_error "找不到中间件普通文件或无法计算其 SHA256，请检查安装目录"
        return 1
    fi
    hash=${hash%% *}
    digest=${release[2]#sha256:}
    if [[ "$digest" == '-' ]]; then
        download_bridge "$tmp" "$arch" "${release[@]}" || return 1
        digest=$(sha256sum < "$tmp/mieru-xboard-bridge") || return 1
        digest=${digest%% *}
    fi
    if [[ "$hash" == "${digest,,}" ]]; then
        print_success "本地中间件与最新正式发布 ${release[0]} 内容相同，无需更新"
        return 0
    fi
    read -r -p "本地中间件与 ${release[0]} 内容不同，确认替换？运行中的中间件可能短暂中断 (y/N): " confirm || return 1
    [[ "$confirm" == [yY] ]] || { print_info "已取消中间件更新"; return 0; }
    if [[ "${release[2]}" != '-' ]]; then
        download_bridge "$tmp" "$arch" "${release[@]}" || return 1
    fi
    replace_service_binary xb-mieru "$tmp/mieru-xboard-bridge"
}

update_services() (
    local arch tmp failed=0
    arch=$(release_arch) || return 1
    lock_release_operation || return 1
    tmp=$(mktemp -d "${SCRIPT_DIR}/.update.XXXXXX") || return 1
    trap 'rm -rf -- "$tmp"' EXIT
    trap 'exit 1' HUP INT TERM
    update_mita "$tmp" "$arch" || failed=1
    update_bridge "$tmp" "$arch" || failed=1
    return "$failed"
)

# 一键开启 BBR，执行第三方脚本 byJoey/Actions-bbr-v3
install_bbr() {
    if (( EUID != 0 )); then
        print_error "请使用 root 或 sudo 安装 BBR"
        return 1
    fi
    if ! command -v curl >/dev/null; then
        print_error "未找到 curl，请先安装 curl"
        return 1
    fi
    if ! command -v bash >/dev/null; then
        print_error "未找到 bash，请先安装 bash"
        return 1
    fi
    print_info "即将执行第三方 BBR 脚本: byJoey/Actions-bbr-v3"
    bash <(curl -fsSL https://raw.githubusercontent.com/byJoey/Actions-bbr-v3/main/install.sh)
}

# 显示当前时间与时区状态
show_time_status() {
    echo ""
    echo -e "${CYAN}=== 当前时间与时区状态 ===${NC}"
    if command -v timedatectl >/dev/null; then
        timedatectl status
    else
        echo "本地时间: $(date '+%Y-%m-%d %H:%M:%S %Z (%A)')"
        echo "UTC 时间:  $(date -u '+%Y-%m-%d %H:%M:%S')"
        echo "时区:     $(cat /etc/timezone 2>/dev/null || readlink /etc/localtime 2>/dev/null | sed 's#.*zoneinfo/##' || echo '未知')"
    fi
}

# 安装 chrony 并启动服务
install_chrony() {
    local pm
    if command -v apt-get >/dev/null; then
        pm="apt-get"
    elif command -v dnf >/dev/null; then
        pm="dnf"
    elif command -v yum >/dev/null; then
        pm="yum"
    else
        print_error "无法识别包管理器，请手动安装 chrony 后执行: timedatectl set-ntp true"
        return 1
    fi
    print_info "正在通过 ${pm} 安装 chrony..."
    if [[ "${pm}" == "apt-get" ]]; then
        export DEBIAN_FRONTEND=noninteractive
        "${pm}" install -y chrony || { "${pm}" update && "${pm}" install -y chrony; } || return 1
    else
        "${pm}" install -y chrony || return 1
    fi
    # Debian 系服务名为 chrony，红帽系为 chronyd
    if ! systemctl enable --now chronyd 2>/dev/null && ! systemctl enable --now chrony 2>/dev/null; then
        print_warning "chrony 已安装但未能自动启动，请检查: systemctl status chronyd"
        return 1
    fi
    print_success "chrony 已安装并启动"
}

# 设置时区并开启时间自动校准 (NTP)
configure_timezone() {
    local tz confirm
    if (( EUID != 0 )); then
        print_error "请使用 root 或 sudo 修改时区和时间校准"
        return 1
    fi

    show_time_status
    echo ""
    read -r -p "时区 (例如 Asia/Shanghai，回车保持不变): " tz || return 1
    if [[ -n "${tz}" ]]; then
        if [[ "${tz}" == *..* ]] || [[ ! -f "/usr/share/zoneinfo/${tz}" ]]; then
            print_error "时区不存在: ${tz}"
            print_info "常用时区: Asia/Shanghai  Asia/Hong_Kong  Asia/Taipei  Asia/Tokyo  Europe/London  America/New_York"
            print_info "完整列表: timedatectl list-timezones 或 ls /usr/share/zoneinfo/"
            return 1
        fi
        if command -v timedatectl >/dev/null; then
            timedatectl set-timezone "${tz}" || { print_error "设置时区失败"; return 1; }
        else
            ln -sf "/usr/share/zoneinfo/${tz}" /etc/localtime || { print_error "设置时区失败"; return 1; }
            echo "${tz}" > /etc/timezone 2>/dev/null || true
        fi
        print_success "时区已设置为: ${tz}"
    fi

    read -r -p "开启时间自动校准 (NTP)？(Y/n): " confirm || return 1
    if [[ "${confirm:-y}" == [nN] ]]; then
        print_info "已保持现状，未修改自动校准设置"
        return 0
    fi

    if command -v timedatectl >/dev/null && timedatectl set-ntp true; then
        print_success "时间自动校准已开启"
        print_info "首次同步可能需要一点时间，可用 timedatectl 查看 System clock synchronized 状态"
        show_time_status
        return 0
    fi

    print_warning "开启失败，系统可能缺少 NTP 服务 (systemd-timesyncd 或 chrony)"
    read -r -p "是否自动安装 chrony 并开启校准？(y/N): " confirm || return 1
    if [[ "${confirm:-}" != [yY] ]]; then
        print_info "已取消，时间自动校准未开启"
        return 0
    fi
    if ! install_chrony; then
        print_error "时间自动校准未开启"
        return 1
    fi
    command -v timedatectl >/dev/null && timedatectl set-ntp true || true
    print_success "时间自动校准已开启"
    show_time_status
}

# 时区和时间校准子菜单
timezone_menu() {
    local choice
    if (( EUID != 0 )); then
        print_error "请使用 root 或 sudo 管理时区和时间校准"
        return 1
    fi
    echo ""
    echo -e "${YELLOW}时区和时间校准：${NC}"
    echo "  1) 设置时区并开启自动校准"
    echo "  2) 查看时间与时区状态"
    echo "  3) 关闭时间自动校准"
    echo "  0) 返回"
    echo ""
    read -r -p "请选择: " choice || return 1
    case ${choice} in
        1) configure_timezone ;;
        2) show_time_status ;;
        3)
            if command -v timedatectl >/dev/null; then
                if timedatectl set-ntp false; then
                    print_success "时间自动校准已关闭"
                else
                    print_error "关闭失败，请检查 NTP 服务状态"
                fi
            else
                print_error "未找到 timedatectl，请手动关闭 NTP 服务"
            fi
            ;;
        0) return 0 ;;
        *) print_error "无效选择" ;;
    esac
}

# 主循环
main() {
    while true; do
        show_menu
        read -p "请输入选项: " CHOICE

        case $CHOICE in
            1)
                install_services || true
                echo ""
                read -r -p "按回车键继续..." || return 0
                ;;
            2)
                start_services
                echo ""
                read -p "按回车键继续..."
                ;;
            3)
                stop_services
                echo ""
                read -p "按回车键继续..."
                ;;
            4)
                restart_services
                echo ""
                read -p "按回车键继续..."
                ;;
            5)
                show_service_status
                echo ""
                read -p "按回车键继续..."
                ;;
            6)
                view_logs
                ;;
            7)
                enable_autostart
                echo ""
                read -p "按回车键继续..."
                ;;
            8)
                disable_autostart
                echo ""
                read -p "按回车键继续..."
                ;;
            9)
                modify_config
                echo ""
                read -p "按回车键继续..."
                ;;
            10)
                uninstall_services
                echo ""
                read -p "按回车键继续..."
                ;;
            11)
                show_all_commands
                echo ""
                read -p "按回车键继续..."
                ;;
            12)
                upload_limit_menu || true
                echo ""
                read -r -p "按回车键继续..." || return 0
                ;;
            13)
                update_services || true
                echo ""
                read -r -p "按回车键继续..." || return 0
                ;;
            14)
                install_bbr || true
                echo ""
                read -r -p "按回车键继续..." || return 0
                ;;
            15)
                timezone_menu || true
                echo ""
                read -r -p "按回车键继续..." || return 0
                ;;
            0)
                echo ""
                print_info "退出管理工具"
                exit 0
                ;;
            *)
                print_error "无效选项，请重新选择"
                sleep 1
                ;;
        esac
    done
}

main
