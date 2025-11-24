# Kubernetes 集群快速部署指南

本指南提供最快速的部署路径，适合急于上手的用户。详细说明请参考 `docs/DEPLOYMENT.md`。

## 环境要求

- ✅ 4 台 Ubuntu 24.04 服务器 (1 master + 3 workers)
- ✅ 每台: 28 cores, 16GB RAM, 1TB SSD, 8GB GPU
- ✅ 同一子网 (10.100.6.0/24)
- ✅ mDNS 配置完成 (可通过 .local 域名访问)

## 节点规划

| 主机名 | mDNS 域名 | 角色 | GPU |
|--------|-----------|------|-----|
| k8s-master01 | k8s-master01.local | Master + etcd | - |
| k8s-node01 | k8s-node01.local | Worker | ✓ |
| k8s-node02 | k8s-node02.local | Worker | ✓ |
| k8s-node03 | k8s-node03.local | Worker | ✓ |

## 部署步骤

### 1. 准备控制端 (部署机器)

```bash
# 安装 Ansible
pip3 install "ansible>=7.0.0,<10.0.0" -i https://mirrors.ustc.edu.cn/pypi/web/simple
pip3 install "netaddr>=0.10.1" -i https://mirrors.ustc.edu.cn/pypi/web/simple

# 克隆项目 (如果还没有)
cd /home/ubuntu/kubeop
```

### 2. 配置 SSH 免密登录

```bash
# 生成密钥 (如果还没有)
ssh-keygen -t rsa -b 4096

# 复制公钥到所有节点
ssh-copy-id k8s-master01.local
ssh-copy-id k8s-node01.local
ssh-copy-id k8s-node02.local
ssh-copy-id k8s-node03.local

# 验证
ssh k8s-master01.local "hostname"
```

### 3. 执行部署前检查

```bash
bash scripts/pre-install-check.sh
```

确保所有检查通过后继续。

### 4. 更新配置文件

检查并根据实际情况更新以下文件：

**`inventory`** - 确认节点信息:
```ini
[etcd]
k8s-master01.local hostname=k8s-master01

[master]
k8s-master01.local hostname=k8s-master01

[worker]
k8s-node01.local hostname=k8s-node01 gpu=true
k8s-node02.local hostname=k8s-node02 gpu=true
k8s-node03.local hostname=k8s-node03 gpu=true
```

**`group_vars/all.yml`** - 关键配置检查:
```yaml
kubernetes:
  ipv4_stack: true          # IPv4 单栈
  ipv6_stack: false         # 关闭 IPv6

loadbalance:
  ip: k8s-master01.local    # 单 master 使用 master01 域名
  port: 6443

network_plugin: calico      # 使用 Calico 网络插件

nvidia_device_plugin:
  enabled: true             # 启用 GPU 支持
```

### 5. 安装 GPU 驱动

在所有 GPU 节点上安装 NVIDIA 驱动：

**方式 1: 批量安装**
```bash
# 将脚本复制到所有 worker 节点
ansible worker -i inventory -m copy -a "src=scripts/install-nvidia-driver.sh dest=/tmp/install-nvidia-driver.sh mode=0755"

# 在每个节点上手动执行 (需要重启)
# 逐个节点 SSH 登录后执行:
# sudo bash /tmp/install-nvidia-driver.sh
```

**方式 2: 手动安装**
```bash
# 在每个 GPU 节点上执行
sudo apt update
sudo ubuntu-drivers autoinstall
sudo reboot

# 重启后验证
nvidia-smi
```

### 6. 挂载数据盘 (可选)

如果磁盘未完全利用，执行：

```bash
# 检查磁盘
bash scripts/setup-disk.sh

# 挂载数据盘 (⚠️  会格式化磁盘)
ansible-playbook fdisk.yml -i inventory -e "disk=sdb dir=/data"

# 如果是 NVME 磁盘
ansible-playbook fdisk.yml -i inventory -e "disk=nvme0n1 dir=/data num=p1"
```

### 7. 下载离线安装包

```bash
ansible-playbook download.yml
```

**注意**: 需要 Internet 连接，预计耗时 10-30 分钟。

### 8. 部署集群

```bash
ansible-playbook cluster.yml -i inventory
```

**预计耗时**: 15-30 分钟

### 9. 验证部署

```bash
# 方式 1: SSH 到 master 节点
ssh k8s-master01.local

kubectl get nodes -o wide
# 预期: 4 个节点全部 Ready

kubectl get pods -n kube-system
# 预期: 所有 Pod 运行正常

kubectl describe node k8s-node01 | grep -i gpu
# 预期: nvidia.com/gpu: 1

# 方式 2: 配置本地 kubectl
mkdir -p ~/.kube
scp k8s-master01.local:/root/.kube/config ~/.kube/config

kubectl get nodes
```

### 10. 测试 GPU 工作负载

```bash
# 创建测试 Pod
kubectl run gpu-test --rm -it --restart=Never --image=nvidia/cuda:11.8.0-base-ubuntu22.04 -- nvidia-smi

# 预期输出: GPU 信息
```

## 部署成功！

现在你已经拥有一个运行中的 Kubernetes 集群：

- ✅ 1 Master 节点
- ✅ 3 Worker 节点 (带 GPU 支持)
- ✅ Calico 网络
- ✅ CoreDNS
- ✅ Metrics Server
- ✅ NVIDIA Device Plugin

## 后续步骤

### 扩展到 3 Master 高可用

准备好后参考 `docs/DEPLOYMENT.md` - "阶段二: 扩展到 3 Master 高可用"

### 添加更多 Worker 节点

参考 `docs/DEPLOYMENT.md` - "节点扩展" 章节

### 部署应用

```bash
# 示例: 部署一个 nginx
kubectl create deployment nginx --image=nginx
kubectl expose deployment nginx --port=80 --type=NodePort
kubectl get svc nginx
```

### 访问 Dashboard (可选)

```bash
# 部署 Kubernetes Dashboard
kubectl apply -f https://raw.githubusercontent.com/kubernetes/dashboard/v2.7.0/aio/deploy/recommended.yaml

# 创建访问令牌
kubectl -n kubernetes-dashboard create token admin-user
```

## 常见问题

### Q: 节点无法 ping 通

检查 mDNS 服务:
```bash
sudo systemctl status avahi-daemon
avahi-browse -a -t
```

### Q: GPU 节点没有 GPU 资源

检查驱动和 device plugin:
```bash
ansible worker -i inventory -m shell -a "nvidia-smi"
kubectl get pods -n kube-system | grep nvidia
```

### Q: Calico Pod 一直 Pending

检查网卡配置是否匹配 `group_vars/all.yml` 中的:
```bash
ansible all -i inventory -m shell -a "ip addr show"
```

### Q: 想要重新部署

完全清理集群:
```bash
ansible-playbook reset.yml -i inventory -e "flush_iptables=true"
```

## 获取帮助

- 详细文档: `docs/DEPLOYMENT.md`
- 项目说明: `CLAUDE.md`
- 原始文档: `README.md`
- 问题反馈: https://github.com/kubeop/k8s/issues

---

**祝您部署成功！** 🚀
