# 项目文档导航

本目录包含 Kubernetes GPU 集群部署和运维的完整文档集合。

## 文档列表

### 📘 主要文档

#### [DEPLOYMENT.md](./DEPLOYMENT.md) - 集群部署指南
完整的 Kubernetes 集群部署文档，包括：
- 单 Master 集群部署（阶段一）
- 3 Master 高可用集群扩展（阶段二）
- 节点扩展流程
- **GPU 节点部署和管理**（新增）
- 常见问题解答

**适用于**: 首次部署集群、集群扩展、了解整体架构

---

### 🔧 GPU 专题文档

#### [GPU-TROUBLESHOOTING.md](./GPU-TROUBLESHOOTING.md) - GPU 故障排除指南
GPU 节点常见问题的诊断和解决方案：
- Master 节点 kubelet 失败（运行时配置错误）
- Secure Boot 阻止 NVIDIA 驱动加载
- nvidia-device-plugin 未运行
- Docker Hub 镜像拉取超时
- Ansible Python 解释器警告
- 完整的验证清单和参考命令

**适用于**: 遇到 GPU 相关问题时的第一参考文档

#### [RUNTIME-CONFIG.md](./RUNTIME-CONFIG.md) - 节点运行时配置说明
详细说明 Master 和 Worker 节点在容器运行时配置上的差异：
- 为什么 Master 使用 runc，Worker 使用 nvidia
- 错误配置的影响和后果
- 正确的配置流程
- 配置验证方法
- 常见错误和解决方案

**适用于**: 理解运行时配置原理、解决 containerd/kubelet 启动问题

#### [GPU-NODE-OPS.md](./GPU-NODE-OPS.md) - GPU 节点运维手册
GPU 节点的完整运维操作指南：
- 新增 GPU 节点的完整流程
- GPU 节点健康检查
- GPU 资源监控
- GPU 驱动升级
- 节点维护和下线
- 常见运维场景

**适用于**: 日常运维、添加节点、升级维护

---

### 🌐 中国环境优化

#### [CHINA-MIRRORS.md](./CHINA-MIRRORS.md) - 中国镜像加速配置
解决从中国访问海外镜像仓库速度慢的问题：
- containerd 镜像加速原理
- Docker Hub、GCR、Kubernetes Registry 等镜像配置
- 批量配置方法
- 验证和测试
- 常见问题解答

**适用于**: 中国地区部署、提升镜像拉取速度

---

## 快速导航

### 按场景查找文档

| 场景 | 推荐文档 |
|------|---------|
| **首次部署集群** | DEPLOYMENT.md → 阶段一部署 |
| **添加 GPU Worker 节点** | GPU-NODE-OPS.md → 新增 GPU 节点 |
| **Master 节点 NotReady** | GPU-TROUBLESHOOTING.md → 问题 #1 |
| **GPU 资源未识别** | GPU-TROUBLESHOOTING.md → 问题 #3 |
| **镜像拉取超时** | CHINA-MIRRORS.md |
| **containerd 启动失败** | RUNTIME-CONFIG.md → 故障排查 |
| **集群扩展到 3 Master** | DEPLOYMENT.md → 阶段二扩展 |
| **GPU 节点健康检查** | GPU-NODE-OPS.md → 健康检查 |
| **GPU 驱动升级** | GPU-NODE-OPS.md → GPU 驱动升级 |
| **理解运行时配置** | RUNTIME-CONFIG.md |

### 按角色查找文档

#### 集群管理员
1. DEPLOYMENT.md - 了解整体架构和部署流程
2. GPU-NODE-OPS.md - 掌握日常运维操作
3. GPU-TROUBLESHOOTING.md - 故障排查参考

#### 运维工程师
1. GPU-NODE-OPS.md - 节点操作手册
2. GPU-TROUBLESHOOTING.md - 问题诊断和解决
3. RUNTIME-CONFIG.md - 理解配置原理

