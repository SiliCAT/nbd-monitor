# R01 — 实验部署说明（未实机验收）
 
仅供隔离环境。不要覆盖 v0.0.9 生产实例，不允许在用迁移，不删除/重建旧保护目录。需要 Debian Bash、GNU coreutils、util-linux flock、Python 3、systemd（统一 cgroup v2）、qemu-utils、nbd-client。R01 不安装/启动客户端 Observer。

服务端：在干净测试容器内安装 server/ 下的文件（注意 executable 位；nbd-resource.sh 是受信任的同目录库）。/etc/nbd-server.conf 初始为空登记册，仅在确认全新环境时安装模板；/var/lib/nbd-server/resources 必须位于持久卷。不要逐端口 enable nbd-export@.socket；由 Initialize/Publish 管理。systemctl daemon-reload；systemctl enable --now nbd-initialize.service。控制 socket 和 scan timer 由 Initialize Wants 启动。确认初始化状态和持久目录再操作。

客户端：安装 client/usr/local/libexec/nbd-monitor、client/etc/nbd-monitor.conf 及原生 nbd@ 的两个 drop-in，**不安装/启动 nbd-monitor@.service**。沿用原版 nbdtab 格式、发行版 nbd-client 和安全卸载步骤；daemon-reload 后才开始测试。Native 客户端不安装任何项目 L3 drop-in。使用不同测试资源，避免与生产磁盘、设备和 11120 冲突。

示例（镜像由操作者预先准备，必须专用且无其他写入者）：

    nbd-server add 10920 --image /srv/nbd/test.qcow2 --export TEST --mode native
    nbd-server list
    nbd-server publish 10920
    nbd-server show 10920

在 Native 客户端连接、读写、卸载、detach 后，审核服务端退出与释放，才可 unpublish；Managed 用另一个专用镜像和端口，mode=managed，通过原生 nbd@ service 触发 admit/finalize。先验证未发布和重复使用拒绝。失败资源保留保护；R01 unlock 明确拒绝（Q07），不要 rm 状态、重登记、回滚或重新初始化来绕过保护。测试实例隔离保留，不继续使用受保护的镜像。

## R01 交付边界

- I01–I03 代码候选：分离登记、持久、运行记录；公共归属；原协议 Managed Core；保留 timer，核心自行审核期限；只读最小视图。
- 新持久提交 helper 使用 Python os.fsync 文件/父目录；原生证据 helper 检查 socket fd 3、同 Invocation、PID/start 与 cgroup v2。真实容器 cgroup 路径、systemd Job/Invocation 状态、目录同步语义均须 R02 实测。若不能确认则拒绝，不采用 PID 消失作为替代。
- 不支持旧格式迁移、未知残留自动恢复、半成品 Publish 自动补完、Unlock（含同 Boot）、Observer、生产回退。保留 Q01–Q12；R03 完成 Observer/部署与修复 R02 缺陷。
- 未执行真实 NBD I/O、冷启动、断电或原协议实机回归。VERSION=0.1.0 仅目标实验版，不能部署生产。
