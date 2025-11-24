#!/bin/bash
#
# 静态 IP 配置脚本
# 用途: 在各节点上配置静态 IP 地址
# 使用: 在每个节点上执行 sudo bash setup-static-ip.sh <节点名称>
#

set -e

GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
NC='\033[0m'

# 检查参数
if [ $# -ne 1 ]; then
    echo -e "${RED}错误: 缺少节点名称参数${NC}"
    echo "使用方法: sudo bash $0 <节点名称>"
    echo ""
    echo "当前集群节点:"
    echo "  k8s-master01 → 10.100.6.201/24"
    echo "  k8s-node01   → 10.100.6.211/24"
    echo "  k8s-node02   → 10.100.6.212/24"
    echo "  k8s-node03   → 10.100.6.213/24"
    echo "  k8s-node04   → 10.100.6.214/24"
    echo ""
    echo "预留 IP (未来扩展):"
    echo "  k8s-master02 → 10.100.6.202/24"
    echo "  k8s-master03 → 10.100.6.203/24"
    echo "  VIP          → 10.100.6.200/24"
    exit 1
fi

NODE_NAME=$1

# IP 地址映射 (只包含当前存在的节点)
declare -A IP_MAP
IP_MAP["k8s-master01"]="10.100.6.201"
IP_MAP["k8s-node01"]="10.100.6.211"
IP_MAP["k8s-node02"]="10.100.6.212"
IP_MAP["k8s-node03"]="10.100.6.213"
IP_MAP["k8s-node04"]="10.100.6.214"

# 检查节点名称是否有效
if [ -z "${IP_MAP[$NODE_NAME]}" ]; then
    echo -e "${RED}错误: 无效的节点名称 '$NODE_NAME'${NC}"
    echo "当前支持的节点: k8s-master01, k8s-node01, k8s-node02, k8s-node03, k8s-node04"
    exit 1
fi

STATIC_IP="${IP_MAP[$NODE_NAME]}"
GATEWAY="10.100.6.1"  # 修改为您的网关地址
DNS1="10.100.6.1"     # 修改为您的 DNS 服务器
DNS2="8.8.8.8"

echo "======================================"
echo "静态 IP 配置脚本"
echo "======================================"
echo "节点名称: $NODE_NAME"
echo "静态 IP:  $STATIC_IP/24"
echo "网关:     $GATEWAY"
echo "DNS:      $DNS1, $DNS2"
echo "======================================"
echo ""

# 检测网卡名称
INTERFACE=$(ip route | grep default | awk '{print $5}' | head -n1)
if [ -z "$INTERFACE" ]; then
    echo -e "${RED}错误: 无法检测到网络接口${NC}"
    exit 1
fi

echo -e "${GREEN}检测到网络接口: $INTERFACE${NC}"
echo ""

# 备份当前网络配置
echo "备份当前网络配置..."
cp -r /etc/netplan /etc/netplan.backup.$(date +%Y%m%d-%H%M%S) 2>/dev/null || true

# 创建 netplan 配置文件
echo "创建静态 IP 配置..."
cat > /etc/netplan/01-netcfg.yaml << EOF
network:
  version: 2
  renderer: networkd
  ethernets:
    $INTERFACE:
      dhcp4: no
      addresses:
        - $STATIC_IP/24
      routes:
        - to: default
          via: $GATEWAY
      nameservers:
        addresses:
          - $DNS1
          - $DNS2
EOF

echo -e "${GREEN}✓ 配置文件已创建: /etc/netplan/01-netcfg.yaml${NC}"
echo ""

# 显示配置文件内容
echo "配置文件内容:"
echo "======================================"
cat /etc/netplan/01-netcfg.yaml
echo "======================================"
echo ""

# 询问是否应用
echo -e "${YELLOW}是否立即应用配置? (y/n)${NC}"
read -r response
if [[ "$response" =~ ^[Yy]$ ]]; then
    echo "应用网络配置..."
    netplan apply

    echo ""
    echo -e "${GREEN}✓ 网络配置已应用${NC}"
    echo ""
    echo "当前 IP 地址:"
    ip addr show $INTERFACE | grep "inet "

    echo ""
    echo "测试网关连通性..."
    if ping -c 3 $GATEWAY > /dev/null 2>&1; then
        echo -e "${GREEN}✓ 网关可达${NC}"
    else
        echo -e "${RED}✗ 网关不可达，请检查配置${NC}"
    fi

    # 设置主机名
    echo ""
    echo "设置主机名为: $NODE_NAME"
    hostnamectl set-hostname $NODE_NAME
    echo -e "${GREEN}✓ 主机名已设置${NC}"
else
    echo -e "${YELLOW}配置未应用。稍后可以手动执行:${NC}"
    echo "  sudo netplan apply"
    echo "  sudo hostnamectl set-hostname $NODE_NAME"
fi

echo ""
echo "======================================"
echo -e "${GREEN}静态 IP 配置完成！${NC}"
echo "======================================"
echo ""
echo "下一步:"
echo "1. 建议重启系统验证: sudo reboot"
echo "2. 重启后检查: ip addr show && ping $GATEWAY"
echo "3. 在其他 3 台节点上重复执行此脚本"
