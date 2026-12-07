# R06/R08 — M2 L1 自动化资格验收工具

依据 [M2 实施规范](../../docs/M2-IMPLEMENTATION-SPEC.md)。本轮只增加测试资产、CI 与文档；不改产品、时间参数、正式安装方式或 M1 冻结 SHA。R07 主候选 c923c60050e419240ae24e6c3dd7ecede2d3fcac（产品目录及实际安装文件按此校验）。全部 Q 仍 OPEN。

## 1. 运行入口

在 Sandbox01 的仓库 checkout 中：

    export GIT_PAGER=cat
    git switch iteration/v0.1.0
    git pull --ff-only
    git log -1 --oneline
    bash tests/qualification/run.sh --all

默认只列举计划，不访问 Incus/SSH。全量执行经批准后，在同一终端运行：

    bash tests/qualification/run.sh --all --execute --shared

--shared 显式批准本轮固定实验容器的普通 Initialize restart、暂停/恢复 Scan、受控容器 restart；不包含宿主重启或真实断电。省略它，共享域用例记录 DEFERRED。使用前确保整个专用实验环境由本操作者独占，网络、存储、镜像及设备均不与生产冲突，无其他管理者/自动化连接。此工具不安装、升级或修复现有部署。预检失败时先保存日志，不通过删除状态或降低准入检查重试。

    bash tests/qualification/run.sh --group Q05,Q09
    bash tests/qualification/run.sh --group Q05,Q09 --execute
    bash tests/qualification/run.sh --regression /tmp/NBD-M2-.../results.tsv
    bash tests/qualification/run.sh --regression /tmp/NBD-M2-.../results.tsv --group Q05 --execute

--regression 从显式结果 TSV 选择 FAIL/INCONCLUSIVE/BLOCKED/SAFETY STOP；--group 可合并新用例。它不是自动修复或重启历史失败资源。每次用新实验资源，先审查上轮现场与产品候选。R06 固定 M1 代码，R08 修订后必须审核新版本 pin 和受影响的断言，不能跳过校验。计划接口和后续重复测试可复用，不声称现阶段可针对任意候选自动安装。

## 2. 初始平台和安全范围

固定 ct:nbd-test-r04 / 172.19.19.38、Sandbox00 / silicat@172.16.16.190（数据路由源 172.19.19.190）、nbd0。只使用 /srv/images.nbd 上唯一新建 M2.XXXXXXXX 目录，11040～11299（排除 11120），逐个检查登记、持久、运行、观察文件及 socket 冲突；不使用 R04 的八个镜像，不修改 R02 容器，不自动 Unlock。已知历史 10930～10934 No/Clear/Idle，10935～10937 Yes/Blocked/Idle。预检要求历史定义、保护、实际版本及系统状态符合预期。历史持久档案 hash 在每用例前后核对。若共享状态未知或远端超时/失联，停止后续变更，不尝试强制恢复。

默认用例串行，内部并发仅限指定竞争样本。每个用例独立 subshell；局部断言 FAIL 后在共享 guard 成立时继续独立用例，设备被占用则阻断后续设备用例；共享 guard 失效则 SAFETY STOP。不是证明任意故障可隔离，采取保守阻断。独立测试的入口前提不满足或命令失败分别记 BLOCKED/INCONCLUSIVE，不计 PASS。使用真实 systemd 与控制通道，保留固定产品期限。R06 不修改已部署产品以插入接缝。R05 的持锁时间问题改用 readiness/release 和确认冲突码 75；超时仅约束工具，不替代产品期限。

初始矩阵 24 个登记 ID：13 个默认实机用例、3 个需显式共享窗口、8 个明确延期项目。另有 10 个完全隔离的 E1 部分提交夹具（见第 4 节）。这不是 24 项 E2，也不意味着所有 Q 均具备完整覆盖。

