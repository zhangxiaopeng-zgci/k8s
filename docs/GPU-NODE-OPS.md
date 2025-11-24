# GPU 节点运维手册

本文档提供 GPU 节点的完整运维操作指南，包括添加、配置、监控、故障排查等操作流程。

## 目录

- [新增 GPU 节点](#新增-gpu-节点)
- [GPU 节点健康检查](#gpu-节点健康检查)
- [GPU 资源监控](#gpu-资源监控)
- [GPU 驱动升级](#gpu-驱动升级)
- [GPU 节点维护](#gpu-节点维护)
- [常见运维场景](#常见运维场景)

---

## 新增 GPU 节点

### 前置条件

在将节点加入集群前，确认以下条件满足：

- ✅ 硬件已安装 NVIDIA GPU 卡
- ✅ 操作系统为 Ubuntu 24.04 LTS（或项目支持的版本）
- ✅ 节点网络配置正确，可以访问 Master 节点
- ✅ 节点已配置 SSH 免密访问

### 步骤 1: BIOS 配置

**操作**: 禁用 Secure Boot

```bash
# 1. 关闭节点
sudo shutdown -h now

# 2. 进入 BIOS 设置（通常按 F2/F12/DEL 键）
# 3. 导航到: Security → Secure Boot
# 4. 设置为: Disabled
# 5. 保存并退出 (F10)
```

**验证**:
```bash
# 重启后验证 Secure Boot 状态
mokutil --sb-state
# 预期输出: SecureBoot disabled
```

### 步骤 2: 安装 NVIDIA 驱动

**自动安装**（使用项目脚本）:
```bash
# 在控制节点执行
ansible -i inventory <NEW_NODE_IP> -m copy -a "src=scripts/install-nvidia-driver.sh dest=/tmp/install-nvidia-driver.sh mode=0755"
ansible -i inventory <NEW_NODE_IP> -m shell -a "bash /tmp/install-nvidia-driver.sh"

# 重启节点
ansible -i inventory <NEW_NODE_IP> -m reboot -a "reboot_timeout=600"

# 等待节点重启完成
sleep 60

# 验证驱动
ansible -i inventory <NEW_NODE_IP> -m shell -a "nvidia-smi"
```

**手动安装**（在节点上直接操作）:
```bash
# SSH 登录到节点
ssh <NEW_NODE_IP>

# 更新包索引
sudo apt-get update

# 安装 NVIDIA 驱动 (推荐 v580+)
sudo apt-get install -y nvidia-driver-580

# 重启
sudo reboot

# 重启后验证
nvidia-smi
```

**预期输出**:
```
+-----------------------------------------------------------------------------------------+
| NVIDIA-SMI 580.95.05              Driver Version: 580.95.05      CUDA Version: 13.0     |
|-----------------------------------------+------------------------+----------------------+
| GPU  Name                 Persistence-M | Bus-Id          Disp.A | Volatile Uncorr. ECC |
| Fan  Temp   Perf          Pwr:Usage/Cap |           Memory-Usage | GPU-Util  Compute M. |
|                                         |                        |               MIG M. |
|=========================================+========================+======================|
|   0  NVIDIA GeForce RTX 4060 Ti     Off |   00000000:01:00.0 Off |                  N/A |
| 30%   35C    P8             10W /  165W |       1MiB /   8192MiB |      0%      Default |
|                                         |                        |                  N/A |
+-----------------------------------------+------------------------+----------------------+
```

### 步骤 3: 安装 nvidia-container-toolkit

```bash
# 方法 1: 使用 Ansible
ansible -i inventory <NEW_NODE_IP> -m shell -a "curl -fsSL https://nvidia.github.io/libnvidia-container/gpgkey | gpg --dearmor -o /usr/share/keyrings/nvidia-container-toolkit-keyring.gpg"

ansible -i inventory <NEW_NODE_IP> -m shell -a "curl -s -L https://nvidia.github.io/libnvidia-container/stable/deb/nvidia-container-toolkit.list | sed 's#deb https://#deb [signed-by=/usr/share/keyrings/nvidia-container-toolkit-keyring.gpg] https://#g' > /etc/apt/sources.list.d/nvidia-container-toolkit.list"

ansible -i inventory <NEW_NODE_IP> -m shell -a "apt-get update && apt-get install -y nvidia-container-toolkit"

# 方法 2: 手动安装
ssh <NEW_NODE_IP>

curl -fsSL https://nvidia.github.io/libnvidia-container/gpgkey | \
  sudo gpg --dearmor -o /usr/share/keyrings/nvidia-container-toolkit-keyring.gpg

curl -s -L https://nvidia.github.io/libnvidia-container/stable/deb/nvidia-container-toolkit.list | \
  sed 's#deb https://#deb [signed-by=/usr/share/keyrings/nvidia-container-toolkit-keyring.gpg] https://#g' | \
  sudo tee /etc/apt/sources.list.d/nvidia-container-toolkit.list

sudo apt-get update
sudo apt-get install -y nvidia-container-toolkit
```

**验证**:
```bash
ansible -i inventory <NEW_NODE_IP> -m shell -a "nvidia-ctk --version"
# 预期: NVIDIA Container Toolkit CLI version 1.18.0
```

### 步骤 4: 配置 containerd NVIDIA 运行时

```bash
# 配置 NVIDIA 运行时
ansible -i inventory <NEW_NODE_IP> -m shell -a "nvidia-ctk runtime configure --runtime=containerd"

# 修改默认运行时为 nvidia
ansible -i inventory <NEW_NODE_IP> -m shell -a "sed -i 's/default_runtime_name = \"runc\"/default_runtime_name = \"nvidia\"/g' /etc/containerd/config.toml"

# 重启 containerd
ansible -i inventory <NEW_NODE_IP> -m systemd -a "name=containerd state=restarted"

# 验证 containerd 状态
ansible -i inventory <NEW_NODE_IP> -m shell -a "systemctl is-active containerd"
# 预期: active
```

### 步骤 5: 配置镜像加速（可选但推荐）

```bash
# 复制镜像加速脚本到新节点
ansible -i inventory <NEW_NODE_IP> -m copy -a "src=scripts/setup-mirrors.sh dest=/tmp/setup-mirrors.sh mode=0755"

# 执行脚本
ansible -i inventory <NEW_NODE_IP> -m shell -a "bash /tmp/setup-mirrors.sh"
```

### 步骤 6: 加入 Kubernetes 集群

**方法 1: 使用现有 Ansible Playbook**

1. 编辑 `inventory` 文件，添加新节点：
```ini
[worker]
10.100.6.211 hostname=k8s-node01 gpu=true
10.100.6.212 hostname=k8s-node02 gpu=true
10.100.6.213 hostname=k8s-node03 gpu=true
10.100.6.214 hostname=k8s-node04 gpu=true
10.100.6.215 hostname=k8s-node05 gpu=true  # 新增节点
```

2. 运行 Ansible Playbook：
```bash
# 生成证书
ansible-playbook cluster.yml -i inventory -t cert

# 初始化新节点
ansible-playbook cluster.yml -i inventory -l 10.100.6.215 -t verify,init

# 部署 Worker 组件
ansible-playbook cluster.yml -i inventory -l 10.100.6.215 -t containerd,worker --skip-tags=bootstrap,create_master_label
```

**方法 2: 手动加入**（如果不使用 Playbook）

```bash
# 在 Master 节点生成 join 命令
ssh 10.100.6.201 "kubeadm token create --print-join-command"

# 在新节点执行 join 命令
ssh <NEW_NODE_IP> "sudo <join-command-output>"
```

### 步骤 7: 验证节点状态

```bash
# 等待节点 Ready
kubectl get nodes -w

# 检查节点详情
kubectl get node <NODE_NAME> -o wide

# 检查 GPU 资源
kubectl get node <NODE_NAME> -o jsonpath='{.status.allocatable.nvidia\.com/gpu}'
# 预期: 1 (或实际 GPU 数量)

# 检查节点标签
kubectl get node <NODE_NAME> --show-labels | grep nvidia
# 预期: nvidia.com/gpu=true
```

### 步骤 8: 测试 GPU 功能

```bash
# 创建测试 Pod
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: gpu-test-new-node
spec:
  restartPolicy: Never
  nodeSelector:
    kubernetes.io/hostname: <NODE_NAME>
  containers:
  - name: cuda-container
    image: nvidia/cuda:12.2.0-base-ubuntu22.04
    command: ["nvidia-smi"]
    resources:
      limits:
        nvidia.com/gpu: 1
EOF

# 等待 Pod 完成
kubectl wait --for=condition=Ready pod/gpu-test-new-node --timeout=120s 2>/dev/null || \
kubectl wait --for=jsonpath='{.status.phase}'=Succeeded pod/gpu-test-new-node --timeout=120s

# 查看日志
kubectl logs gpu-test-new-node

# 清理
kubectl delete pod gpu-test-new-node
```

**预期日志**: nvidia-smi 输出 GPU 信息

---

## GPU 节点健康检查

### 快速健康检查脚本

```bash
#!/bin/bash
# 文件: scripts/gpu-health-check.sh

NODE=$1

if [ -z "$NODE" ]; then
    echo "使用方法: $0 <节点 IP 或主机名>"
    exit 1
fi

echo "======================================"
echo "GPU 节点健康检查: $NODE"
echo "======================================"
echo ""

echo "1. 检查节点可访问性..."
ansible -i inventory $NODE -m ping | grep SUCCESS && echo "✓ 节点可访问" || echo "✗ 节点不可访问"

echo ""
echo "2. 检查 NVIDIA 驱动..."
ansible -i inventory $NODE -m shell -a "nvidia-smi --query-gpu=name,driver_version,memory.total --format=csv,noheader" | grep -v CHANGED && echo "✓ 驱动正常" || echo "✗ 驱动异常"

echo ""
echo "3. 检查 nvidia-container-toolkit..."
ansible -i inventory $NODE -m shell -a "which nvidia-ctk" | grep nvidia-ctk && echo "✓ nvidia-ctk 已安装" || echo "✗ nvidia-ctk 未安装"

echo ""
echo "4. 检查 containerd 运行时..."
ansible -i inventory $NODE -m shell -a "grep default_runtime_name /etc/containerd/config.toml" | grep nvidia && echo "✓ 运行时配置正确" || echo "✗ 运行时配置异常"

echo ""
echo "5. 检查 containerd 状态..."
ansible -i inventory $NODE -m shell -a "systemctl is-active containerd" | grep active && echo "✓ containerd 运行正常" || echo "✗ containerd 异常"

echo ""
echo "6. 检查 kubelet 状态..."
ansible -i inventory $NODE -m shell -a "systemctl is-active kubelet" | grep active && echo "✓ kubelet 运行正常" || echo "✗ kubelet 异常"

echo ""
echo "7. 检查节点状态..."
kubectl get node $NODE | grep Ready && echo "✓ 节点 Ready" || echo "✗ 节点 NotReady"

echo ""
echo "8. 检查 GPU 资源分配..."
GPU_COUNT=$(kubectl get node $NODE -o jsonpath='{.status.allocatable.nvidia\.com/gpu}')
echo "GPU 资源: $GPU_COUNT"
[ -n "$GPU_COUNT" ] && [ "$GPU_COUNT" -gt 0 ] && echo "✓ GPU 资源正常" || echo "✗ GPU 资源异常"

echo ""
echo "======================================"
echo "健康检查完成"
echo "======================================"
```

**使用方法**:
```bash
bash scripts/gpu-health-check.sh k8s-node01
bash scripts/gpu-health-check.sh 10.100.6.211
```

### 深度检查清单

```bash
# 1. GPU 硬件检测
ansible -i inventory worker -m shell -a "lspci | grep -i nvidia"

# 2. GPU 温度和功耗
ansible -i inventory worker -m shell -a "nvidia-smi --query-gpu=temperature.gpu,power.draw --format=csv,noheader"

# 3. GPU 进程
ansible -i inventory worker -m shell -a "nvidia-smi pmon -c 1"

# 4. GPU 内存使用
ansible -i inventory worker -m shell -a "nvidia-smi --query-gpu=memory.used,memory.total --format=csv,noheader"

# 5. containerd GPU 运行时配置
ansible -i inventory worker -m shell -a "cat /etc/containerd/config.d/99-nvidia.toml"

# 6. nvidia-device-plugin Pod 状态
kubectl get pods -n kube-system -l name=nvidia-device-plugin-ds -o wide

# 7. nvidia-device-plugin 日志
kubectl logs -n kube-system -l name=nvidia-device-plugin-ds --tail=50
```

---

## GPU 资源监控

### 节点级监控

**实时 GPU 使用情况**:
```bash
# 单节点
ssh k8s-node01 "watch -n 1 nvidia-smi"

# 所有节点（批量）
ansible -i inventory worker -m shell -a "nvidia-smi --query-gpu=index,name,utilization.gpu,memory.used,memory.total,temperature.gpu --format=csv,noheader"
```

**输出示例**:
```
0, NVIDIA GeForce RTX 4060 Ti, 15 %, 1024 MiB, 8192 MiB, 42 C
```

### 集群级监控

**查看所有节点 GPU 资源**:
```bash
kubectl get nodes -o custom-columns=\
NODE:.metadata.name,\
GPU-ALLOCATABLE:.status.allocatable."nvidia\.com/gpu",\
GPU-CAPACITY:.status.capacity."nvidia\.com/gpu"
```

**查看 GPU 资源使用（已分配 vs 总量）**:
```bash
#!/bin/bash
# 脚本: scripts/gpu-usage-summary.sh

echo "节点         总GPU  已分配  剩余   使用率"
echo "================================================"

kubectl get nodes -o json | jq -r '.items[] |
  select(.status.allocatable."nvidia.com/gpu" != null) |
  .metadata.name as $node |
  (.status.allocatable."nvidia.com/gpu" | tonumber) as $total |
  [
    ($node),
    ($total | tostring),
    "TBD",  # 需要通过 Pod 计算
    "TBD",
    "TBD"
  ] | @tsv'
```

**列出使用 GPU 的 Pod**:
```bash
kubectl get pods --all-namespaces -o json | \
jq -r '.items[] |
  select(.spec.containers[].resources.limits."nvidia.com/gpu" != null) |
  [.metadata.namespace, .metadata.name, .spec.nodeName,
   (.spec.containers[].resources.limits."nvidia.com/gpu" // "0")] |
  @tsv' | \
column -t
```

### 使用 Prometheus + Grafana（推荐生产环境）

**部署 NVIDIA GPU Exporter**:
```bash
# 使用 Helm 部署
helm repo add gpu-helm-charts https://nvidia.github.io/dcgm-exporter/helm-charts
helm repo update

helm install \
  --namespace kube-system \
  --generate-name \
  gpu-helm-charts/dcgm-exporter

# 验证
kubectl get pods -n kube-system -l app.kubernetes.io/name=dcgm-exporter
```

**关键指标**:
- `DCGM_FI_DEV_GPU_UTIL` - GPU 使用率
- `DCGM_FI_DEV_MEM_COPY_UTIL` - 内存使用率
- `DCGM_FI_DEV_GPU_TEMP` - GPU 温度
- `DCGM_FI_DEV_POWER_USAGE` - 功耗

---

## GPU 驱动升级

### 升级前准备

1. **备份节点配置**
```bash
# 备份 containerd 配置
ssh <NODE> "sudo tar czf /root/containerd-backup-$(date +%Y%m%d).tar.gz /etc/containerd"

# 备份 kubelet 配置
ssh <NODE> "sudo tar czf /root/kubelet-backup-$(date +%Y%m%d).tar.gz /var/lib/kubelet /etc/systemd/system/kubelet.service.d"
```

2. **驱逐节点 Pod**
```bash
kubectl drain <NODE> --ignore-daemonsets --delete-emptydir-data
```

### 升级驱动

```bash
# SSH 到节点
ssh <NODE>

# 卸载旧驱动
sudo apt-get purge -y 'nvidia-*'
sudo apt-get autoremove -y

# 安装新驱动
sudo apt-get update
sudo apt-get install -y nvidia-driver-<VERSION>  # 例如: nvidia-driver-590

# 重启
sudo reboot
```

### 升级后验证

```bash
# 等待节点重启
sleep 60

# 验证驱动
ssh <NODE> "nvidia-smi"

# 验证 containerd
ssh <NODE> "systemctl status containerd"

# 重新加载 NVIDIA 模块
ssh <NODE> "sudo modprobe nvidia"

# 恢复节点调度
kubectl uncordon <NODE>

# 验证节点 Ready
kubectl get node <NODE>

# 验证 GPU 资源
kubectl get node <NODE> -o jsonpath='{.status.allocatable.nvidia\.com/gpu}'
```

---

## GPU 节点维护

### 定期维护任务

**每周检查**:
```bash
# 1. GPU 硬件状态
ansible -i inventory worker -m shell -a "nvidia-smi --query-gpu=name,temperature.gpu,fan.speed,power.draw --format=csv,noheader"

# 2. GPU 错误计数
ansible -i inventory worker -m shell -a "nvidia-smi --query-gpu=ecc.errors.corrected.volatile.total --format=csv,noheader"

# 3. 驱动版本
ansible -i inventory worker -m shell -a "nvidia-smi --query-gpu=driver_version --format=csv,noheader"
```

**每月检查**:
```bash
# 1. 固件更新检查
ansible -i inventory worker -m shell -a "nvidia-smi --query-gpu=vbios_version --format=csv,noheader"

# 2. 磁盘空间
ansible -i inventory worker -m shell -a "df -h /var/lib/containerd"

# 3. 日志清理
ansible -i inventory worker -m shell -a "journalctl --vacuum-time=30d"
```

### 节点下线流程

```bash
# 1. 标记节点不可调度
kubectl cordon <NODE>

# 2. 驱逐 Pod
kubectl drain <NODE> --ignore-daemonsets --delete-emptydir-data --force

# 3. 验证 Pod 已迁移
kubectl get pods --all-namespaces -o wide | grep <NODE>

# 4. 从集群删除节点（如果永久下线）
kubectl delete node <NODE>

# 5. 清理节点
ssh <NODE> "sudo kubeadm reset -f"
ssh <NODE> "sudo rm -rf /etc/cni/net.d /var/lib/kubelet /var/lib/etcd"
```

---

## 常见运维场景

### 场景 1: GPU 节点 NotReady

**诊断**:
```bash
kubectl describe node <NODE>
ssh <NODE> "journalctl -u kubelet -n 100"
ssh <NODE> "journalctl -u containerd -n 100"
```

**常见原因和解决**:
1. kubelet 未运行: `systemctl restart kubelet`
2. containerd 配置错误: 参考 `docs/RUNTIME-CONFIG.md`
3. 网络问题: 检查 Calico Pod

### 场景 2: GPU Pod 调度失败

**诊断**:
```bash
kubectl describe pod <POD_NAME>
kubectl get events --sort-by=.metadata.creationTimestamp
```

**常见原因**:
1. GPU 资源不足: 增加节点或释放资源
2. nodeSelector 不匹配: 检查 Pod 的 nodeSelector
3. 污点/容忍度: 检查 taints 和 tolerations

### 场景 3: GPU 资源未识别

**诊断和解决**:
```bash
# 1. 检查 nvidia-device-plugin
kubectl get pods -n kube-system -l name=nvidia-device-plugin-ds
kubectl logs -n kube-system -l name=nvidia-device-plugin-ds

# 2. 检查驱动
ssh <NODE> "nvidia-smi"

# 3. 检查 containerd 运行时
ssh <NODE> "grep default_runtime_name /etc/containerd/config.toml"

# 4. 重启 nvidia-device-plugin
kubectl delete pod -n kube-system -l name=nvidia-device-plugin-ds

# 5. 等待 Pod 重建并验证
sleep 10
kubectl get node <NODE> -o jsonpath='{.status.allocatable.nvidia\.com/gpu}'
```

---

## 总结

遵循本手册的操作流程，可以高效地完成 GPU 节点的添加、配置、监控和维护工作。

**关键要点**:
1. 禁用 Secure Boot 是必须的
2. 区分 Master 和 Worker 的运行时配置
3. 配置镜像加速提升部署速度
4. 定期健康检查确保集群稳定
5. 使用 drain/uncordon 安全维护节点

如遇问题，参考:
- `docs/GPU-TROUBLESHOOTING.md` - 故障排除指南
- `docs/RUNTIME-CONFIG.md` - 运行时配置说明
- `docs/CHINA-MIRRORS.md` - 镜像加速配置