#### 新手入门
1. DEPLOYMENT.md - 从头到尾的部署指南
2. CHINA-MIRRORS.md - 镜像加速配置（如在中国）
3. GPU-TROUBLESHOOTING.md - 常见问题参考

---

## 配套脚本

文档中引用的脚本位于 `scripts/` 目录：

| 脚本 | 用途 | 相关文档 |
|------|------|---------|
| `scripts/setup-mirrors.sh` | 配置容器镜像加速 | CHINA-MIRRORS.md |
| `scripts/install-nvidia-driver.sh` | 安装 NVIDIA GPU 驱动 | GPU-NODE-OPS.md |
| `scripts/pre-install-check.sh` | 部署前环境检查 | DEPLOYMENT.md |
| `scripts/setup-static-ip.sh` | 配置静态 IP | - |
| `scripts/setup-disk.sh` | 配置数据磁盘 | DEPLOYMENT.md |

---

## 文档更新历史

### 2024-11-21 - GPU 部署经验总结
基于实际部署 4 个 GPU Worker 节点的经验，新增以下文档：
- ✅ GPU-TROUBLESHOOTING.md - 5 个常见问题的完整解决方案
- ✅ RUNTIME-CONFIG.md - Master/Worker 运行时配置差异说明
- ✅ CHINA-MIRRORS.md - 镜像加速完整配置指南
- ✅ GPU-NODE-OPS.md - GPU 节点运维操作手册
- ✅ 更新 DEPLOYMENT.md - 增加 GPU 部署章节
- ✅ 更新 inventory - 添加配置注释和最佳实践
- ✅ setup-mirrors.sh - 自动化镜像加速配置脚本

**关键修复**:
1. 识别并文档化 Master 节点运行时配置错误导致 kubelet 失败的问题
2. 整理 Secure Boot 禁用要求和验证方法
3. 提供完整的镜像加速解决方案
4. 添加 Ansible Python 解释器配置

**实际验证环境**:
- 5 节点集群 (1 master + 4 workers)
- 4 x NVIDIA GeForce RTX 4060 Ti
- Ubuntu 24.04 LTS
- Kubernetes v1.34.2
- 所有节点 Ready，GPU 资源正常分配

---

## 文档维护

### 文档格式规范
- 使用 Markdown 格式
- 包含实际可执行的命令示例
- 提供预期输出示例
- 添加清晰的章节导航
- 使用表格组织复杂信息

### 如何贡献
如果发现文档问题或有改进建议：
1. 记录问题和解决方案
2. 更新相关文档
3. 在对应文档的"更新历史"中记录变更
4. 提交 Git commit

### 文档原则
1. **实用性**: 所有命令和配置经过实际验证
2. **完整性**: 包含问题诊断、解决、验证的完整流程
3. **可操作性**: 提供可直接复制执行的命令
4. **可维护性**: 清晰的文档结构和版本历史

---

## 相关资源

### 项目文件
- `README.md` - 项目总体说明（项目根目录）
- `CLAUDE.md` - Claude Code 项目说明（项目根目录）
- `QUICKSTART.md` - 快速开始指南（项目根目录）
- `inventory` - Ansible 清单文件（包含配置说明）
- `group_vars/all.yml` - Ansible 全局变量配置

### 外部参考
- [Kubernetes 官方文档](https://kubernetes.io/docs/)
- [NVIDIA GPU Operator](https://docs.nvidia.com/datacenter/cloud-native/gpu-operator/)
- [containerd 文档](https://github.com/containerd/containerd/blob/main/docs/hosts.md)
- [Calico 网络插件](https://docs.tigera.io/calico/latest/about/)

---

## 联系和支持

如有问题或建议，请：
1. 查阅相关文档
2. 检查 `docs/GPU-TROUBLESHOOTING.md` 常见问题
3. 查看项目 Issues
4. 提交新的 Issue 描述问题

---

**文档版本**: v1.0
**最后更新**: 2024-11-21
**维护者**: kubeop 项目团队