| 实机用例 | 核心证据 |
|---|---|
| Q01-STATIC | Add/Modify/Publish/Unpublish/Remove 静态分离、保留镜像 |
| Q01-ADD-RACE | 两个不同定义并发写入及独立身份 |
| Q04-ALIAS | 同 inode 硬链接的冲突拒绝 |
| Q03-RESERVE-RACE | 实际 TCP 并发预约、同轮幂等、Held 拒绝 Unpublish |
| Q09-EXPIRY | 真实 30s、空闲 Scan、not_started receipt、旧 Session 拒绝 |
| Q05-CORE | 实际 Managed data I/O、无观察安排、同轮 normal receipt |
| Q05-REPLAY | 新 Held 下旧 Confirm、150s 历史响应资格、档案不变 |
| Q08-OBSERVER | 真实 worker SIGKILL、Gap/Recovery、Core I/O 及正常退出 |
| Q08-H-LOCK | H 持锁握手、独立资源真实到期、核心档案不变 |
| Q03-FAULT | 专用 QEMU SIGKILL、Blocked、客户端真实 failed、Unlock 拒绝 |
| Q05-CLOSING | 真实原生 attach/detach，手工合法 Close，120s，迟到 Confirm |
| Q10-READONLY | Status/show/check 对预约权威事实无副作用 |
| Q09-SCALE | 8 个同时发布但非同时活跃资源的初步开销样本 |
| Q06-INIT-RESTART | 普通 Initialize restart 保留 Epoch 与持久档案 |
| Q09-EVENT-EXPIRY | 停 Scan 后只读、过期实际 Export 拒绝、恢复 Scan |
| Q06-COLD | 容器受控 restart，新 Epoch、全持久 hash、Blocked 不开放、新正常轮 |

未安装 Observer 的干净客户端以及干净 Native systemd 组合仍复用 M1 证据并等待后续平台验证，R06 不为了切换模式在线删除全局 Core hooks。Q05-CLOSING 为真实原生事实和手工协议，不是自动 Finalize 故障矩阵。真实独立数据竞争、控制丢包/keepalive 网络注入、中央日志端、实际存储 I/O 停滞/断电、完整合法 Unlock、安装迁移回退、非当前生产目标显式延期。下一轮按问题与平台条件扩充，不假定这些是 Q 的全部子项。

## 3. 输出、回归与资源保全

每次执行创建 /tmp/NBD-M2-时间.随机目录，包含：

- run-info：固定 product SHA、工具 HEAD、端点、新镜像目录、客户端配置备份；
- preflight.log、history.sha256、installed.sha256、nbdtab.before：原始基线；
- allocations.tsv：先登记端口/case/image，再创建镜像；别名用例另有同目录 alias；
- CASE.log：命令、实际回复、断言、端口档案、原生 unit、客户端状态及 Journal；
- results.tsv：case_id、关联 Q、scope、结果、rc、耗时、原因；用于回归选项与人工问题台账；
- STOP：共享状态/传输不可信标识，阻断后续变更。

保留输出目录并复制至持久审计位置，/tmp 不保证跨重启。不要提交完整未脱敏日志。用户可上传综合终端输出及 results.tsv、相关 case.log。回执中的缺陷编号、P0/P1/P2 和证据等级在日志审核后确定，运行器不自动裁定 E3 或关闭 Q。若退出非零并不意味着全部用例均失败；查看实际 TSV。只有 PASS/DEFERRED 时程序可退出 0，不代表完成所有资格验收。

所有新镜像、失败及成功后的业务档案默认留存，不自动删除。仅静态用例按合法 Remove 退役定义，保留镜像。正常用例合法 Unpublish；故障样本原样隔离。配置 /etc/nbdtab 逐次仅改 nbd0，原文件本地及客户端备份保留；最终映射留在最近测试资源，不自动启动，也不盲目恢复配置。若客户端仍连接、Observer 未停止、timer 未恢复或共享事实不可信，先审核日志，不自动强制清理。试验隔离、回收、合法恢复与下一次重复使用需显式确认。

