#!/bin/bash
#
# 容器镜像加速配置脚本
# 用途: 配置 containerd 使用中国镜像源
# 使用: sudo bash setup-mirrors.sh
#

set -e

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

echo "======================================"
echo "配置容器镜像加速"
echo "======================================"
echo ""

# 检查是否以 root 运行
if [ "$EUID" -ne 0 ]; then
    echo -e "${YELLOW}请使用 sudo 运行此脚本${NC}"
    exit 1
fi

# 检查 containerd 是否安装
if ! command -v containerd &> /dev/null; then
    echo -e "${YELLOW}错误: containerd 未安装${NC}"
    exit 1
fi

# Docker Hub
echo "配置 Docker Hub 镜像..."
mkdir -p /etc/containerd/certs.d/docker.io
cat > /etc/containerd/certs.d/docker.io/hosts.toml << 'EOF'
server = "https://docker.io"

[host."https://docker.m.daocloud.io"]
  capabilities = ["pull", "resolve"]
  skip_verify = false

[host."https://dockerproxy.com"]
  capabilities = ["pull", "resolve"]
  skip_verify = false

[host."https://docker.mirrors.sjtug.sjtu.edu.cn"]
  capabilities = ["pull", "resolve"]
  skip_verify = false
EOF
echo -e "${GREEN}✓ Docker Hub 镜像配置完成${NC}"

# GCR
echo "配置 GCR 镜像..."
mkdir -p /etc/containerd/certs.d/gcr.io
cat > /etc/containerd/certs.d/gcr.io/hosts.toml << 'EOF'
server = "https://gcr.io"

[host."https://gcr.m.daocloud.io"]
  capabilities = ["pull", "resolve"]
  skip_verify = false
EOF
echo -e "${GREEN}✓ GCR 镜像配置完成${NC}"

# Kubernetes Registry
echo "配置 Kubernetes Registry 镜像..."
mkdir -p /etc/containerd/certs.d/registry.k8s.io
cat > /etc/containerd/certs.d/registry.k8s.io/hosts.toml << 'EOF'
server = "https://registry.k8s.io"

[host."https://k8s.m.daocloud.io"]
  capabilities = ["pull", "resolve"]
  skip_verify = false
EOF
echo -e "${GREEN}✓ Kubernetes Registry 镜像配置完成${NC}"

# NVCR
echo "配置 NVCR 镜像..."
mkdir -p /etc/containerd/certs.d/nvcr.io
cat > /etc/containerd/certs.d/nvcr.io/hosts.toml << 'EOF'
server = "https://nvcr.io"

[host."https://nvcr.m.daocloud.io"]
  capabilities = ["pull", "resolve"]
  skip_verify = false
EOF
echo -e "${GREEN}✓ NVCR 镜像配置完成${NC}"

# Quay.io
echo "配置 Quay.io 镜像..."
mkdir -p /etc/containerd/certs.d/quay.io
cat > /etc/containerd/certs.d/quay.io/hosts.toml << 'EOF'
server = "https://quay.io"

[host."https://quay.m.daocloud.io"]
  capabilities = ["pull", "resolve"]
  skip_verify = false
EOF
echo -e "${GREEN}✓ Quay.io 镜像配置完成${NC}"

echo ""
echo "重启 containerd..."
systemctl restart containerd

# 验证 containerd 状态
if systemctl is-active --quiet containerd; then
    echo -e "${GREEN}✓ containerd 运行正常${NC}"
else
    echo -e "${YELLOW}✗ containerd 启动失败，请检查配置${NC}"
    journalctl -u containerd -n 20 --no-pager
    exit 1
fi

echo ""
echo "======================================"
echo -e "${GREEN}配置完成！${NC}"
echo "======================================"
echo ""
echo "已配置的镜像源:"
echo "  - Docker Hub     → docker.m.daocloud.io (主), dockerproxy.com (备)"
echo "  - GCR            → gcr.m.daocloud.io"
echo "  - Kubernetes     → k8s.m.daocloud.io"
echo "  - NVCR           → nvcr.m.daocloud.io"
echo "  - Quay.io        → quay.m.daocloud.io"
echo ""
echo "测试拉取镜像:"
echo "  ctr -n k8s.io image pull docker.io/library/alpine:latest"
echo ""
echo "查看配置:"
echo "  ls -la /etc/containerd/certs.d/"
