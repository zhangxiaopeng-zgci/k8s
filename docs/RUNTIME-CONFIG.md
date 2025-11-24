# 节点运行时配置差异说明

本文档说明 Master 节点和 Worker 节点在容器运行时配置上的关键差异，以及为什么需要区别对待。

## 概述

在 Kubernetes 集群中，Master 节点和 Worker 节点在容器运行时（containerd）的配置上有重要差异：

| 节点类型 | 默认运行时 | NVIDIA 运行时 | 原因 |
|---------|-----------|--------------|------|
| **Master** | `runc` | ❌ 不需要 | Master 节点不运行 GPU 工作负载 |
| **Worker (GPU)** | `nvidia` | ✅ 必需 | Worker 节点需要运行 GPU Pod |
| **Worker (非GPU)** | `runc` | ❌ 不需要 | 非 GPU Worker 节点使用默认运行时 |

## 为什么有这个差异？

### Master 节点的职责

Master 节点运行 Kubernetes 控制平面组件：
- `kube-apiserver` - API 服务器
- `kube-controller-manager` - 控制器管理器
- `kube-scheduler` - 调度器
- `etcd` - 分布式键值存储
- `kubelet` - 节点代理（仅管理控制平面 Pod）

**Master 节点通常配置了污点（taint）**，阻止普通 Pod 调度到 Master 上：
```bash
kubectl describe node k8s-master01 | grep Taints
# Taints: node-role.kubernetes.io/master:NoSchedule
```

因此，**Master 节点不会运行用户的 GPU 工作负载**，不需要 NVIDIA 容器运行时。

### Worker 节点的职责

Worker 节点运行用户应用程序和工作负载：
- 所有用户 Pod 都调度到 Worker 节点
- GPU Pod 需要访问 GPU 硬件
- 需要 NVIDIA 容器运行时来暴露 GPU 设备

## 配置详解

### Master 节点 containerd 配置

**文件**: `/etc/containerd/config.toml`

**关键配置**:
```toml
version = 2

[plugins."io.containerd.grpc.v1.cri".containerd]
  # Master 节点使用 runc 作为默认运行时
  default_runtime_name = "runc"

[plugins."io.containerd.grpc.v1.cri".containerd.runtimes.runc]
  runtime_type = "io.containerd.runc.v2"
  [plugins."io.containerd.grpc.v1.cri".containerd.runtimes.runc.options]
    SystemdCgroup = true
```

**为什么不使用 nvidia 运行时？**

如果 Master 节点配置了 `default_runtime_name = "nvidia"` 但未安装 `nvidia-container-runtime`，kubelet 启动时会报错：

```
E1120 18:34:11.068277 1899239 run.go:72] "command failed" err="failed to run Kubelet:
validate service connection: validate CRI v1 runtime API for endpoint
\"unix:///run/containerd/containerd.sock\": rpc error: code = Unimplemented
desc = unknown service runtime.v1.RuntimeService"
```

这会导致 **Master 节点进入 NotReady 状态**，整个集群受影响。

### Worker (GPU) 节点 containerd 配置

**文件**: `/etc/containerd/config.toml` 和 `/etc/containerd/config.d/99-nvidia.toml`

**主配置**:
```toml
version = 2

[plugins."io.containerd.grpc.v1.cri".containerd]
  # GPU Worker 节点使用 nvidia 作为默认运行时
  default_runtime_name = "nvidia"

[plugins."io.containerd.grpc.v1.cri".containerd.runtimes.runc]
  runtime_type = "io.containerd.runc.v2"
  [plugins."io.containerd.grpc.v1.cri".containerd.runtimes.runc.options]
    SystemdCgroup = true
```

**NVIDIA 运行时配置** (`/etc/containerd/config.d/99-nvidia.toml` - 由 `nvidia-ctk` 自动生成):
```toml
version = 2

[plugins."io.containerd.grpc.v1.cri".containerd.runtimes.nvidia]
  privileged_without_host_devices = false
  runtime_engine = ""
  runtime_root = ""
  runtime_type = "io.containerd.runc.v2"

  [plugins."io.containerd.grpc.v1.cri".containerd.runtimes.nvidia.options]
    BinaryName = "/usr/bin/nvidia-container-runtime"
    SystemdCgroup = true
```

**必需的软件包**:
```bash
# Worker GPU 节点必须安装
nvidia-driver-580           # NVIDIA GPU 驱动
nvidia-container-toolkit    # NVIDIA 容器工具包 (包含 nvidia-container-runtime)
```

### Worker (非GPU) 节点配置

如果有非 GPU 的 Worker 节点，配置与 Master 节点相同：

```toml
default_runtime_name = "runc"
```

## 配置流程

### 正确的配置流程