## 4. 确定性检查（E1）

    bash tests/qualification/selftest.sh
    # 只在隔离 CI 或经批准的独立 root 测试环境：
    sudo bash tests/qualification/fault-smoke.sh

selftest 不访问 L1，检查 Bash 语法、计划/Q/回归选择、无远程访问、局部 FAIL 后继续、errexit、设备前置阻断及共享失败停止。fault-smoke 在独立临时目录中使用真实冻结 Bash 产品、模拟 systemctl、定向 sync 错误及合成 Ready，覆盖 Add 文件/目录同步、Remove 目录、Publish 目录、Held 文件/目录、Block 文件、预约 Clear 目录、normal Clear 文件/目录失败及同轮有限重试。不会修改实际 systemd、产品配置、内核 NBD 或真实持久档案。合成档案不是真实原生证据，不代替真实设备失电。每项独立运行并打印结果；错误必须分析是测试工具还是产品，CI 通过也仅 E1。既有 R01/R03 smoke 继续执行。

## 5. R06 出口

R06 交付首轮测试候选及 CI 检查；[R07 实机回执](../../docs/R07-LIVE-VALIDATION-2026-12-06.md) 16 PASS、8 DEFERRED。R08 第一批只修订 F02/F03/F06，不修改 M1 产品，不启动生产迁移或解除历史保护。

## 6. R08 证据与效率修订（F02/F03/F06）

- 逐用例读取完整 allocations.tsv（独立 FD），一次 server 批量采集所有端口，独立 client 批量采集；显式 ABSENT 与逐端口 EVIDENCE_PORT_OK，evidence.tsv 汇总预期/实际采集及远端返回码。证据不完整时原业务 PASS 降为 INCONCLUSIVE，FAIL 或 SAFETY STOP 不被覆盖。零端口用例仍采集双端和 Journal。
- CASE.server.log、CASE.client.log 保存详细证据，CASE.log 保留业务断言与证据索引；每次 guard 的完整 inventory、历史 hash、unit/卷检查及安装快照另存 CASE.guard.随机文件，终端不再重复打印完整 List。直接业务命令的输出不压缩。双端各自取 epoch 秒作为 Journal 起始时间，不使用固定尾部行数；边界秒可能重叠，不能证明日志持久性。受控重启之前另存 CASE.server-before-restart.log，避免旧 volatile Journal 随重启消失；若预采集失败则不重启。
- inventory 合并远程解析与 List，unit/卷/IP 合并，安装文件与 systemctl cat 按端批量；端口搜索按本轮 ledger 单调推进并在一次远程调用内检查实际候选，不逐端口往返；分配先写 ledger 再建镜像。保留每用例前后 guard、原业务断言和产品时间；不使用并发执行独立实机用例提高速度。新增固定保护校验 11052/11053（R07 持久 SHA256），不得变更历史样本。
- 本轮不自动删除或迁移历史证据，不宣称补回 R07 缺失的 10 个逐端口快照。实际远程耗时改善需在后续代表性实机验证，不以 CI 模拟计为 E2。现有 16 个 R07 PASS 不要求全量重跑，R09 结合扩展用例选择代表性回归。

## 7. R08 第二批资产与 R09 选择

新增四项实机候选（全部尚未执行）：

| Case | 新增实机证据 | 范围 |
|---|---|---|
| Q09-HISTORY-RETIRE | 当前终态保留、真150s、合法新轮触发历史 Session/Run 实际删除 | device |
| Q09-REPEAT | 六次实际 Core 连接、逐轮身份/数据/退出快照 | device |
| Q04-UNRELATED-R | 无关资源 R 锁持有前后均确认，本轮正常退出 | device |
| Q10-CONTROL-RETRY | 专用容器控制 listener 短暂停止，真实 Admission 与 Close 重试、同轮正常 | shared |

