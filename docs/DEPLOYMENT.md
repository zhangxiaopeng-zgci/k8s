# Kubernetes 集群部署文档

## 目录

- [环境说明](#环境说明)
- [部署架构](#部署架构)
- [阶段一: 单 Master 集群部署](#阶段一-单-master-集群部署)
- [阶段二: 扩展到 3 Master 高可用](#阶段二-扩展到-3-master-高可用)
- [节点扩展](#节点扩展)
- [GPU 节点部署和管理](#gpu-节点部署和管理)
- [常见问题](#常见问题)

---

## 环境说明

### 硬件配置
- **CPU**: 28 cores
- **内存**: 16GB (可扩展)
- **存储**: 1TB SSD
- **GPU**: 8GB 独立显卡

### 软件配置
- **操作系统**: Ubuntu 24.04 LTS
- **Kubernetes**: v1.34.2
- **容器运行时**: containerd 2.1.5
- **网络插件**: Calico v3.31.1 (IPIP 模式)
- **网络模式**: IPv4 单栈

### 节点规划
- **子网**: 10.100.6.0/24 (DHCP)
- **mDNS**: 使用 `.local` 域名访问节点

#### 阶段一 (当前)
- 1 x Master 节点: `k8s-master01.local`
- 3 x Worker 节点: `k8s-node01.local`, `k8s-node02.local`, `k8s-node03.local`

#### 阶段二 (未来)
- 3 x Master 节点: `k8s-master01.local`, `k8s-master02.local`, `k8s-master03.local`
- N x Worker 节点: 按需扩展

---

## 部署架构

### 架构演进策略

```
阶段一: 单 Master 集群
┌─────────────────────────────────────────┐
│  k8s-master01.local                     │
│  - etcd                                 │
│  - kube-apiserver                       │
│  - kube-controller-manager              │
│  - kube-scheduler                       │
└─────────────────────────────────────────┘
              │
              │ API Server (6443)
              │
    ┌─────────┴─────────┬─────────┐
    │                   │         │
┌───▼────┐         ┌───▼────┐   ┌▼────────┐
│ node01 │         │ node02 │   │ node03  │
│ + GPU  │         │ + GPU  │   │ + GPU   │
└────────┘         └────────┘   └─────────┘
```

```
阶段二: 3 Master 高可用集群
┌────────────────────────────────────────────────┐
│  HAProxy + Keepalived (VIP: 10.100.6.200)     │
└────────────────────────────────────────────────┘
                    │
        ┌───────────┼───────────┐
        │           │           │
┌───────▼──────┐ ┌──▼──────┐ ┌─▼─────────┐
│  master01    │ │ master02│ │ master03  │
│  + etcd      │ │ + etcd  │ │ + etcd    │
│  + apiserver │ │ +apisvr │ │ + apisvr  │
└──────────────┘ └─────────┘ └───────────┘
                    │
          ┌─────────┴──────────┬─────────┐
          │                    │         │
      ┌───▼────┐         ┌────▼───┐   ┌─▼───────┐
      │ node01 │         │ node02 │   │ node03  │
      │ + GPU  │         │ + GPU  │   │ + GPU   │
      └────────┘         └────────┘   └─────────┘
```

---

## 阶段一: 单 Master 集群部署

### 1. 准备工作

#### 1.1 安装 Ansible 控制端

在部署机器上执行：

```bash
# 安装 Python 依赖
pip3 install "ansible>=7.0.0,<10.0.0" -i https://mirrors.ustc.edu.cn/pypi/web/simple
pip3 install "netaddr>=0.10.1" -i https://mirrors.ustc.edu.cn/pypi/web/simple
```

#### 1.2 配置 SSH 免密登录

```bash
# 生成 SSH 密钥 (如果没有)
ssh-keygen -t rsa -b 4096

# 将公钥复制到所有节点
ssh-copy-id k8s-master01.local
ssh-copy-id k8s-node01.local
ssh-copy-id k8s-node02.local
ssh-copy-id k8s-node03.local

# 验证免密登录
ssh k8s-master01.local "hostname"
```

#### 1.3 执行部署前检查

```bash
cd /home/ubuntu/kubeop
bash scripts/pre-install-check.sh
```

确保所有检查项通过。

### 2. 节点初始化

#### 2.1 检查磁盘空间

```bash
# 检查所有节点的磁盘情况
bash scripts/setup-disk.sh
```

#### 2.2 挂载数据盘

如果磁盘未完全利用，需要先挂载数据盘：

**普通 SSD/HDD:**
```bash
ansible-playbook fdisk.yml -i inventory -e "disk=sdb dir=/data"
```

**NVME 磁盘:**
```bash
ansible-playbook fdisk.yml -i inventory -e "disk=nvme0n1 dir=/data num=p1"
```

**注意**: 此操作会格式化指定磁盘！请确保磁盘无重要数据。

#### 2.3 安装 GPU 驱动

在所有 GPU 节点上安装 NVIDIA 驱动：

```bash
# 方式1: 使用脚本在各节点上手动安装
# 在每个 GPU 节点上执行:
sudo bash scripts/install-nvidia-driver.sh

# 方式2: 使用 Ansible 批量安装
ansible worker -i inventory -m script -a "scripts/install-nvidia-driver.sh"
```

重启节点后验证：

```bash
ansible worker -i inventory -m shell -a "nvidia-smi"
```

### 3. 下载离线安装包

```bash
# 下载所有必要的二进制包和镜像
ansible-playbook download.yml

# 下载位置: /data/mirrors/k8s
```

**注意**:
- 需要能访问 Internet
- 下载时间取决于网络速度，大约需要 10-30 分钟

### 4. 部署集群

```bash
# 部署完整集群 (包含 etcd, master, worker)
ansible-playbook cluster.yml -i inventory

# 单 Master 模式不需要 haproxy，会自动跳过
```

**部署时间**: 约 15-30 分钟

### 5. 验证集群

```bash
# 在 master 节点上执行
ssh k8s-master01.local

# 检查节点状态
kubectl get nodes -o wide

# 检查系统 Pod
kubectl get pods -n kube-system

# 检查 GPU 节点
kubectl describe node k8s-node01 | grep -i gpu

# 检查 etcd 健康状态
etcdctl endpoint health \
  --cacert=/etc/etcd/pki/etcd-ca.pem \
  --cert=/etc/etcd/pki/etcd-healthcheck-client.pem \
  --key=/etc/etcd/pki/etcd-healthcheck-client.key \
  --endpoints=https://k8s-master01.local:2379
```

**预期结果**:
- 所有节点状态为 `Ready`
- 所有系统 Pod 运行正常
- GPU 节点显示 `nvidia.com/gpu: 1`

### 6. 配置 kubectl 访问

从 master 节点复制 kubeconfig 到本地：

```bash
# 在部署机器上执行
mkdir -p ~/.kube
scp k8s-master01.local:/root/.kube/config ~/.kube/config

# 如果使用 mDNS，需要确保本地可以解析 .local 域名
kubectl get nodes
```

---

## 阶段二: 扩展到 3 Master 高可用

### 前提条件

- 阶段一集群运行正常
- 准备好 2 台新的 master 节点机器
- 规划好 VIP 地址 (例如: 10.100.6.200)

### 1. 准备新节点

在新的 master 节点上执行初始化：

```bash
# 配置主机名
sudo hostnamectl set-hostname k8s-master02  # 或 k8s-master03

# 配置 SSH 免密登录
ssh-copy-id k8s-master02.local
ssh-copy-id k8s-master03.local

# 挂载数据盘
ansible-playbook fdisk.yml -i inventory -l k8s-master02.local -e "disk=sdb dir=/data"
ansible-playbook fdisk.yml -i inventory -l k8s-master03.local -e "disk=sdb dir=/data"
```

### 2. 更新配置文件

#### 2.1 修改 `inventory` 文件

取消注释以下部分：

```ini
[etcd]
k8s-master01.local hostname=k8s-master01
k8s-master02.local hostname=k8s-master02
k8s-master03.local hostname=k8s-master03

[haproxy]
k8s-master01.local hostname=k8s-master01 type=MASTER priority=100
k8s-master02.local hostname=k8s-master02 type=BACKUP priority=90
k8s-master03.local hostname=k8s-master03 type=BACKUP priority=80

[master]
k8s-master01.local hostname=k8s-master01
k8s-master02.local hostname=k8s-master02
k8s-master03.local hostname=k8s-master03
```

#### 2.2 修改 `group_vars/all.yml`

更新负载均衡配置：

```yaml
loadbalance:
  ip: 10.100.6.200  # VIP 地址
  port: 6443
```

**注意**: 需要确保 VIP 地址在同一子网内且未被占用。

### 3. 扩展 etcd 集群

```bash
# 生成新节点证书
ansible-playbook cluster.yml -i inventory -t cert

# 初始化新节点
ansible-playbook cluster.yml -i inventory -l k8s-master02.local -t verify,init
ansible-playbook cluster.yml -i inventory -l k8s-master03.local -t verify,init

# 扩展 etcd (在新节点上安装 etcd)
ansible-playbook cluster.yml -i inventory -l k8s-master02.local -t etcd
ansible-playbook cluster.yml -i inventory -l k8s-master03.local -t etcd
```

验证 etcd 集群：

```bash
etcdctl member list \
  --cacert=/etc/etcd/pki/etcd-ca.pem \
  --cert=/etc/etcd/pki/etcd-healthcheck-client.pem \
  --key=/etc/etcd/pki/etcd-healthcheck-client.key \
  --endpoints=https://k8s-master01.local:2379,https://k8s-master02.local:2379,https://k8s-master03.local:2379
```

### 4. 扩展 Master 节点

```bash
# 在新 master 节点上部署控制平面组件
ansible-playbook cluster.yml -i inventory -l k8s-master02.local -t master,containerd,worker --skip-tags=bootstrap,create_worker_label
ansible-playbook cluster.yml -i inventory -l k8s-master03.local -t master,containerd,worker --skip-tags=bootstrap,create_worker_label
```

### 5. 部署 HAProxy + Keepalived

```bash
# 在所有 master 节点上部署 HAProxy 和 Keepalived
ansible-playbook cluster.yml -i inventory -t haproxy,keepalived
```

验证 VIP：

```bash
# 检查 VIP 是否在 master01 上 (MASTER)
ssh k8s-master01.local "ip addr show | grep 10.100.6.200"

# 测试 API Server 通过 VIP 访问
curl -k https://10.100.6.200:6443/healthz
```

### 6. 更新 Worker 节点配置

```bash
# 更新所有 worker 节点的 kubeconfig，指向 VIP
ansible-playbook cluster.yml -i inventory -l worker -t dis_worker_config

# 重启 kubelet
ansible worker -i inventory -m systemd -a "name=kubelet state=restarted"
```

### 7. 验证高可用

```bash
# 检查所有 master 节点状态
kubectl get nodes

# 模拟 master01 故障
ssh k8s-master01.local "sudo systemctl stop kube-apiserver"

# 检查 VIP 是否漂移到 master02
ssh k8s-master02.local "ip addr show | grep 10.100.6.200"

# 验证集群仍可访问
kubectl get nodes

# 恢复 master01
ssh k8s-master01.local "sudo systemctl start kube-apiserver"
```

---

## 节点扩展

### 扩展 Worker 节点

#### 1. 准备新节点

```bash
# 配置主机名
sudo hostnamectl set-hostname k8s-node04

# 配置 SSH 免密登录
ssh-copy-id k8s-node04.local

# 挂载数据盘
ansible-playbook fdisk.yml -i inventory -l k8s-node04.local -e "disk=sdb dir=/data"
```

#### 2. 更新 inventory

在 `[worker]` 组添加新节点：

```ini
[worker]
k8s-node01.local hostname=k8s-node01 gpu=true
k8s-node02.local hostname=k8s-node02 gpu=true
k8s-node03.local hostname=k8s-node03 gpu=true
k8s-node04.local hostname=k8s-node04 gpu=false  # 新节点
```

#### 3. 执行扩展

```bash
# 生成节点证书
ansible-playbook cluster.yml -i inventory -t cert

# 初始化节点
ansible-playbook cluster.yml -i inventory -l k8s-node04.local -t verify,init

# 部署 worker 组件
ansible-playbook cluster.yml -i inventory -l k8s-node04.local -t containerd,worker --skip-tags=bootstrap,create_master_label
```

#### 4. 验证

```bash
kubectl get nodes
kubectl describe node k8s-node04
```

---

## 集群管理

### 升级 Kubernetes 版本

#### 1. 更新配置

编辑 `group_vars/all.yml`，修改版本：

```yaml
kubernetes:
  version: v1.35.0  # 新版本
```

#### 2. 下载新版本安装包

```bash
ansible-playbook download.yml
```

#### 3. 逐个升级节点

**升级 Master 节点**:

```bash
# 选择一个 master 节点 (例如 master01)
NODE_IP=k8s-master01.local

# 安装新版本组件
ansible-playbook cluster.yml -i inventory -l $NODE_IP -t install_kubectl,install_master,install_worker

# 更新配置
ansible-playbook cluster.yml -i inventory -l $NODE_IP -t dis_master_config,dis_worker_config

# 清空节点
kubectl drain $NODE_IP --ignore-daemonsets --force

# 升级 containerd (可选)
ansible-playbook cluster.yml -i inventory -l $NODE_IP -t install_runc,install_cni,install_containerd,install_critools,containerd_config

# 重启服务
ansible-playbook cluster.yml -i inventory -l $NODE_IP -t restart_apiserver,restart_controller,restart_scheduler,restart_kubelet,restart_proxy,healthcheck

# 恢复调度
kubectl uncordon $NODE_IP
```

**重复上述步骤升级其他 master 节点和 worker 节点。**

### 证书轮换

集群证书默认有效期 10 年，如需轮换：

```bash
# 1. 备份证书目录
ansible all -i inventory -m shell -a "cp -r /opt/certs /opt/certs.backup"

# 2. 删除旧证书，保留 token, sa.pub, sa.key
ansible all -i inventory -m shell -a "cd /opt/certs && ls | grep -v -E 'token|sa.pub|sa.key' | xargs rm -f"

# 3. 重新生成并分发证书
ansible-playbook cluster.yml -i inventory -t cert,dis_certs

# 4. 逐个重启节点 (参考升级流程)
```

### 集群备份

#### 备份 etcd

```bash
# 在任一 etcd 节点执行
ETCDCTL_API=3 etcdctl snapshot save /data/backup/etcd-snapshot-$(date +%Y%m%d-%H%M%S).db \
  --cacert=/etc/etcd/pki/etcd-ca.pem \
  --cert=/etc/etcd/pki/etcd-healthcheck-client.pem \
  --key=/etc/etcd/pki/etcd-healthcheck-client.key \
  --endpoints=https://k8s-master01.local:2379
```

#### 恢复 etcd

```bash
# 停止 etcd 服务
ansible etcd -i inventory -m systemd -a "name=etcd state=stopped"

# 恢复快照 (在所有 etcd 节点)
ETCDCTL_API=3 etcdctl snapshot restore /data/backup/etcd-snapshot.db \
  --data-dir=/var/lib/etcd-restore

# 替换数据目录
mv /var/lib/etcd /var/lib/etcd.old
mv /var/lib/etcd-restore /var/lib/etcd

# 启动 etcd
ansible etcd -i inventory -m systemd -a "name=etcd state=started"
```

### 集群清理

**删除特定节点**:

```bash
# 从集群中删除节点
kubectl drain k8s-node04.local --ignore-daemonsets --force --delete-emptydir-data
kubectl delete node k8s-node04

# 清理节点上的 Kubernetes 组件
ansible-playbook reset.yml -i inventory -l k8s-node04.local -e "flush_iptables=true"
```

**完全清理集群**:

```bash
# ⚠️  警告: 此操作会删除所有数据！
ansible-playbook reset.yml -i inventory -e "flush_iptables=true"
```

---

## 常见问题

### Q1: mDNS 域名无法解析

**问题**: 部署机器无法解析 `.local` 域名

**解决**:

```bash
# Ubuntu/Debian 安装 avahi
sudo apt install avahi-daemon avahi-utils

# 测试解析
avahi-browse -a -t
ping k8s-master01.local
```

### Q2: Calico Pod 一直 Pending

**问题**: Calico 网络插件 Pod 无法启动

**排查**:

```bash
# 检查网卡配置
ansible all -i inventory -m shell -a "ip addr show"

# 确认 group_vars/all.yml 中的网卡配置正确
# calico.ip_autodetection_method: interface=eth.*
```

### Q3: GPU 节点未识别 GPU

**问题**: `kubectl describe node` 不显示 GPU 资源

**排查**:

```bash
# 检查驱动
ansible worker -i inventory -m shell -a "nvidia-smi"

# 检查 nvidia-device-plugin Pod
kubectl get pods -n kube-system | grep nvidia

# 重启 nvidia-device-plugin
kubectl delete pod -n kube-system -l name=nvidia-device-plugin-ds
```

### Q4: HAProxy VIP 无法漂移

**问题**: Master 节点故障后 VIP 不漂移

**排查**:

```bash
# 检查 keepalived 状态
ansible haproxy -i inventory -m shell -a "systemctl status keepalived"

# 查看日志
ansible haproxy -i inventory -m shell -a "journalctl -u keepalived -n 50"

# 检查防火墙是否允许 VRRP 协议
ansible haproxy -i inventory -m shell -a "iptables -L | grep -i vrrp"
```

### Q5: DHCP IP 变化导致集群故障

**问题**: 节点 IP 改变后集群无法访问

**解决方案**:

1. **推荐**: 配置 DHCP 保留，为每个节点绑定固定 IP
2. **临时**: 使用 mDNS + 域名方式部署 (当前方案)
3. **最佳**: 迁移到静态 IP 配置

---

## 监控和日志

### 查看集群日志

```bash
# Master 组件日志
journalctl -u kube-apiserver -f
journalctl -u kube-controller-manager -f
journalctl -u kube-scheduler -f

# Worker 组件日志
journalctl -u kubelet -f
journalctl -u kube-proxy -f

# etcd 日志
journalctl -u etcd -f

# Containerd 日志
journalctl -u containerd -f
```

### 部署 Prometheus + Grafana (可选)

参考项目文档部署监控方案，实现集群性能监控和告警。

---

## GPU 节点部署和管理

### GPU 节点配置要点

本项目在实际部署过程中积累了大量 GPU 节点配置经验，以下是关键要点。

#### 1. Secure Boot 必须禁用

**问题**: NVIDIA 驱动是第三方内核模块，Secure Boot 会阻止加载。

**解决**: 在所有 GPU 节点的 BIOS 中禁用 Secure Boot

```bash
# 验证 Secure Boot 状态
mokutil --sb-state
# 预期输出: SecureBoot disabled
```

**详细步骤**: 参考 `docs/GPU-TROUBLESHOOTING.md`

#### 2. Master 和 Worker 运行时配置差异

**关键发现**: Master 节点和 GPU Worker 节点的 containerd 运行时配置必须区分。

| 节点类型 | 默认运行时 | 原因 |
|---------|-----------|------|
| Master | `runc` | 不运行 GPU 工作负载，无需 NVIDIA 运行时 |
| GPU Worker | `nvidia` | 需要访问 GPU 硬件 |

**错误配置的影响**: 如果 Master 节点配置为 `nvidia` 运行时但未安装 nvidia-container-runtime，会导致 kubelet 启动失败，节点进入 NotReady 状态。

**正确配置方法**:
```bash
# Master 节点
grep default_runtime_name /etc/containerd/config.toml
# 输出: default_runtime_name = "runc"

# GPU Worker 节点
grep default_runtime_name /etc/containerd/config.toml
# 输出: default_runtime_name = "nvidia"
```

**详细说明**: 参考 `docs/RUNTIME-CONFIG.md`

#### 3. 中国镜像加速配置

**问题**: 从海外仓库拉取镜像速度极慢或超时。

**解决**: 配置 containerd 使用中国镜像源

```bash
# 使用项目提供的脚本
bash scripts/setup-mirrors.sh

# 或批量配置所有节点
ansible -i inventory all -m copy -a "src=scripts/setup-mirrors.sh dest=/tmp/setup-mirrors.sh mode=0755"
ansible -i inventory all -m shell -a "bash /tmp/setup-mirrors.sh"
```

**已配置的镜像源**:
- Docker Hub → `docker.m.daocloud.io`
- GCR → `gcr.m.daocloud.io`
- Kubernetes → `k8s.m.daocloud.io`
- NVCR → `nvcr.m.daocloud.io`

**详细配置**: 参考 `docs/CHINA-MIRRORS.md`

#### 4. Ansible Python 解释器警告

**问题**: Ansible 运行时出现 Python 解释器警告。

**解决**: 在 `inventory` 文件中显式指定 Python 解释器

```ini
[all:vars]
ansible_python_interpreter=/usr/bin/python3
```

### GPU 节点部署流程

完整的 GPU Worker 节点部署流程：

```bash
# 1. 禁用 Secure Boot (在 BIOS 中)

# 2. 安装 NVIDIA 驱动
ansible -i inventory <NODE_IP> -m copy -a "src=scripts/install-nvidia-driver.sh dest=/tmp/install-nvidia-driver.sh mode=0755"
ansible -i inventory <NODE_IP> -m shell -a "bash /tmp/install-nvidia-driver.sh"
ansible -i inventory <NODE_IP> -m reboot

# 3. 安装 nvidia-container-toolkit
ansible -i inventory <NODE_IP> -m shell -a "curl -fsSL https://nvidia.github.io/libnvidia-container/gpgkey | gpg --dearmor -o /usr/share/keyrings/nvidia-container-toolkit-keyring.gpg"
ansible -i inventory <NODE_IP> -m shell -a "curl -s -L https://nvidia.github.io/libnvidia-container/stable/deb/nvidia-container-toolkit.list | sed 's#deb https://#deb [signed-by=/usr/share/keyrings/nvidia-container-toolkit-keyring.gpg] https://#g' > /etc/apt/sources.list.d/nvidia-container-toolkit.list"
ansible -i inventory <NODE_IP> -m shell -a "apt-get update && apt-get install -y nvidia-container-toolkit"

# 4. 配置 containerd NVIDIA 运行时
ansible -i inventory <NODE_IP> -m shell -a "nvidia-ctk runtime configure --runtime=containerd"
ansible -i inventory <NODE_IP> -m shell -a "sed -i 's/default_runtime_name = \"runc\"/default_runtime_name = \"nvidia\"/g' /etc/containerd/config.toml"
ansible -i inventory <NODE_IP> -m systemd -a "name=containerd state=restarted"

# 5. 配置镜像加速（可选但推荐）
ansible -i inventory <NODE_IP> -m copy -a "src=scripts/setup-mirrors.sh dest=/tmp/setup-mirrors.sh mode=0755"
ansible -i inventory <NODE_IP> -m shell -a "bash /tmp/setup-mirrors.sh"

# 6. 加入集群（使用 Ansible Playbook）
# 编辑 inventory，添加节点到 [worker] 组并标记 gpu=true
ansible-playbook cluster.yml -i inventory -t cert
ansible-playbook cluster.yml -i inventory -l <NODE_IP> -t verify,init
ansible-playbook cluster.yml -i inventory -l <NODE_IP> -t containerd,worker --skip-tags=bootstrap,create_master_label

# 7. 验证
kubectl get nodes
kubectl get node <NODE_NAME> -o jsonpath='{.status.allocatable.nvidia\.com/gpu}'
```

**详细操作手册**: 参考 `docs/GPU-NODE-OPS.md`

### GPU 节点故障排查

#### 常见问题快速索引

| 问题 | 快速诊断 | 参考文档 |
|------|---------|---------|
| Master 节点 NotReady | `journalctl -u kubelet -n 50 \| grep error` | GPU-TROUBLESHOOTING.md #1 |
| GPU 驱动无法加载 | `mokutil --sb-state` | GPU-TROUBLESHOOTING.md #2 |
| GPU 资源未识别 | `kubectl get pods -n kube-system \| grep nvidia` | GPU-TROUBLESHOOTING.md #3 |
| 镜像拉取超时 | `kubectl describe pod <POD> \| grep -i pull` | GPU-TROUBLESHOOTING.md #4 |
| Ansible Python 警告 | `grep ansible_python_interpreter inventory` | GPU-TROUBLESHOOTING.md #5 |

**完整故障排查指南**: 参考 `docs/GPU-TROUBLESHOOTING.md`

### 实际部署案例

本项目当前运行的集群配置：

**集群信息**:
- 5 个节点 (1 master + 4 workers)
- Ubuntu 24.04 LTS
- Kubernetes v1.34.2
- containerd 2.1.5
- Calico v3.31.1

**GPU 配置**:
- 4 x NVIDIA GeForce RTX 4060 Ti (8GB)
- NVIDIA Driver v580.95.05
- CUDA 13.0
- nvidia-container-toolkit v1.18.0
- nvidia-device-plugin v0.17.0

**节点状态**:
```
NODE           STATUS   GPU      CPU   MEMORY
k8s-master01   Ready    <none>   28    15535744Ki
k8s-node01     Ready    1        28    15535740Ki
k8s-node02     Ready    1        28    15535740Ki
k8s-node03     Ready    1        28    15535740Ki
k8s-node04     Ready    1        28    15535748Ki
```

**部署经验总结**:
1. 所有 GPU 节点必须禁用 Secure Boot
2. Master 节点使用 runc，Worker 节点使用 nvidia 运行时
3. 配置镜像加速可显著提升部署速度
4. inventory 文件需显式指定 Python 解释器
5. nvidia-device-plugin 会自动部署到标记 gpu=true 的节点

### 相关文档

本次部署积累的所有经验已整理为以下文档：

| 文档 | 用途 |
|------|------|
| `docs/GPU-TROUBLESHOOTING.md` | GPU 节点故障排除完整指南 |
| `docs/RUNTIME-CONFIG.md` | Master/Worker 节点运行时配置差异说明 |
| `docs/CHINA-MIRRORS.md` | 中国镜像加速配置指南 |
| `docs/GPU-NODE-OPS.md` | GPU 节点运维操作手册 |
| `scripts/setup-mirrors.sh` | 镜像加速自动配置脚本 |
| `scripts/install-nvidia-driver.sh` | NVIDIA 驱动安装脚本 |

---

## 总结

本部署方案采用二进制方式安装 Kubernetes，具有以下优势:

- ✅ 完全可控的安装过程
- ✅ 支持离线部署
- ✅ 分阶段扩展架构
- ✅ 便于升级和维护
- ✅ 支持 GPU 工作负载
- ✅ 高可用架构

遵循本文档的步骤，可以实现安全、可靠、可扩展的生产级 Kubernetes 集群部署。