#### 1. 部署 Master 节点
```bash
# Master 节点默认已配置为 runc 运行时
# 无需额外操作

# 验证
ssh 10.100.6.201 "grep default_runtime_name /etc/containerd/config.toml"
# 输出: default_runtime_name = "runc"
```

#### 2. 部署 GPU Worker 节点
```bash
# 在 GPU Worker 节点上执行以下步骤

# 步骤 1: 禁用 Secure Boot (在 BIOS 中)
# 步骤 2: 安装 NVIDIA 驱动
sudo apt-get install -y nvidia-driver-580

# 步骤 3: 重启并验证
sudo reboot
nvidia-smi

# 步骤 4: 安装 nvidia-container-toolkit
curl -fsSL https://nvidia.github.io/libnvidia-container/gpgkey | \
  sudo gpg --dearmor -o /usr/share/keyrings/nvidia-container-toolkit-keyring.gpg

curl -s -L https://nvidia.github.io/libnvidia-container/stable/deb/nvidia-container-toolkit.list | \
  sed 's#deb https://#deb [signed-by=/usr/share/keyrings/nvidia-container-toolkit-keyring.gpg] https://#g' | \
  sudo tee /etc/apt/sources.list.d/nvidia-container-toolkit.list

sudo apt-get update
sudo apt-get install -y nvidia-container-toolkit

# 步骤 5: 配置 containerd NVIDIA 运行时
sudo nvidia-ctk runtime configure --runtime=containerd
sudo systemctl restart containerd

# 步骤 6: 修改默认运行时为 nvidia
sudo sed -i 's/default_runtime_name = "runc"/default_runtime_name = "nvidia"/g' /etc/containerd/config.toml
sudo systemctl restart containerd
sudo systemctl restart kubelet

# 步骤 7: 验证
sudo systemctl status containerd
sudo systemctl status kubelet
```

#### 3. 批量配置（仅 Worker 节点）
```bash
# 使用 Ansible 仅在 Worker 节点配置 NVIDIA 运行时
ansible -i inventory worker -m shell -a "nvidia-ctk runtime configure --runtime=containerd"
ansible -i inventory worker -m shell -a "sed -i 's/default_runtime_name = \"runc\"/default_runtime_name = \"nvidia\"/g' /etc/containerd/config.toml"
ansible -i inventory worker -m systemd -a "name=containerd state=restarted"
ansible -i inventory worker -m systemd -a "name=kubelet state=restarted"
```

### 错误的配置流程（避免）

❌ **错误 1: 在所有节点（包括 Master）配置 NVIDIA 运行时**
```bash
# 错误! 这会导致 Master 节点 kubelet 失败
ansible -i inventory all -m shell -a "nvidia-ctk runtime configure --runtime=containerd"
ansible -i inventory all -m shell -a "sed -i 's/default_runtime_name = \"runc\"/default_runtime_name = \"nvidia\"/g' /etc/containerd/config.toml"
```

❌ **错误 2: 在未安装 nvidia-container-toolkit 的节点使用 nvidia 运行时**
```bash
# 错误! 必须先安装 nvidia-container-toolkit
sed -i 's/default_runtime_name = "runc"/default_runtime_name = "nvidia"/g' /etc/containerd/config.toml
systemctl restart containerd
# 结果: containerd 启动失败
```

## 验证清单

### Master 节点验证

```bash
# 1. 检查默认运行时
ssh 10.100.6.201 "grep default_runtime_name /etc/containerd/config.toml"
# ✅ 预期: default_runtime_name = "runc"

# 2. 检查 containerd 状态
ssh 10.100.6.201 "systemctl is-active containerd"
# ✅ 预期: active

# 3. 检查 kubelet 状态
ssh 10.100.6.201 "systemctl is-active kubelet"
# ✅ 预期: active

# 4. 检查节点状态
kubectl get nodes k8s-master01
# ✅ 预期: STATUS = Ready

# 5. 验证不存在 NVIDIA 运行时配置（可选）
ssh 10.100.6.201 "test -f /etc/containerd/config.d/99-nvidia.toml && echo EXISTS || echo NOT_EXISTS"
# ✅ 预期: NOT_EXISTS (Master 不需要此文件)
```

### Worker GPU 节点验证