矩阵扩至20个实机候选（其中4个需 --shared）、8个延期。第2节的24项是R06/R07历史基线。控制 listener 中断只验证连接拒绝/恢复，不代替网络黑洞、末次回复丢失、TCP keepalive 或独立双客户端故障。--shared 还显式包含本项受控 listener 停启；整个专用容器必须独占且无其他活动轮次。中断由脚本 trap 尽力恢复基础设施，不强制修改业务状态；若运行器被不可捕获信号终止或远端失联，须只读审核再由管理员恢复 listener，不默认继续测试。

新增 --case ID,ID 精确选择，可与 --regression/--group 取并集；--all 为全部。未知 ID 拒绝。建议 R09 将多资源证据及受控重启回归与四个新用例放在同一轮，而非全量重复 R07。候选清单（先只读列计划）：

    bash tests/qualification/run.sh --case Q01-ADD-RACE,Q08-H-LOCK,Q09-SCALE,Q06-COLD,Q09-HISTORY-RETIRE,Q09-REPEAT,Q04-UNRELATED-R,Q10-CONTROL-RETRY

经审核再加 --execute --shared。R09 产品 pin 保持 M1 c923c60；四个新增实机候选尚未取得实际证据。不要用 --all 无必要重复16项历史用例。回归上轮异常须根据实际影响扩充；R09 不包含合法 Unlock。

新增 E1：Unpublish 目录同步失败；Held 后 ownership、Session、current 的运行档案替换失败；normal handoff=done 写入失败；历史 L3 退役后 Run 删除失败。合计16项夹具，仍非实际失电或真实原生事实。Q07 专项设计见 [Unlock 草案](../../docs/M2-UNLOCK-DESIGN-DRAFT.md)。

## 8. R08 第三批：原生队列研究（Unlock v0.3）

[原生队列研究设计](../../docs/R08-NATIVE-QUEUE-EXPERIMENTS.md)。新增 Q03-NQ-FLUSH（device）与 Q03-NQ-RESET（shared），共22个可执行候选、5个共享窗口、8个延期。两项均使用全新分配资源；不会写产品权威档案、安装测试 unit 或实施 Unlock。--shared 还明确授权 Q03-NQ-RESET 在新建且已真实 Blocked 的实验资源上受控停止/启动及重启原数据 Socket；不涉及其他资源。发生失败保留现场，不自动重试或恢复 Socket，不影响已存历史保护。后续 Q06-COLD 若获授权仍须经过原有 quiet_shared 审核。

R09 推荐计划（四项工具代表性回归、四项新增业务、两项 NQ；运行顺序由登记矩阵决定，冷启动在最后）：

    bash tests/qualification/run.sh --case Q01-ADD-RACE,Q08-H-LOCK,Q09-SCALE,Q06-COLD,Q09-HISTORY-RETIRE,Q09-REPEAT,Q04-UNRELATED-R,Q10-CONTROL-RETRY,Q03-NQ-FLUSH,Q03-NQ-RESET

审核后追加 --execute --shared。不必重复 R07 全量。NQ 失败或不确定并不自动说明产品缺陷；必须区分真实越权、安全拒绝、内核/systemd 行为与实验编排不足。Q07-RECOVERY、完整独立客户端竞争仍延期。CI 只验证语法与选择，不等于实际 TCP/Socket 证据。

## 9. R09 回执与工具收敛

[R09 实机回执](../../docs/R09-LIVE-VALIDATION-2026-12-06.md)：10 PASS、20/20 COMPLETE，累计2301s；F02/F06 代表性回归通过，F03 主体通过。Q10-CONTROL-RETRY 仅收敛终端打印（仍保留完整采集及原有断言），不单独重跑。11078 纳入固定历史 guard，未授权解锁。22个不同实机候选均已有代表性实机证据；不等于全部 Q 完成。下一轮按 Unlock 实施及影响范围选择，不能直接绕过冻结 pin。

