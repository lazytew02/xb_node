#!/bin/bash

# mieru-xboard 交互式管理脚本
# 用于配置和管理 mieru 服务端与 Xboard 中间件

set -e

SCRIPT_PATH="$(readlink -f -- "${BASH_SOURCE[0]}")"
SCRIPT_DIR="${SCRIPT_PATH%/*}"
SCRIPT_DIR="${SCRIPT_DIR:-/}"
CONFIG_FILE="${SCRIPT_DIR%/}/config.json"
MITA_CONFIG_FILE_PATH="${SCRIPT_DIR%/}/server.conf.pb"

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
    echo "  13) 检查并更新 mieru 服务端 (mita)"
    echo "  14) 一键开启 BBR"
    echo "  15) 修改时区和时间自动校准"
    echo ""
    echo "  0) 退出"
    echo ""
    echo -e "${GREEN}========================================${NC}"
}

# 检查必要的目录
check_requirements() {
    print_info "检查系统环境..."

    if [[ "${SCRIPT_DIR}" == *[[:cntrl:]]* ]]; then
        print_error "部署目录不能包含控制字符"
        return 1
    fi

    # 检查程序文件
    if [[ ! -f "${SCRIPT_DIR}/mita" || ! -x "${SCRIPT_DIR}/mita" ]]; then
        print_error "mita 程序不存在或不可执行: ${SCRIPT_DIR}/mita"
        return 1
    fi

    if [[ ! -f "${SCRIPT_DIR}/mieru-xboard-bridge" || ! -x "${SCRIPT_DIR}/mieru-xboard-bridge" ]]; then
        print_error "mieru-xboard-bridge 程序不存在或不可执行: ${SCRIPT_DIR}/mieru-xboard-bridge"
        return 1
    fi

    print_success "环境检查完成"
    return 0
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
    read -p "节点通讯密钥 (Token): " XBOARD_TOKEN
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
    print_info "生成配置文件..."

    cat > "${CONFIG_FILE}" << EOF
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
    local work_dir
    print_info "创建 systemd 服务..."

    # 转义 systemd 的 % 说明符；程序通过工作目录下的相对路径启动。
    work_dir=${SCRIPT_DIR%/}
    work_dir=${work_dir//%/%%}

    # mita 服务
    cat > /etc/systemd/system/mita.service << EOF
[Unit]
Description=mieru Server (mita)
After=network.target

[Service]
Type=simple
WorkingDirectory=${work_dir}/.
ExecStart=/bin/bash -c 'exec ./mita run'
Environment=MITA_CONFIG_FILE=server.conf.pb
Environment=MITA_INSECURE_UDS=1
RuntimeDirectory=mita
Restart=on-failure
RestartSec=5s
LimitNOFILE=1048576

[Install]
WantedBy=multi-user.target
EOF

    # 中间件服务
    cat > /etc/systemd/system/xb-mieru.service << EOF
[Unit]
Description=Xboard-mieru Bridge
After=network.target mita.service
Requires=mita.service

[Service]
Type=simple
WorkingDirectory=${work_dir}/.
ExecStart=/bin/bash -c 'exec ./mieru-xboard-bridge -config config.json'
Restart=on-failure
RestartSec=5s
LimitNOFILE=1048576

[Install]
WantedBy=multi-user.target
EOF

    systemctl daemon-reload
    systemctl enable mita xb-mieru
    print_success "systemd 服务已创建并设置开机自启"
}

# 安装服务
install_services() {
    if ! check_requirements; then
        return 1
    fi

    if ! get_user_input; then
        return 1
    fi

    print_info "部署目录: ${SCRIPT_DIR}"
    generate_config

    # 旧版配置只在本地配置不存在时复制，保留原文件。
    if [[ ! -e "${MITA_CONFIG_FILE_PATH}" && ! -L "${MITA_CONFIG_FILE_PATH}" && -f /etc/mita/server.conf.pb ]]; then
        if ! install -m 600 -- /etc/mita/server.conf.pb "${MITA_CONFIG_FILE_PATH}"; then
            print_error "无法复制旧版 mita 配置"
            return 1
        fi
    fi
    create_systemd_services

    print_info "按当前部署目录启动服务..."
    if ! systemctl restart mita; then
        print_error "mita 启动失败，请检查日志"
        return 1
    fi
    sleep 2
    if ! systemctl restart xb-mieru; then
        print_error "xb-mieru 启动失败，请检查日志"
        return 1
    fi
    sleep 2

    if systemctl is-active --quiet mita && systemctl is-active --quiet xb-mieru; then
        print_success "服务安装并启动成功！"
        echo ""
        show_service_status
    else
        print_error "服务启动失败，请检查日志"
        return 1
    fi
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
    printf '    cd -- %q\n' "${SCRIPT_DIR}"
    echo "    install -d /run/mita"
    echo "    MITA_INSECURE_UDS=1 MITA_CONFIG_FILE=server.conf.pb ./mita run"
    echo ""
    echo "  手动运行中间件 (调试模式):"
    printf '    cd -- %q\n' "${SCRIPT_DIR}"
    echo "    ./mieru-xboard-bridge -config config.json"
    echo ""
    echo -e "${CYAN}【mita 管理命令】${NC}"
    echo ""
    echo "  查看 mita 配置:"
    printf '    %q describe config\n' "${SCRIPT_DIR}/mita"
    echo ""
    echo "  查看 mita 用户:"
    printf '    %q get users\n' "${SCRIPT_DIR}/mita"
    echo ""
    echo "  查看 mita 连接:"
    printf '    %q get connections\n' "${SCRIPT_DIR}/mita"
    echo ""
    echo "  查看 mita 指标:"
    printf '    %q get metrics\n' "${SCRIPT_DIR}/mita"
    echo ""
    echo "  热重载 mita 配置:"
    printf '    %q reload\n' "${SCRIPT_DIR}/mita"
    echo ""
    echo -e "${CYAN}【配置文件】${NC}"
    echo ""
    echo "  配置文件位置:"
    echo "    ${CONFIG_FILE}"
    echo ""
    echo "  查看配置文件:"
    printf '    cat -- %q\n' "${CONFIG_FILE}"
    echo ""
    echo "  mita 配置文件:"
    echo "    ${MITA_CONFIG_FILE_PATH}"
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

# 输出 GitHub 最新正式发布的 tag，例如 v3.40.0
get_latest_mita_tag() {
    local json
    json=$(fetch_url "https://api.github.com/repos/${MITA_REPO}/releases/latest" 20) || return 1
    sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' <<< "${json}" | head -n 1
}

# 判断 $1 是否比 $2 新，例如 3.41.0 比 3.40.0 新
version_newer() {
    [[ -n "$1" && "$1" != "$2" && "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -n 1)" == "$1" ]]
}

# 检查并更新 mieru 服务端程序（mita）
update_mita() {
    local arch current tag latest confirm asset base tmp new_mita
    if (( EUID != 0 )); then
        print_error "请使用 root 或 sudo 更新程序"
        return 1
    fi
    if [[ ! -x "${SCRIPT_DIR}/mita" ]]; then
        print_error "未找到 mita 程序，请先安装服务"
        return 1
    fi
    if ! command -v curl >/dev/null && ! command -v wget >/dev/null; then
        print_error "未找到 curl 或 wget，请先安装其中一个"
        return 1
    fi
    case "$(uname -m)" in
        x86_64|amd64) arch=amd64 ;;
        aarch64|arm64) arch=arm64 ;;
        *)
            print_error "官方发布不支持的 CPU 架构: $(uname -m)"
            return 1
            ;;
    esac

    current=$(get_mita_version)
    print_info "正在查询 GitHub 最新版本..."
    tag=$(get_latest_mita_tag) || true
    if [[ -z "${tag}" ]]; then
        print_error "无法获取最新版本，请检查服务器能否访问 github.com，或 API 请求次数是否已达上限"
        return 1
    fi
    latest="${tag#v}"
    print_info "当前版本: ${current}    最新版本: ${latest}"
    if ! version_newer "${latest}" "${current}"; then
        print_success "mita 已是最新版本"
        return 0
    fi
    read -r -p "确认将 mita 从 ${current} 更新到 ${latest}？更新期间服务会短暂中断 (y/N): " confirm || return 1
    [[ ${confirm:-} == [yY] ]] || { print_info "已取消更新"; return 0; }

    asset="mita_${latest}_linux_${arch}.tar.gz"
    base="https://github.com/${MITA_REPO}/releases/download/${tag}"
    tmp=$(mktemp -d) || return 1
    print_info "正在下载并校验 ${asset}..."
    if ! fetch_url "${base}/${asset}" 600 > "${tmp}/${asset}" \
        || ! fetch_url "${base}/${asset}.sha256.txt" 60 > "${tmp}/${asset}.sha256.txt" \
        || ! (cd "${tmp}" && sha256sum -c "${asset}.sha256.txt") \
        || ! mkdir "${tmp}/extract" \
        || ! tar -xzf "${tmp}/${asset}" -C "${tmp}/extract" --no-same-owner; then
        rm -rf -- "${tmp}"
        print_error "下载或校验失败，mita 未更新"
        return 1
    fi
    new_mita="$(find "${tmp}/extract" -type f -name mita | head -n 1)"
    if [[ -z "${new_mita}" ]] || ! chmod +x "${new_mita}" \
        || [[ "$("${new_mita}" version 2>/dev/null)" != "${latest}" ]]; then
        rm -rf -- "${tmp}"
        print_error "发布包中的 mita 无法运行或版本不符，mita 未更新"
        return 1
    fi

    # 先覆盖写入临时文件再重命名，避免改动正在运行的程序文件
    if ! cp -p "${SCRIPT_DIR}/mita" "${SCRIPT_DIR}/mita.bak" \
        || ! install -m 755 "${new_mita}" "${SCRIPT_DIR}/mita.new" \
        || ! mv -f "${SCRIPT_DIR}/mita.new" "${SCRIPT_DIR}/mita"; then
        rm -f -- "${SCRIPT_DIR}/mita.new"
        rm -rf -- "${tmp}"
        print_error "替换 mita 程序失败，mita 未更新"
        return 1
    fi
    rm -rf -- "${tmp}"

    # 只重启更新前正在运行的服务，保持用户主动停止的状态
    if systemctl is-active --quiet mita; then
        systemctl restart mita || true
        sleep 2
        if systemctl is-active --quiet xb-mieru; then
            systemctl restart xb-mieru || true
        fi
        if ! systemctl is-active --quiet mita; then
            print_warning "新版本启动失败，正在回滚到 ${current}"
            mv -f "${SCRIPT_DIR}/mita.bak" "${SCRIPT_DIR}/mita"
            systemctl restart mita || true
            print_error "已回滚到 ${current}，请查看日志: journalctl -u mita -n 50"
            return 1
        fi
    fi
    print_success "mita 已更新到 ${latest}，旧版本备份为 ${SCRIPT_DIR}/mita.bak"
}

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
                install_services
                echo ""
                read -p "按回车键继续..."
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
                update_mita || true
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
