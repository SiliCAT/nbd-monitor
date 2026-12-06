# R01 — 实验部署说明（未实机验收）
 
仅供隔离环境。不要覆盖 v0.0.9 生产实例，不允许在用迁移，不删除/重建旧保护目录。需要 Debian Bash、GNU coreutils（`sync FILE` 支持文件及目录 fsync）、util-linux flock、systemd、qemu-utils、nbd-client。不额外依赖 Python 或自行读取 cgroup 文件系统。R01 不安装/启动客户端 Observer。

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
- 持久提交直接使用 Bash + GNU Coreutils：同目录临时文件写入 → `sync FILE` → 原子替换 → `sync DIR`；删除后同步目录。每步检查结果，不以同步失败后可见的新值冒充可靠提交。不新增持久状态结构或 helper。
- Acquire 保留 `LISTEN_PID`、`LISTEN_FDS=1`、匹配的 systemd InvocationID/MainPID 及现有发布/归属审核，不自行核验 Socket FD 属性。依赖受控 unit 定义及 systemd 的 socket activation。
- Release 仅对原生成功退出（success/exited/0）、同 InvocationID 的 stop-post、MainPID=0、ControlPID 为当前 Finish、原 PID/start 已结束的路径确认；异常或事实不足时保留归属及保护，不自行遍历 cgroup。依赖受控 `KillMode=control-group` 和前台 exec QEMU。正常路径证据充分性、真实 systemd 属性及持久卷同步语义仍须 R02/M2 实测；不是单凭 PID 消失或退出码授权。
- 不支持旧格式迁移、未知残留自动恢复、半成品 Publish 自动补完、Unlock（含同 Boot）、Observer、生产回退。保留 Q01–Q12；R03 完成 Observer/部署与修复 R02 缺陷。
- 未执行真实 NBD I/O、冷启动、断电或原协议实机回归。VERSION=0.1.0 仅目标实验版，不能部署生产。
