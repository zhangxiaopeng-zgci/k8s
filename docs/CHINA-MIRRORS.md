# 中国镜像加速配置指南

本文档说明如何为 Kubernetes 集群配置中国镜像加速，解决从海外仓库拉取镜像速度慢或失败的问题。

## 目录

- [为什么需要镜像加速](#为什么需要镜像加速)
- [支持的镜像仓库](#支持的镜像仓库)
- [containerd 镜像加速配置](#containerd-镜像加速配置)
- [批量配置方法](#批量配置方法)
- [验证和测试](#验证和测试)
- [常见问题](#常见问题)

---

## 为什么需要镜像加速

### 问题症状

从中国大陆访问海外容器镜像仓库时常遇到以下问题：

1. **镜像拉取超时**
```bash
kubectl describe pod <pod-name>
Events:
  Warning  Failed     5m    kubelet  Failed to pull image "docker.io/library/nginx:latest": rpc error: code = Unknown desc = context deadline exceeded
```

2. **镜像拉取极慢**
```bash
# 拉取一个 500MB 的镜像需要 30 分钟甚至更久
crictl pull docker.io/library/nginx:latest
```

3. **Pod 长时间处于 ImagePullBackOff 状态**
```bash
kubectl get pods
NAME                     READY   STATUS              RESTARTS   AGE
nginx-xxx                0/1     ImagePullBackOff    0          10m
```

### 受影响的镜像仓库

- `docker.io` (Docker Hub) - 最常用
- `gcr.io` (Google Container Registry)
- `k8s.gcr.io` (Kubernetes 官方镜像)
- `registry.k8s.io` (新的 Kubernetes 官方仓库)
- `quay.io` (Red Hat Quay)
- `ghcr.io` (GitHub Container Registry)
- `nvcr.io` (NVIDIA Container Registry)

---

## 支持的镜像仓库

### 推荐的中国镜像服务

| 原始仓库 | 镜像服务 | 稳定性 | 速度 |
|---------|---------|-------|------|
| `docker.io` | `docker.m.daocloud.io` | ⭐⭐⭐⭐⭐ | 快 |
| `docker.io` | `dockerproxy.com` | ⭐⭐⭐⭐ | 快 |
| `docker.io` | `docker.mirrors.sjtug.sjtu.edu.cn` | ⭐⭐⭐⭐ | 快 |
| `gcr.io` | `gcr.m.daocloud.io` | ⭐⭐⭐⭐ | 中等 |
| `registry.k8s.io` | `k8s.m.daocloud.io` | ⭐⭐⭐⭐⭐ | 快 |
| `nvcr.io` | `nvcr.m.daocloud.io` | ⭐⭐⭐⭐ | 中等 |

---

## containerd 镜像加速配置

containerd 1.5+ 使用新的镜像配置格式，配置文件位于 `/etc/containerd/certs.d/` 目录。

### 配置原理

containerd 会按以下顺序查找镜像：
1. 尝试从配置的镜像源拉取
2. 如果所有镜像源都失败，回退到原始仓库
3. 支持多个镜像源，按顺序尝试

### 配置文件结构

```
/etc/containerd/certs.d/
├── docker.io/
│   └── hosts.toml
├── gcr.io/
│   └── hosts.toml
├── registry.k8s.io/
│   └── hosts.toml
└── nvcr.io/
    └── hosts.toml
```

---

## 镜像仓库配置详解

### 1. Docker Hub (docker.io)

**配置文件**: `/etc/containerd/certs.d/docker.io/hosts.toml`

```toml
server = "https://docker.io"

# DaoCloud 镜像（推荐）
[host."https://docker.m.daocloud.io"]
  capabilities = ["pull", "resolve"]
  skip_verify = false

# DockerProxy 镜像
[host."https://dockerproxy.com"]
  capabilities = ["pull", "resolve"]
  skip_verify = false

# 上海交大镜像
[host."https://docker.mirrors.sjtug.sjtu.edu.cn"]
  capabilities = ["pull", "resolve"]
  skip_verify = false
```

**手动配置**:
```bash
sudo mkdir -p /etc/containerd/certs.d/docker.io

sudo tee /etc/containerd/certs.d/docker.io/hosts.toml > /dev/null << 'EOF'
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

sudo systemctl restart containerd
```

### 2. Google Container Registry (gcr.io)

**配置文件**: `/etc/containerd/certs.d/gcr.io/hosts.toml`

```toml
server = "https://gcr.io"

[host."https://gcr.m.daocloud.io"]
  capabilities = ["pull", "resolve"]
  skip_verify = false
```

**手动配置**:
```bash
sudo mkdir -p /etc/containerd/certs.d/gcr.io

sudo tee /etc/containerd/certs.d/gcr.io/hosts.toml > /dev/null << 'EOF'
server = "https://gcr.io"

[host."https://gcr.m.daocloud.io"]
  capabilities = ["pull", "resolve"]
  skip_verify = false
EOF

sudo systemctl restart containerd
```

### 3. Kubernetes Registry (registry.k8s.io)

**配置文件**: `/etc/containerd/certs.d/registry.k8s.io/hosts.toml`

```toml
server = "https://registry.k8s.io"

[host."https://k8s.m.daocloud.io"]
  capabilities = ["pull", "resolve"]
  skip_verify = false
```

**手动配置**:
```bash
sudo mkdir -p /etc/containerd/certs.d/registry.k8s.io

sudo tee /etc/containerd/certs.d/registry.k8s.io/hosts.toml > /dev/null << 'EOF'
server = "https://registry.k8s.io"

[host."https://k8s.m.daocloud.io"]
  capabilities = ["pull", "resolve"]
  skip_verify = false
EOF

sudo systemctl restart containerd
```

### 4. NVIDIA Container Registry (nvcr.io)

**配置文件**: `/etc/containerd/certs.d/nvcr.io/hosts.toml`

```toml
server = "https://nvcr.io"

[host."https://nvcr.m.daocloud.io"]
  capabilities = ["pull", "resolve"]
  skip_verify = false
```

**手动配置**:
```bash
sudo mkdir -p /etc/containerd/certs.d/nvcr.io

sudo tee /etc/containerd/certs.d/nvcr.io/hosts.toml > /dev/null << 'EOF'
server = "https://nvcr.io"

[host."https://nvcr.m.daocloud.io"]
  capabilities = ["pull", "resolve"]
  skip_verify = false
EOF

sudo systemctl restart containerd
```

### 5. Quay.io

**配置文件**: `/etc/containerd/certs.d/quay.io/hosts.toml`

```toml
server = "https://quay.io"

[host."https://quay.m.daocloud.io"]
  capabilities = ["pull", "resolve"]
  skip_verify = false
```

---

## 批量配置方法

### 使用 Ansible 批量配置所有节点

创建配置脚本 `scripts/setup-mirrors.sh`:

```bash
#!/bin/bash
#
# 容器镜像加速配置脚本
# 用途: 配置 containerd 使用中国镜像源
#

set -e

GREEN='\033[0;32m'
NC='\033[0m'

echo "======================================"
echo "配置容器镜像加速"
echo "======================================"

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

# GCR
echo "配置 GCR 镜像..."
mkdir -p /etc/containerd/certs.d/gcr.io
cat > /etc/containerd/certs.d/gcr.io/hosts.toml << 'EOF'
server = "https://gcr.io"

[host."https://gcr.m.daocloud.io"]
  capabilities = ["pull", "resolve"]
  skip_verify = false
EOF

# Kubernetes Registry
echo "配置 Kubernetes Registry 镜像..."
mkdir -p /etc/containerd/certs.d/registry.k8s.io
cat > /etc/containerd/certs.d/registry.k8s.io/hosts.toml << 'EOF'
server = "https://registry.k8s.io"

[host."https://k8s.m.daocloud.io"]
  capabilities = ["pull", "resolve"]
  skip_verify = false
EOF

# NVCR
echo "配置 NVCR 镜像..."
mkdir -p /etc/containerd/certs.d/nvcr.io
cat > /etc/containerd/certs.d/nvcr.io/hosts.toml << 'EOF'
server = "https://nvcr.io"

[host."https://nvcr.m.daocloud.io"]
  capabilities = ["pull", "resolve"]
  skip_verify = false
EOF

# Quay.io
echo "配置 Quay.io 镜像..."
mkdir -p /etc/containerd/certs.d/quay.io
cat > /etc/containerd/certs.d/quay.io/hosts.toml << 'EOF'
server = "https://quay.io"

[host."https://quay.m.daocloud.io"]
  capabilities = ["pull", "resolve"]
  skip_verify = false
EOF

echo -e "${GREEN}✓ 镜像配置完成${NC}"
echo ""
echo "重启 containerd..."
systemctl restart containerd

echo -e "${GREEN}✓ 配置完成！${NC}"
echo ""
echo "测试拉取镜像:"
echo "  ctr -n k8s.io image pull docker.io/library/nginx:alpine"
```

**使用 Ansible 部署**:

```bash
# 复制脚本到所有节点
ansible -i inventory all -m copy -a "src=scripts/setup-mirrors.sh dest=/tmp/setup-mirrors.sh mode=0755"

# 在所有节点执行脚本
ansible -i inventory all -m shell -a "bash /tmp/setup-mirrors.sh"

# 验证配置
ansible -i inventory all -m shell -a "ls -la /etc/containerd/certs.d/"
```

### 单节点配置

```bash
# 下载并执行脚本
curl -fsSL https://raw.githubusercontent.com/YOUR_REPO/kubeop/main/scripts/setup-mirrors.sh | sudo bash
```

---

## 验证和测试

### 1. 验证配置文件

```bash
# 列出所有镜像配置
ls -la /etc/containerd/certs.d/

# 查看 Docker Hub 配置
cat /etc/containerd/certs.d/docker.io/hosts.toml
```

### 2. 测试镜像拉取

```bash
# 测试 Docker Hub
sudo ctr -n k8s.io image pull docker.io/library/nginx:alpine

# 测试 GCR
sudo ctr -n k8s.io image pull gcr.io/google-containers/pause:3.9

# 测试 Kubernetes Registry
sudo ctr -n k8s.io image pull registry.k8s.io/pause:3.9

# 测试 NVCR
sudo ctr -n k8s.io image pull nvcr.io/nvidia/cuda:12.2.0-base-ubuntu22.04
```

### 3. 查看镜像拉取日志

```bash
# 启用 containerd debug 日志
sudo journalctl -u containerd -f

# 在另一个终端拉取镜像
sudo ctr -n k8s.io image pull docker.io/library/nginx:alpine

# 日志中应该看到从镜像源拉取的记录
# 例如: level=info msg="pulling from host docker.m.daocloud.io"
```

### 4. 测试 Kubernetes Pod 拉取

创建测试 Pod:

```bash
kubectl run test-nginx --image=nginx:alpine --restart=Never

# 查看 Pod 状态
kubectl get pod test-nginx

# 查看事件
kubectl describe pod test-nginx | grep -A 5 Events

# 应该看到成功拉取镜像的事件
# Successfully pulled image "nginx:alpine" in 5.123s

# 清理
kubectl delete pod test-nginx
```

---

## 常见问题

### Q1: 配置后仍然拉取失败？

**可能原因**:
1. containerd 未重启
2. 镜像源暂时不可用
3. 配置文件格式错误

**解决方法**:
```bash
# 1. 重启 containerd
sudo systemctl restart containerd

# 2. 检查 containerd 状态
sudo systemctl status containerd

# 3. 查看 containerd 日志
sudo journalctl -u containerd -n 100

# 4. 验证配置文件格式
sudo containerd config dump | grep -A 10 registry
```

### Q2: 如何知道镜像从哪个源拉取？

**方法 1: 查看 containerd 日志**
```bash
sudo journalctl -u containerd -f | grep pull
```

**方法 2: 使用 crictl 拉取时观察输出**
```bash
sudo crictl pull --debug docker.io/library/nginx:alpine 2>&1 | grep -i host
```

### Q3: 多个镜像源的优先级如何？

containerd 按配置文件中的顺序尝试镜像源:
1. 第一个配置的镜像源优先级最高
2. 如果第一个失败，尝试第二个
3. 如果所有镜像源都失败，回退到原始仓库

**建议顺序**:
```toml
# 最快的镜像放在前面
[host."https://docker.m.daocloud.io"]    # 第一选择
[host."https://dockerproxy.com"]         # 备用 1
[host."https://docker.mirrors.sjtug.sjtu.edu.cn"]  # 备用 2
```

### Q4: 镜像源支持推送吗？

**不支持**。中国镜像服务通常只支持拉取 (pull)，不支持推送 (push)。

如果需要推送镜像，需要:
1. 使用原始仓库
2. 或者搭建自己的私有镜像仓库 (Harbor, Docker Registry)

### Q5: 配置会影响已有镜像吗？

**不会**。镜像加速配置只影响新拉取的镜像，已有镜像不受影响。

### Q6: 如何禁用镜像加速？

**方法 1: 删除配置文件**
```bash
sudo rm -rf /etc/containerd/certs.d/docker.io
sudo systemctl restart containerd
```

**方法 2: 注释掉镜像配置**
```bash
sudo vi /etc/containerd/certs.d/docker.io/hosts.toml
# 注释掉所有 [host.xxx] 部分
sudo systemctl restart containerd
```

### Q7: 镜像源会缓存多久？

不同镜像服务的缓存策略不同:
- DaoCloud: 实时同步 + 缓存
- DockerProxy: 按需缓存，保留 7-30 天
- SJTUG: 定期同步 + 缓存

**注意**: 最新的镜像 tag (如 `latest`) 可能有延迟。

---

## 配置检查清单

部署镜像加速后，使用以下清单验证:

```bash
# ✓ 1. 配置文件存在
ls /etc/containerd/certs.d/docker.io/hosts.toml
ls /etc/containerd/certs.d/gcr.io/hosts.toml
ls /etc/containerd/certs.d/registry.k8s.io/hosts.toml

# ✓ 2. containerd 运行正常
sudo systemctl is-active containerd

# ✓ 3. 测试拉取镜像
sudo ctr -n k8s.io image pull docker.io/library/alpine:latest

# ✓ 4. 查看镜像列表
sudo crictl images | grep alpine

# ✓ 5. 测试 Pod 拉取
kubectl run test --image=nginx:alpine --restart=Never
kubectl wait --for=condition=Ready pod/test --timeout=60s
kubectl delete pod test

# ✓ 6. 检查镜像拉取速度
time sudo ctr -n k8s.io image pull docker.io/library/nginx:latest
# 预期: < 30 秒 (取决于镜像大小和网络)
```

---

## 最佳实践

1. **配置多个镜像源**
   - 避免单点故障
   - 提高可用性

2. **定期测试镜像源可用性**
   - 镜像服务可能下线或变更
   - 定期验证配置有效性

3. **监控镜像拉取性能**
   - 记录拉取时间
   - 发现性能问题

4. **考虑搭建私有镜像仓库**
   - 对于生产环境
   - 提高可控性和稳定性

5. **镜像缓存策略**
   - 定期拉取常用镜像到本地
   - 减少实时拉取需求

---

## 总结

配置镜像加速可以显著提升 Kubernetes 集群在中国地区的镜像拉取速度和成功率。

**关键配置**:
- Docker Hub: `docker.m.daocloud.io`
- GCR: `gcr.m.daocloud.io`
- Kubernetes: `k8s.m.daocloud.io`
- NVCR: `nvcr.m.daocloud.io`

**配置位置**:
- `/etc/containerd/certs.d/<registry>/hosts.toml`

**生效方式**:
- `systemctl restart containerd`

遵循本指南配置镜像加速，可以解决镜像拉取速度慢的问题，提升集群部署和运维效率。
