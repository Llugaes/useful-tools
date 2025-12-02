# Network 网络工具

## auto_ssh_test.sh

自动读取 SSH 配置文件，并发测试所有主机的连接状态。

### 功能特性

- 自动识别多种环境下的 SSH 配置文件（Windows / WSL / Git Bash / Linux）
- 并发测试所有主机，快速获取结果
- 彩色输出，直观展示连接状态
- 支持显示主机注释和实际 HostName

### 使用方法

```bash
# 自动检测 SSH 配置文件
./auto_ssh_test.sh

# 指定 SSH 配置文件
./auto_ssh_test.sh /path/to/ssh/config

# 或使用环境变量
SSH_CONFIG_FILE=/path/to/config ./auto_ssh_test.sh

# 自定义超时时间（默认 3 秒）
TIMEOUT=5 ./auto_ssh_test.sh
```

### 输出示例

```
使用的 SSH 配置文件：/home/user/.ssh/config
共 5 个主机，开始并发测试...
--------------------------------------------------------
[ OK ] server1  # 生产服务器  (192.168.1.10)
[ OK ] server2  # 测试服务器  (192.168.1.11)
[FAIL] server3  # 已下线  (192.168.1.12)
--------------------------------------------------------
所有自动化测试已完成。
```

