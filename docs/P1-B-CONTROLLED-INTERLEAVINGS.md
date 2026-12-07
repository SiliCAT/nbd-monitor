# P1-B — 最后竞争边界（受控实机候选）

产品 pin b72dc699430b870bc46cbc18933e64ab2e6c4360。仅新分配 L1 实验资源，固定 Sandbox00/ct:nbd-test-r04，历史八份保护及四份 audit 不操作。两项，不需 --shared，不改产品，不重新部署。R12 已完成 P1-A，见回执。此处为受控时序注入，非自然竞争概率/完整 E3。

| Case | 实际业务及确定性控制 | 判定 |
|---|---|---|
| Q03-PUBLISH-REVERSE | 原已发布新 Clear/Idle 资源；单次实际 installed nbd-server unpublish 通过现有 NBD_SERVER_SYSTEMCTL 入口委托真实 systemctl；只在目标 stop 命令前暂停，原 Gate 已关闭、R 已释放、持久 publish=yes、原生 Socket 仍 active；独立真实 TCP control Admission 重叠；继续真正 stop 和正常持久 No/退役。 | Admission not_published、Core hash 不变、两个业务不同时成功，原监听关闭，独立重新 Publish 得新身份及合法预约/释放。 |
| Q08-LATE-SNAPSHOT | 新 managed observe=yes 实际 Core/I/O；真实 installed request handler 直接读取同一运行期事实，先真实 active reply，完成原快照后在旧 H 的 flock 之前暂停；旧轮合法关闭、真实新轮启动并 heartbeat；恢复真实旧 H 取得与写入。 | 原旧观察 last_cs 实际增加（不可仅因未写入判 PASS），原路径绑定旧 Session/Run；新 Core hash、新观察 last_cs/source 不变，当前 heartbeat/I/O/正常收尾。 |

仅对单次测试进程有效的私有 root0700 /tmp/M2-p1b.* shim，不修改任何已安装脚本、unit、全局 PATH、业务状态档案或系统时间。其他原生调用委托真实命令，190秒有界屏障；cancel/超时不执行被暂停的 native stop 或旧 H 写。Unpublish 中断可能留下 closed Gate，保留证据并调查，不自动重开或解除。旧 heartbeat 使用实际 request handler 的直接 stdin，不等于旧 TCP 控制服务延迟；新 heartbeat 和 Admission 经真实控制 Socket。原观察文件允许晚写入，不能将它当作新轮状态；扫描独立 gap 可变化，比较新 last_cs/source 与身份，不把独立变化当污染。远端未知或权威冲突 SAFETY STOP；无实际晚写或屏障过期 INCONCLUSIVE。仅证实选定时序，不证明所有 Acquire/Finish 竞争或网络黑洞。

计划：
    
    CASES=Q03-PUBLISH-REVERSE,Q08-LATE-SNAPSHOT
    bash tests/qualification/run.sh --case "$CASES"

最终 CI 通过并审核计划后追加 --execute。保留完整证据及每项 paused.log；没有 PASS 不能宣称完成。

## 首次实机及复验修订（2026-12-07）

见 [P1-B 首次实机及调查回执](P1-B-LIVE-VALIDATION-2026-12-07.md)。Q03 已 PASS，不重跑。Q08 原 FAIL 保留；仅在旧 H 建立、真实新 Core 建立后且释放旧 H 前，用真实客户端 TCP Heartbeat 有界重试（最多5次、每次等待2秒、60秒重试调度窗口；单次远端调用仍受原 transport timeout 约束，非硬60秒总时限）。读取实际 H 原子档案，要求 last_cs 新增/递增、last_source=heartbeat、healthy、当前 Core 身份与 Held/Occupied 不变；缺失允许重试，证据不明 INCONCLUSIVE，身份/transport STOP。暂停屏障、190秒上限、真正迟到写入及隔离断言、最后恢复断言原样保留。无产品或安装改动。复验仅 `bash tests/qualification/run.sh --case Q08-LATE-SNAPSHOT`，CI 成功后再追加 --execute。


## 最终复验

[定向复验及 P1 收口](P1-B-RETEST-AND-P1-CLOSE-2026-12-07.md)：11096 Q08 PASS，实际旧 H 迟到写入与新轮隔离均成立，CI success。P1-B 两项取得 E2，原 FAIL 保留，P1 原定工作完成；不关闭 Q、不生产发布。