## 10. R10 定向补充边界（候选）

[R10 实验计划](../../docs/R10-BOUNDARY-EXPERIMENTS.md)。新增7个实机候选（合计29个，原22个不重复），其中 FOREIGN-FAULT 与 COLD-HELD 需明确 --shared。产品仍固定 M1 c923c60；不实现 Unlock，不制造权威档案，不重置任何历史保护。优先验证实际活跃 QEMU 退出后的等待队列。

    CASES=Q03-NQ-NORMAL,Q03-NQ-FAULT,Q03-PUBLISH-RACE
    CASES+=,Q04-FOREIGN-FAULT,Q08-LATE-HEARTBEAT
    CASES+=,Q09-R-DEADLINE,Q06-COLD-HELD
    bash tests/qualification/run.sh --case "$CASES"

审核最终 CI 和计划后追加 --execute --shared。COLD-HELD 必须为本轮末项；其合法遗留 Held 不自动清除，现有 quiet_shared 将拒绝之后的共享实验，需后续按真实遗留身份审核并明确新窗口。8个延期项仍延期。NQ 原生实测若没有形成实际等待队列，记录 INCONCLUSIVE；不可用已接受连接的关闭冒充 FlushPending 清理证据。

## 11. R10 回执与 R11 前置

[R10](../../docs/R10-LIVE-VALIDATION-2026-12-06.md) 7 PASS、8/8 COMPLETE；11041/11085 纳入固定历史保护。仍不授权操作任何历史样本；旧 quiet_shared 不允许 Held，下一轮需针对遗留 Held 安全准入。R11 v0.4 选择直接利用 FlushPending，不实现主动 Restart/transition。旧运行器仍固定 M1，禁止对新产品直接绕过 pin。

## 12. R11 产品候选定向验收（新 pin）

[部署及定向验收](../../docs/R11-UNLOCK-QUALIFICATION.md)。产品 pin 改为 b72dc699430b870bc46cbc18933e64ab2e6c4360，原 M1 安装不通过预检，不能跳过。R11 仅修改两份服务端业务文件，需在专用实验环境按文档安全部署。新增四项 Q07：REFUSE、UNLOCK-IDLE、UNLOCK-OCCUPIED、LEGACY，共5个新资源。仅本次分配 ledger 的新资源允许真正人工解除，不触及历史8份保护。Q07-LEGACY 末项需 --shared；已固定11085 Held 仅在精确身份/hash、legacy、无当前/发布/监听且其他原生安静条件下允许共享窗口，不允许其他 Held。仍有8个延期；Q07-RECOVERY 代表剩余矩阵及另行授权的历史样本，不等于四项已覆盖全部。CI 32 E1 PASS，不等于 E2。禁止生产部署。

## 13. R12 冻结

[R11 实机回执](../../docs/R11-LIVE-VALIDATION-2026-12-07.md) 4 PASS，5/5 COMPLETE；[R12 冻结](../../docs/R12-FREEZE-AND-QUALIFICATION.md) 产品 pin 不变。F01 工具阶段诊断及 `deploy-r11-lab.sh --verify-current` 只读验证；不重复部署、不重跑33项历史用例。适用的最终候选回归、剩余平台及故障矩阵待安排。
## 14. P1-B

[P1-A 实机](../../docs/P1-A-LIVE-VALIDATION-2026-12-07.md) 4 PASS。新 [P1-B](../../docs/P1-B-CONTROLLED-INTERLEAVINGS.md) 两项（共35个可执行 ID），`--case Q03-PUBLISH-REVERSE,Q08-LATE-SNAPSHOT`；无需 --shared。仅单进程时序 shim，真实 installed 产品及真实权威/原生业务，旧 heartbeat 直接 handler，非自然竞争。等待最终 CI，产品不变，不重新部署。
