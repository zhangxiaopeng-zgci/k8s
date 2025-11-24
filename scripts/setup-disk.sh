#!/bin/bash
#
# 磁盘扩展和挂载脚本
# 用途: 检查并扩展未使用的磁盘空间，挂载数据盘
# 使用: bash scripts/setup-disk.sh
#

set -e

GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
NC='\033[0m'

echo "======================================"
echo "磁盘配置和扩展脚本"
echo "======================================"
echo ""

# 检查未分配的磁盘空间
check_unallocated_space() {
    echo "检查所有节点的磁盘使用情况..."
    echo ""

    ansible all -i inventory -m shell -a "lsblk -o NAME,SIZE,TYPE,MOUNTPOINT" 2>/dev/null
}

# 显示磁盘挂载帮助
show_disk_help() {
    echo ""
    echo "======================================"
    echo "磁盘挂载操作指南"
    echo "======================================"
    echo ""
    echo "如果发现磁盘未完全利用，可以使用以下命令："
    echo ""
    echo "1. 挂载普通 SSD/HDD 磁盘:"
    echo "   ansible-playbook fdisk.yml -i inventory -e \"disk=sdb dir=/data\""
    echo ""
    echo "2. 挂载 NVME 磁盘:"
    echo "   ansible-playbook fdisk.yml -i inventory -e \"disk=nvme0n1 dir=/data num=p1\""
    echo ""
    echo "3. 只挂载特定节点组:"
    echo "   ansible-playbook fdisk.yml -i inventory -l master -e \"disk=sdb dir=/data\""
    echo ""
    echo "4. 扩展现有 LVM 卷:"
    echo "   请参考文档: docs/DEPLOYMENT.md - LVM 扩展部分"
    echo ""
    echo "⚠️  警告: fdisk.yml 会格式化指定磁盘，请确保磁盘无重要数据！"
    echo ""
}

# 主流程
main() {
    check_unallocated_space
    show_disk_help
}

main
