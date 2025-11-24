#!/bin/bash
#
# Kubernetes 集群部署前置检查脚本
# 用途: 检查所有节点是否满足安装要求
# 使用: bash scripts/pre-install-check.sh
#

set -e

GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

echo "======================================"
echo "Kubernetes 集群部署前置检查"
echo "======================================"
echo ""

# 检查Ansible是否安装
check_ansible() {
    echo -n "检查 Ansible 安装状态... "
    if command -v ansible &> /dev/null; then
        ANSIBLE_VERSION=$(ansible --version | head -n1 | awk '{print $2}')
        echo -e "${GREEN}✓${NC} 已安装 (版本: $ANSIBLE_VERSION)"

        # 检查版本是否满足要求 (>=2.14.0)
        REQUIRED_VERSION="2.14.0"
        if python3 -c "from packaging import version; import sys; sys.exit(0 if version.parse('$ANSIBLE_VERSION') >= version.parse('$REQUIRED_VERSION') else 1)" 2>/dev/null; then
            echo -e "  ${GREEN}✓${NC} 版本满足要求 (>= $REQUIRED_VERSION)"
        else
            echo -e "  ${RED}✗${NC} 版本过低，需要 >= $REQUIRED_VERSION"
            return 1
        fi
    else
        echo -e "${RED}✗${NC} 未安装"
        echo "  请执行: pip3 install 'ansible>=7.0.0,<10.0.0'"
        return 1
    fi
}

# 检查Python版本
check_python() {
    echo -n "检查 Python 版本... "
    if command -v python3 &> /dev/null; then
        PYTHON_VERSION=$(python3 --version | awk '{print $2}')
        echo -e "${GREEN}✓${NC} 已安装 (版本: $PYTHON_VERSION)"

        # 检查版本是否满足要求 (>=3.9)
        MAJOR=$(echo $PYTHON_VERSION | cut -d. -f1)
        MINOR=$(echo $PYTHON_VERSION | cut -d. -f2)
        if [ "$MAJOR" -ge 3 ] && [ "$MINOR" -ge 9 ]; then
            echo -e "  ${GREEN}✓${NC} 版本满足要求 (>= 3.9)"
        else
            echo -e "  ${YELLOW}!${NC} 版本建议升级到 >= 3.9"
        fi
    else
        echo -e "${RED}✗${NC} 未安装"
        return 1
    fi
}

# 检查必要的Python包
check_python_packages() {
    echo -n "检查 netaddr 包... "
    if python3 -c "import netaddr" &> /dev/null; then
        echo -e "${GREEN}✓${NC} 已安装"
    else
        echo -e "${RED}✗${NC} 未安装"
        echo "  请执行: pip3 install 'netaddr>=0.10.1'"
        return 1
    fi
}

# 检查节点连通性
check_nodes_connectivity() {
    echo ""
    echo "检查节点连通性..."

    # 从 inventory 文件中提取所有节点
    NODES=$(grep -E "^[a-z0-9\-\.]+\.local" inventory | awk '{print $1}' | sort -u)

    if [ -z "$NODES" ]; then
        echo -e "${RED}✗${NC} 无法从 inventory 文件读取节点信息"
        return 1
    fi

    ALL_OK=true
    for node in $NODES; do
        echo -n "  检查 $node... "
        if ping -c 1 -W 2 $node &> /dev/null; then
            echo -e "${GREEN}✓${NC} 可达"
        else
            echo -e "${RED}✗${NC} 不可达"
            ALL_OK=false
        fi
    done

    if [ "$ALL_OK" = false ]; then
        return 1
    fi
}

# 检查SSH连接
check_ssh_connectivity() {
    echo ""
    echo "检查 SSH 免密登录..."

    NODES=$(grep -E "^[a-z0-9\-\.]+\.local" inventory | awk '{print $1}' | sort -u)

    ALL_OK=true
    for node in $NODES; do
        echo -n "  检查 $node... "
        if ssh -o BatchMode=yes -o ConnectTimeout=5 $node "echo ok" &> /dev/null; then
            echo -e "${GREEN}✓${NC} 免密登录成功"
        else
            echo -e "${RED}✗${NC} 免密登录失败"
            echo "    请执行: ssh-copy-id $node"
            ALL_OK=false
        fi
    done

    if [ "$ALL_OK" = false ]; then
        return 1
    fi
}

# 检查磁盘空间
check_disk_space() {
    echo ""
    echo "检查节点磁盘空间..."

    ansible all -i inventory -m shell -a "df -h / | tail -1" 2>/dev/null | grep -E "=>" -A1 | while read line; do
        if [[ $line =~ "=>" ]]; then
            NODE=$(echo $line | awk '{print $1}')
            echo -n "  $NODE: "
        elif [[ $line =~ [0-9]+% ]]; then
            USAGE=$(echo $line | awk '{print $(NF-1)}' | tr -d '%')
            AVAIL=$(echo $line | awk '{print $(NF-2)}')
            if [ "$USAGE" -lt 80 ]; then
                echo -e "${GREEN}✓${NC} 可用空间: $AVAIL (使用率: ${USAGE}%)"
            else
                echo -e "${YELLOW}!${NC} 可用空间: $AVAIL (使用率: ${USAGE}% - 建议清理)"
            fi
        fi
    done
}

# 主检查流程
main() {
    FAIL_COUNT=0

    check_python || ((FAIL_COUNT++))
    check_ansible || ((FAIL_COUNT++))
    check_python_packages || ((FAIL_COUNT++))
    check_nodes_connectivity || ((FAIL_COUNT++))
    check_ssh_connectivity || ((FAIL_COUNT++))
    check_disk_space || true  # 磁盘空间检查不作为致命错误

    echo ""
    echo "======================================"
    if [ $FAIL_COUNT -eq 0 ]; then
        echo -e "${GREEN}✓ 所有检查通过，可以开始部署！${NC}"
        echo "======================================"
        exit 0
    else
        echo -e "${RED}✗ 发现 $FAIL_COUNT 项检查失败，请修复后重试${NC}"
        echo "======================================"
        exit 1
    fi
}

main