```bash
# 1. 检查默认运行时
ssh 10.100.6.211 "grep default_runtime_name /etc/containerd/config.toml"
# ✅ 预期: default_runtime_name = "nvidia"

# 2. 检查 NVIDIA 运行时配置文件
ssh 10.100.6.211 "cat /etc/containerd/config.d/99-nvidia.toml"
# ✅ 预期: 包含 nvidia 运行时配置

# 3. 检查 nvidia-container-runtime
ssh 10.100.6.211 "which nvidia-container-runtime"
# ✅ 预期: /usr/bin/nvidia-container-runtime

# 4. 检查 containerd 状态
ssh 10.100.6.211 "systemctl is-active containerd"
# ✅ 预期: active

# 5. 检查 kubelet 状态
ssh 10.100.6.211 "systemctl is-active kubelet"
# ✅ 预期: active

# 6. 检查节点 GPU 资源
kubectl get node k8s-node01 -o jsonpath='{.status.allocatable.nvidia\.com/gpu}'
# ✅ 预期: 1

# 7. 验证 NVIDIA 驱动
ssh 10.100.6.211 "nvidia-smi"
# ✅ 预期: 显示 GPU 信息
```

## 故障排查

### 问题 1: Master 节点 NotReady

**症状**:
```bash
kubectl get nodes
# NAME           STATUS      ROLES           AGE
# k8s-master01   NotReady    control-plane   1d
```

**诊断**:
```bash
ssh 10.100.6.201 "journalctl -u kubelet -n 50 | grep -i error"
# 查找: "unknown service runtime.v1.RuntimeService"
```

**解决**:
```bash
# 方案 1: 修改运行时为 runc (推荐)
ssh 10.100.6.201 "sed -i 's/default_runtime_name = \"nvidia\"/default_runtime_name = \"runc\"/g' /etc/containerd/config.toml && systemctl restart containerd && systemctl restart kubelet"

# 方案 2: 安装 nvidia-container-toolkit (不推荐)
ssh 10.100.6.201 "apt-get install -y nvidia-container-toolkit && systemctl restart containerd && systemctl restart kubelet"
```

### 问题 2: Worker 节点无 GPU 资源

**症状**:
```bash
kubectl get node k8s-node01 -o jsonpath='{.status.allocatable.nvidia\.com/gpu}'
# 输出为空或 0
```

**诊断**:
```bash
# 检查 nvidia-device-plugin
kubectl get pods -n kube-system -l name=nvidia-device-plugin-ds
kubectl logs -n kube-system -l name=nvidia-device-plugin-ds

# 检查运行时配置
ssh 10.100.6.211 "grep default_runtime_name /etc/containerd/config.toml"
ssh 10.100.6.211 "test -f /etc/containerd/config.d/99-nvidia.toml && echo EXISTS || echo NOT_EXISTS"
```

**解决**:
```bash
# 确保安装了 nvidia-container-toolkit
ssh 10.100.6.211 "apt-get install -y nvidia-container-toolkit"

# 配置 containerd
ssh 10.100.6.211 "nvidia-ctk runtime configure --runtime=containerd"
ssh 10.100.6.211 "sed -i 's/default_runtime_name = \"runc\"/default_runtime_name = \"nvidia\"/g' /etc/containerd/config.toml"
ssh 10.100.6.211 "systemctl restart containerd && systemctl restart kubelet"
```

### 问题 3: containerd 启动失败

**症状**:
```bash
ssh 10.100.6.211 "systemctl status containerd"
# Active: failed (Result: exit-code)
```

**诊断**:
```bash
ssh 10.100.6.211 "journalctl -u containerd -n 50"
# 查找错误消息
```

**常见原因**:
1. 配置文件语法错误
2. 引用不存在的运行时
3. 运行时二进制文件缺失

**解决**:
```bash
# 验证配置文件语法
ssh 10.100.6.211 "containerd config dump"

# 恢复默认配置
ssh 10.100.6.211 "containerd config default > /etc/containerd/config.toml"
ssh 10.100.6.211 "systemctl restart containerd"
```

## 总结

### 关键原则

1. **Master 节点** 使用 `runc` 运行时
   - 简单、稳定
   - 不需要额外依赖
   - 仅运行控制平面组件

2. **GPU Worker 节点** 使用 `nvidia` 运行时
   - 需要 NVIDIA 驱动
   - 需要 nvidia-container-toolkit
   - 运行 GPU 工作负载

3. **配置 GPU 运行时时只在 Worker 节点操作**
   - 避免在 Master 节点配置 NVIDIA 运行时
   - 或者配置后手动恢复 Master 为 runc

4. **验证每个节点的配置**
   - 确保 containerd 和 kubelet 都处于 active 状态
   - 确保节点处于 Ready 状态
   - 确保 GPU 资源正确分配

### 配置文件对照

| 配置项 | Master 节点 | GPU Worker 节点 |
|-------|-----------|----------------|
| `default_runtime_name` | `runc` | `nvidia` |
| `nvidia-container-toolkit` | ❌ 不需要 | ✅ 必需 |
| `nvidia-driver` | ❌ 不需要 | ✅ 必需 |
| `/etc/containerd/config.d/99-nvidia.toml` | ❌ 不存在 | ✅ 存在 |

遵循这些原则，可以避免运行时配置错误，确保集群稳定运行。
