# GPU 节点故障排除指南

本文档记录了在 Kubernetes 集群中部署和管理 NVIDIA GPU 节点时遇到的常见问题及解决方案。

## 目录

- [环境信息](#环境信息)
- [常见问题](#常见问题)
  - [1. Master 节点 kubelet 失败](#1-master-节点-kubelet-失败)
  - [2. Secure Boot 阻止 NVIDIA 驱动加载](#2-secure-boot-阻止-nvidia-驱动加载)
  - [3. nvidia-device-plugin 未运行](#3-nvidia-device-plugin-未运行)
  - [4. Docker Hub 镜像拉取超时](#4-docker-hub-镜像拉取超时)
  - [5. Ansible Python 解释器警告](#5-ansible-python-解释器警告)
- [验证清单](#验证清单)
- [参考命令](#参考命令)

---

## 环境信息

**测试环境配置**:
- **操作系统**: Ubuntu 24.04 LTS
- **Kubernetes**: v1.34.2 (二进制安装)
- **容器运行时**: containerd 2.1.5
- **GPU 硬件**: NVIDIA GeForce RTX 4060 Ti (8GB)
- **NVIDIA 驱动**: v580.95.05
- **CUDA**: 13.0
- **nvidia-container-toolkit**: v1.18.0
- **nvidia-device-plugin**: v0.17.0

**集群架构**:
- 1 个 Master 节点 (10.100.6.201) - 无 GPU
- 4 个 Worker 节点 (10.100.6.211-214) - 各带 1 块 GPU

---

## 常见问题

### 1. Master 节点 kubelet 失败

#### 症状
```bash
$ kubectl get nodes
NAME           STATUS      ROLES           AGE   VERSION
k8s-master01   NotReady    control-plane   1d    v1.34.2

$ journalctl -u kubelet -n 20
E1120 18:34:11.068277 1899239 run.go:72] "command failed" err="failed to run Kubelet: validate service connection: validate CRI v1 runtime API for endpoint \"unix:///run/containerd/containerd.sock\": rpc error: code = Unimplemented desc = unknown service runtime.v1.RuntimeService"
```

#### 根因分析
Master 节点的 containerd 被配置为使用 `nvidia` 作为默认运行时，但 Master 节点上未安装 `nvidia-container-runtime`。这通常发生在执行 `nvidia-ctk runtime configure` 时未区分节点类型。

#### 关键知识点
- **Master 节点不需要 GPU 支持**，应使用 `runc` 运行时
- **Worker 节点需要 GPU 支持**，应使用 `nvidia` 运行时
- containerd 的 `default_runtime_name` 必须指向已安装的运行时

#### 解决方案

**方法 1: 修改 containerd 配置 (推荐)**
```bash
# 在 Master 节点上执行
sudo sed -i 's/default_runtime_name = "nvidia"/default_runtime_name = "runc"/g' /etc/containerd/config.toml
sudo systemctl restart containerd
sudo systemctl restart kubelet
```

**方法 2: 安装 nvidia-container-runtime (不推荐)**
```bash
# 不推荐：Master 节点不需要 GPU 运行时
sudo apt-get install -y nvidia-container-toolkit
sudo systemctl restart containerd
sudo systemctl restart kubelet
```

#### 验证
```bash
# 检查 containerd 配置
grep default_runtime_name /etc/containerd/config.toml
# 预期输出: default_runtime_name = "runc"

# 检查 kubelet 状态
sudo systemctl status kubelet

# 检查节点状态
kubectl get nodes
# 预期: k8s-master01 显示 Ready
```

#### 预防措施
- 在配置 GPU 运行时时，仅在 Worker 节点上执行 `nvidia-ctk runtime configure`
- 或者在 Master 节点上执行后手动恢复 `default_runtime_name = "runc"`

---

### 2. Secure Boot 阻止 NVIDIA 驱动加载

#### 症状
```bash
$ nvidia-smi
NVIDIA-SMI has failed because it couldn't communicate with the NVIDIA driver.
Make sure that the latest NVIDIA driver is installed and running.

$ dmesg | grep -i nvidia
[   10.123456] nvidia: module verification failed: signature and/or required key missing - tainting kernel
[   10.123457] nvidia: loading out-of-tree module taints kernel
[   10.123458] nvidia: module license taints kernel
[   10.123459] Required key not available
```

#### 根因分析
UEFI Secure Boot 阻止加载未签名的内核模块（包括 NVIDIA 驱动）。Ubuntu 24.04 的 Secure Boot 默认启用。

#### 解决方案

**步骤 1: 关闭节点**
```bash
# 在目标 GPU 节点上执行
sudo shutdown -h now
```

**步骤 2: 在 BIOS 中禁用 Secure Boot**
1. 重启系统并进入 BIOS/UEFI 设置 (通常按 F2/F12/DEL 键)
2. 找到 Security → Secure Boot → 设置为 **Disabled**
3. 保存并退出

**步骤 3: 重启并验证**
```bash
# 系统启动后验证 Secure Boot 状态
mokutil --sb-state
# 预期输出: SecureBoot disabled

# 加载 NVIDIA 驱动
sudo modprobe nvidia

# 验证驱动
nvidia-smi
```

#### 验证
```bash
# 完整验证
mokutil --sb-state        # 应显示 disabled
lsmod | grep nvidia       # 应显示 nvidia 模块已加载
nvidia-smi                # 应正常显示 GPU 信息
```

---

### 3. nvidia-device-plugin 未运行

#### 症状
```bash
$ kubectl get nodes
NAME         STATUS   ROLES    AGE   VERSION
k8s-node01   Ready    <none>   1d    v1.34.2

$ kubectl describe node k8s-node01 | grep -A 5 "Allocatable:"
Allocatable:
  cpu:                28
  memory:             15535740Ki
  pods:               110
  # 缺少 nvidia.com/gpu

$ kubectl get pods -n kube-system | grep nvidia
# 无输出或 pod 处于 Pending/CrashLoopBackOff
```

#### 根因分析
可能的原因:
1. nvidia-device-plugin DaemonSet 未部署
2. containerd 未配置 NVIDIA 运行时
3. 节点缺少 GPU 标签
4. nvidia-container-toolkit 未安装

#### 解决方案

**步骤 1: 验证 nvidia-container-toolkit 安装**
```bash
ansible -i inventory worker -m shell -a "which nvidia-ctk"
# 预期: /usr/bin/nvidia-ctk
```

**步骤 2: 配置 containerd NVIDIA 运行时**
```bash
# 在所有 Worker 节点上执行
ansible -i inventory worker -m shell -a "nvidia-ctk runtime configure --runtime=containerd && systemctl restart containerd"
```

**步骤 3: 验证 containerd 配置**
```bash
ansible -i inventory worker -m shell -a "grep -A 3 'nvidia' /etc/containerd/config.toml"
# 或检查
ansible -i inventory worker -m shell -a "cat /etc/containerd/config.d/99-nvidia.toml"
```

**步骤 4: 检查 nvidia-device-plugin 部署**
```bash
kubectl get daemonset -n kube-system nvidia-device-plugin-daemonset

# 如果不存在，部署它
kubectl apply -f https://raw.githubusercontent.com/NVIDIA/k8s-device-plugin/v0.17.0/deployments/static/nvidia-device-plugin.yml
```

**步骤 5: 检查 Pod 状态和日志**
```bash
kubectl get pods -n kube-system -l name=nvidia-device-plugin-ds
kubectl logs -n kube-system -l name=nvidia-device-plugin-ds
```

#### 验证
```bash
# 检查节点 GPU 资源
kubectl get nodes -o custom-columns=NODE:.metadata.name,GPU:.status.allocatable."nvidia\.com/gpu"

# 预期输出:
# NODE           GPU
# k8s-master01   <none>
# k8s-node01     1
# k8s-node02     1
# k8s-node03     1
# k8s-node04     1
```

---

### 4. Docker Hub 镜像拉取超时

#### 症状
```bash
$ kubectl get pods -n kube-system
NAME                                 READY   STATUS             RESTARTS   AGE
nvidia-device-plugin-daemonset-xxx   0/1     ImagePullBackOff   0          5m

$ kubectl describe pod nvidia-device-plugin-daemonset-xxx -n kube-system
Events:
  Type     Reason     Age   From               Message
  ----     ------     ----  ----               -------
  Warning  Failed     3m    kubelet            Failed to pull image "nvcr.io/nvidia/k8s-device-plugin:v0.17.0": rpc error: code = Unknown desc = failed to pull and unpack image: failed to resolve reference: Get "https://nvcr.io/v2/": dial tcp: i/o timeout
```

#### 根因分析
从中国大陆访问 Docker Hub、NVCR、GCR 等国外镜像仓库时网络不稳定或被限速/屏蔽。

#### 解决方案

**为 containerd 配置中国镜像加速**

```bash
# 创建 Docker Hub 镜像配置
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

# 重启 containerd
sudo systemctl restart containerd
```

**使用 Ansible 批量配置**
```bash
# 在控制节点执行
ansible -i inventory all -m shell -a "mkdir -p /etc/containerd/certs.d/docker.io"

ansible -i inventory all -m copy -a "content='server = \"https://docker.io\"\n\n[host.\"https://docker.m.daocloud.io\"]\n  capabilities = [\"pull\", \"resolve\"]\n  skip_verify = false\n\n[host.\"https://dockerproxy.com\"]\n  capabilities = [\"pull\", \"resolve\"]\n  skip_verify = false\n\n[host.\"https://docker.mirrors.sjtug.sjtu.edu.cn\"]\n  capabilities = [\"pull\", \"resolve\"]\n  skip_verify = false' dest=/etc/containerd/certs.d/docker.io/hosts.toml"

ansible -i inventory all -m systemd -a "name=containerd state=restarted"
```

#### 其他镜像仓库加速

**NVCR (NVIDIA Container Registry)**
```bash
sudo mkdir -p /etc/containerd/certs.d/nvcr.io
sudo tee /etc/containerd/certs.d/nvcr.io/hosts.toml > /dev/null << 'EOF'
server = "https://nvcr.io"

[host."https://nvcr.m.daocloud.io"]
  capabilities = ["pull", "resolve"]
  skip_verify = false
EOF
```

**GCR (Google Container Registry)**
```bash
sudo mkdir -p /etc/containerd/certs.d/gcr.io
sudo tee /etc/containerd/certs.d/gcr.io/hosts.toml > /dev/null << 'EOF'
server = "https://gcr.io"

[host."https://gcr.m.daocloud.io"]
  capabilities = ["pull", "resolve"]
  skip_verify = false
EOF
```

#### 验证
```bash
# 测试拉取镜像
sudo ctr -n k8s.io image pull docker.io/library/nginx:latest

# 检查镜像来源
sudo ctr -n k8s.io image ls | grep nginx
```

---

### 5. Ansible Python 解释器警告

#### 症状
```bash
$ ansible -i inventory all -m ping
[WARNING]: Platform linux on host 10.100.6.201 is using the discovered Python
interpreter at /usr/bin/python3.12, but future installation of another Python
interpreter could change the meaning of that path. See https://docs.ansible.com/
ansible-core/2.18/reference_appendices/interpreter_discovery.html for more information.
```

#### 根因分析
Ansible 自动发现 Python 解释器，但警告未来可能变化。虽不影响功能，但输出不够清晰。

#### 解决方案

**在 inventory 文件中显式指定 Python 解释器**

编辑 `inventory` 文件，添加 `[all:vars]` 部分:

```ini
# 全局变量配置
[all:vars]
ansible_python_interpreter=/usr/bin/python3

# ETCD 集群
[etcd]
10.100.6.201 hostname=k8s-master01
...
```

#### 验证
```bash
# 重新执行 Ansible 命令，应无警告
ansible -i inventory all -m ping

# 预期输出:
# 10.100.6.201 | SUCCESS => {
#     "changed": false,
#     "ping": "pong"
# }
# (无任何 WARNING)
```

---

## 验证清单

在部署 GPU 节点后，使用以下清单验证配置正确性:

### GPU 节点验证清单

```bash
# 1. Secure Boot 状态
mokutil --sb-state
# ✓ 预期: SecureBoot disabled

# 2. NVIDIA 驱动
nvidia-smi
# ✓ 预期: 显示 GPU 信息，驱动版本，CUDA 版本

# 3. 内核模块
lsmod | grep nvidia
# ✓ 预期: nvidia, nvidia_uvm, nvidia_modeset 等模块已加载

# 4. nvidia-container-toolkit
which nvidia-ctk
dpkg -l | grep nvidia-container-toolkit
# ✓ 预期: 已安装 v1.18.0+

# 5. containerd NVIDIA 运行时配置
grep -i nvidia /etc/containerd/config.toml
# 或
cat /etc/containerd/config.d/99-nvidia.toml
# ✓ 预期: 包含 nvidia 运行时配置

# 6. containerd 状态
systemctl status containerd
# ✓ 预期: active (running)

# 7. kubelet 状态
systemctl status kubelet
# ✓ 预期: active (running)
```

### 集群级验证清单

```bash
# 1. 所有节点状态
kubectl get nodes
# ✓ 预期: 所有节点 Ready

# 2. GPU 资源分配
kubectl get nodes -o custom-columns=NODE:.metadata.name,STATUS:.status.conditions[3].type,GPU:.status.allocatable."nvidia\.com/gpu",CPU:.status.allocatable.cpu,MEMORY:.status.allocatable.memory
# ✓ 预期:
#   - Master 节点: GPU=<none>
#   - Worker 节点: GPU=1 (每个)

# 3. nvidia-device-plugin Pods
kubectl get pods -n kube-system -l name=nvidia-device-plugin-ds
# ✓ 预期: 每个 GPU Worker 节点上运行 1 个 Pod，状态 Running

# 4. nvidia-device-plugin 日志
kubectl logs -n kube-system -l name=nvidia-device-plugin-ds --tail=20
# ✓ 预期: 无错误，显示 "Starting NVIDIA Device Plugin" 等正常日志

# 5. GPU 节点标签
kubectl get nodes -L nvidia.com/gpu
# ✓ 预期: GPU Worker 节点标签为 "true"

# 6. 测试 GPU Pod
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: gpu-test
spec:
  restartPolicy: Never
  containers:
  - name: cuda-container
    image: nvidia/cuda:12.2.0-base-ubuntu22.04
    command: ["nvidia-smi"]
    resources:
      limits:
        nvidia.com/gpu: 1
EOF

# 等待 Pod 完成
kubectl wait --for=condition=Ready pod/gpu-test --timeout=120s

# 查看日志
kubectl logs gpu-test
# ✓ 预期: nvidia-smi 输出 GPU 信息

# 清理
kubectl delete pod gpu-test
```

---

## 参考命令

### 节点信息收集

```bash
# 系统信息
uname -a
lsb_release -a

# GPU 硬件信息
lspci | grep -i nvidia

# NVIDIA 驱动信息
nvidia-smi
cat /proc/driver/nvidia/version

# containerd 版本
containerd --version

# containerd 运行时列表
crictl --runtime-endpoint unix:///run/containerd/containerd.sock info | jq .config.containerd.runtimes

# Kubernetes 版本
kubectl version --short
```

### 日志查看

```bash
# kubelet 日志
journalctl -u kubelet -f
journalctl -u kubelet -n 100 --no-pager

# containerd 日志
journalctl -u containerd -f
journalctl -u containerd -n 100 --no-pager

# nvidia-device-plugin 日志
kubectl logs -n kube-system -l name=nvidia-device-plugin-ds -f
kubectl logs -n kube-system -l name=nvidia-device-plugin-ds --tail=100 --all-containers

# 内核日志 (NVIDIA 相关)
dmesg | grep -i nvidia
journalctl -k | grep -i nvidia
```

### 服务管理

```bash
# 重启 containerd
sudo systemctl restart containerd
sudo systemctl status containerd

# 重启 kubelet
sudo systemctl restart kubelet
sudo systemctl status kubelet

# 重新加载 NVIDIA 驱动
sudo rmmod nvidia_uvm nvidia_drm nvidia_modeset nvidia
sudo modprobe nvidia
```

### 配置文件路径

```bash
# containerd 主配置
/etc/containerd/config.toml

# containerd NVIDIA 运行时配置
/etc/containerd/config.d/99-nvidia.toml

# containerd 镜像加速配置
/etc/containerd/certs.d/docker.io/hosts.toml
/etc/containerd/certs.d/nvcr.io/hosts.toml

# kubelet 配置
/etc/systemd/system/kubelet.service
/var/lib/kubelet/config.yaml

# Ansible inventory
/home/ubuntu/kubeop/inventory

# Ansible 变量
/home/ubuntu/kubeop/group_vars/all.yml
```

---

## 总结

本文档记录了实际生产环境中遇到的 GPU 节点部署问题及解决方案。关键要点:

1. **区分 Master 和 Worker 节点的运行时配置**
2. **禁用 Secure Boot 以支持第三方驱动**
3. **配置镜像加速以提高中国地区访问速度**
4. **显式指定 Ansible Python 解释器**
5. **使用验证清单确保配置正确性**

这些经验将帮助快速诊断和解决类似问题。
