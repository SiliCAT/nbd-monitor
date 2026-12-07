# NBD v0.1.0 — M2 Production Qualification Backlog

日期：2026-12-07；状态：**OPEN / R12 产品冻结，P1 原定工作完成，未获生产准入。**  
基准：[M1 冻结声明](M1-WORKING-PROTOTYPE.md)，产品 SHA c923c60050e419240ae24e6c3dd7ecede2d3fcac。权威范围来自 [实施与验收计划 §10、§11](IMPLEMENTATION-AND-VALIDATION.md) 及 [技术约束](TECHNICAL-CONSTRAINTS.md)。本台账更新已获证据与剩余准入条件，不重新定义 K 或业务契约，也不承诺全部专题在一个轮次完成。

## 1. Q01～Q12 准入台账

E1 为代码/确定性证据，E2 为代表性实机，E3 为审核批准的完整适用矩阵；子项可有不同证据等级。全部 Q 保持 OPEN。优先级安排为建议，须后续批准；P0/P1/P2 按原计划缺陷分级，不将未测项目一律判为已知 P0。

| ID / 关联 K | M1 可复用证据 | M2 剩余交付与验收门槛 |
|---|---|---|
| Q01 Add/Remove 部分提交；K-R-02～04、K-G-06 | R02/R04 静态管理、端口复用；R03 空锁与真实残留确定性 | 定点中断 Add（状态先于登记）/Remove（登记先于状态）；孤儿保护与缺失拒绝、合法补完/退役；身份与重用、重试、目录扫描；不能自动重建未知权威档案 |
| Q02 持久提交/断电；K-P-04、K-G-06、K-T-02 | GNU sync FILE/parent 实际正常路径；R01 文件/目录同步错误，R03 持久 No 失败拒绝；R05 受控重启 hash 一致 | 实际持久卷、容器与底层存储 fsync/rename/目录同步语义；Held/Blocked/Clear、Publish/Unpublish、Add/Remove 中断；受控断电验证，不以 mock 或正常重启替代；不误报提交成功，不因断电越权 |
| Q03 原生激活/释放/队列；K-U-02～04、K-O-03～04、K-T-03 | Native 正常 Release、R05 过期 Export 与异常拒绝、并发 Admission | Unpublish/Acquire 竞争、重复或排队原生连接、迟到 Finish、PID/Invocation/服务生命周期边界、异常后合法重用；保持未知拒绝，不把 PID 消失单独视为释放 |
| Q04 资源隔离/身份；K-ID-01～04、K-G-04～05 | 同镜像冲突、新 Resource ID、H 锁下独立资源主动裁定 | 路径别名、dev/ino、端口复用、无关镜像缺失/配置异常、无关资源锁与故障不阻碍旧收尾；实际支持的存储拓扑，禁止外部违规替换后自动适应 |
| Q05 正常裁定/Clear；K-P-03～04、K-L-04、K-T-03 | 双端 normal、receipt/done、旧 Confirm 不清新 Held；真实迟到 Confirm 拒绝 | 分阶段提交故障、normal→durable Clear+receipt→done→complete 的有限同轮补完；冲突、精确重放窗口、错误响应兼容；禁止重写历史裁定或清除新保护 |
| Q06 冷启动/遗留；K-U-05、K-P-06、K-M-02 | R05 容器受控重启、新 Epoch、9/9 hash、三份 Blocked 拒绝开放、合法发布恢复 | 宿主冷启动、普通 unit restart、初始化部分失败/重复、真实活跃 Held/异常遗留及突然断电；保护保留，不恢复旧 Session、不把 /run 空或新 idle 当授权 |
| Q07 Unlock；K-P-06、K-O-04、K-L-04 | R02/R05 Blocked，deferred unlock 安全拒绝（能力 E0/E1） | 明确同 Boot/跨 Epoch/跨 Boot 合法目标、原生释放与外部存储审核；持久解除及失败保全；不更改历史、不自动发布、不通过绕过保护回收镜像；可操作 SOP |
| Q08 Observer 故障；K-H-01～03、K-L-05～06 | R04/R05 缺失、停止、Recovery、H 锁、长时间存续；R03 损坏观察档案确定性 | 进程启动失败/崩溃、观察写入失败、网络失联、迟到 binding/heartbeat、观察配置身份损坏、H 阻塞/不可中断 I/O、未安排不误报；确认双端身份和核心档案不变 |
| Q09 时间/触发/清理；K-T-01～03、K-S-03～04 | 真 30s/120s；停 Scan 自审、恢复主动裁定；R05 顺序与正常争用日志收敛；R04 旧 Confirm 保护新 Held | 真锁等待、持久 I/O 预算、所有 deadline 临界点及阻塞后重新取时、Scan 规模/负载/迟到/单项失败、真实网络迟到；按需历史清理及重放边界、故障记录保留。不得引入独立裁定定时器或缩短原业务阈值 |
| Q10 原协议与日志；K-L-02～06、K-S-01～05 | R02/R04/R05 正常/异常/只读/代表性重放；F04 Run 身份通过 | 建立旧 T01～T06-A 与补充边界映射，含 Issue #2 keepalive 及 C1 中央日志交付适用部分；通信恢复/幂等/错误语义、Status/Report、双端身份、分类与日志兼容，审核 .device 警告但不无谓改发行版 unit |
| Q11 生产迁移/回退；K-M-01～03、K-U-05 | R02/R04 干净隔离安装，R05 静态窗口四文件更新 hash 不变 | 正式可重复安装、root 属主及权限、旧配置/enable 清点、安全静态切换、旧证据保全、持久卷布局、失败回退不忽略新版保护；书面部署/恢复 SOP、批准的分批迁移；不混用运行状态 |
| Q12 目标原生客户端；K-U-03～04、K-O-04 | Debian Linux Native E2；其他平台未验收 | 仅对计划生产使用的目标原生客户端验收兼容、拒绝、安全退出、重连及回归；WNBD 单独安排；Dracut NBD Boot 不在本轮。未计划使用的客户端不必阻断已证明的范围，也不能宣称已支持 |

## 2. 工程执行策略与依赖关系

2026-12-06 已确认 [M2 实施规范 v0.1](M2-IMPLEMENTATION-SPEC.md)：Q01～Q12 是验收维度，不是串行工程轮次。实际采用现有平台优先、广覆盖自动化测试、集中收敛和滚动回归；以下原专项依赖及安全优先关系继续有效，但不要求逐 Q 收敛后才开展其他独立测试。补充平台按实际缺口另行安排；本台账所有 Q 仍 OPEN。

先审核安全契约和关键失败点，再把测试合并为少量可重复场景。Q01～Q07 与 Q09 的安全部分优先，Q07 的合法恢复以持久和原生事实可信为前提；Q08、Q10 用于观察和既有协议/日志回归，可与相关安全样本共享；Q11 最后整合迁移/回退与生产 SOP；Q12 根据真实目标组合决定。Q02 的真实断电与 Q06 的宿主/异常冷启动须使用独立实验资源，经确认后开展。不能为了节省轮次或追求测试通过而降低技术约束。若发现 P0，应立即暂停有风险的开放路径，而非排到队尾。

每个专项回执至少写明代码 SHA、适用 K、样本环境与前置条件、触发、真实系统/数据/档案证据、预期与实际、PASS/FAIL/INCONCLUSIVE/DEFERRED、证据等级、遗留风险和开放范围。已有 M1 证据可复用但不能冒充 E3；重复测试按风险与改动影响批准，不机械重做历史 53 PASS。

## 3. 特别观察台账

| ID | 事实 | 归属 |
|---|---|---|
| O01 | R04 到期裁定延迟 22.04s；R05 H 锁实验 0.23s。单样本，不是 SLA；其他 R05 较长延迟包含主动暂停 Scan | Q09 |
| O02 | 观察 Gap 记录可能迟于 30s，含 H 锁人为占用；长期中断不影响本次 Core | Q08/Q09 |
| O03 | 原生 .device Before 警告持续；未见本轮业务受影响 | Q10，P2 |
| O04 | R05 受控容器重启后旧运行期档案不再存在，持久 Blocked 仍在；真实掉电及活跃 Held 尚缺 | Q02/Q06 |
| O05 | 历史 Session/Run、Observation/binding 的按需清理与精确重放、长期资源占用仍须定量审核 | Q05/Q08/Q09 |
| O06 | F01 安装与预检疏漏已在隔离部署消除，正式可重复安装及迁移未实现完整准入 | Q11 |

F04 已取得实机回归；F05 属原设计语义，不另开不必要代码业务。F02/F03 的复杂边界随 Q06/Q01 验收，不重复计作独立故障。

## 4. 保留的故障研究样本

| 环境 | 端口 | 持久故障 |
|---|---|---|
| R02 ct:nbd-test | 10922 | server_exit_unconfirmed |
| R04/R05 ct:nbd-test-r04 | 10935 | close_timeout（迟到 Confirm） |
| R04/R05 ct:nbd-test-r04 | 10936 | server_exit_unconfirmed（QEMU SIGKILL） |
| R04/R05 ct:nbd-test-r04 | 10937 | close_timeout（主动 Scan） |

R05 三份保护仍携带旧 Epoch e906ae3975b44474a6b87a50aa50bf84，重启后运行 Epoch 24ac86dd2d6342fd9364849f83f5224e；新 idle 不授予访问。原始 Session/Run/Protection 身份详见 [R05 回执](R05-LIVE-VALIDATION-2026-12-06.md)；旧 /run 证据保存于重启前日志。保留镜像、持久档案、日志与配置备份，不清除、解锁、Remove 或重登记，不通过快照回退绕过保护。R02 现场也不动。只在合法恢复专项获得明确批准并满足契约后进行相应操作。

## 5. 最终生产准入门槛

遵照实施计划 §11.4：目标部署组合取得适用 E3；Q01～Q11 对已开放生产能力的适用部分均完成，Q12 依目标使用范围审查；未解决安全缺陷为零且证明充分；协议、时间、只读、观察及日志回归；真实持久性与冷启动保护；可操作的合法 Unlock、迁移及不绕过保护的回退步骤；明确发布安排、外部存储纪律及审计证据。不能测的项应阻断相应开放或经过正式适用范围审核，不能标为 PASS。

本台账保留 M1 后的剩余工作范围，M2 已启动，不代表 Q 关闭或生产发布。正式合并 main、tag/release、生产升级均需另行批准。

## 6. R06/R07 增量证据

[R07 实机回执](R07-LIVE-VALIDATION-2026-12-06.md)：16 E2 代表性用例 PASS、8 DEFERRED；R06 十个 E1 夹具通过。Q01/Q02/Q05 部分提交仍限 E1；Q01/Q03/Q04 并发登记/预约/硬链接取得 E2；Q05/Q09 重放资格、真实期限与 Q08 worker 崩溃取得增量 E2；Q06 普通 restart 与受控容器重启取得 E2；Q07 只验证拒绝，合法 Unlock 尚未实施。新增保留样本 11052（server_exit_unconfirmed）、11053（close_timeout），均跨 Epoch 保留。F02/F03/F06 为测试工具修订，不关闭 Q；其他剩余门槛不变。

## 7. R08/R09 增量证据

[R09 实机回执](R09-LIVE-VALIDATION-2026-12-06.md)：10 PASS、20/20 采集回执，22 个不同实机用例累计获得代表性 E2；16项 E1 夹具及离线回归 CI 成功。Q03 原生等待队列 FlushPending、Stop/Start、Restart 取得有限 E2（非独立客户端完整矩阵）；Q04 无关 R 锁隔离，Q05/Q09 真实历史退役与六次连续轮次，Q10 实际控制监听恢复，Q06 47份持久文件跨 Epoch hash 一致。R07-F02/F06 通过代表性回归；F03 主体通过、局部输出修订待例行回归。新增11078 为遗留 server_exit_unconfirmed，固定 hash 守卫；仍禁止解除历史样本。Q07 未实施，所有 Q OPEN，剩余准入门槛不变。

## 8. R10 增量证据

[R10 实机回执](R10-LIVE-VALIDATION-2026-12-06.md)：7 PASS、8/8 COMPLETE，累计29个不同用例。Q03 活跃 QEMU 正常/异常退出的原生队列证据支持被动 Unlock；竞争仅 Admission 获胜方向。Q04 无关资源路径故障、Q08 旧心跳、Q09 跨真实期限 R、Q06 遗留 Held 均有 E2。Q07 正式进入 R11，不关闭 Q，不改变 E3/生产门槛。11041/11085 新固定历史保护。

## 9. R11/R12 冻结及剩余资格

[R11 实机回执](R11-LIVE-VALIDATION-2026-12-07.md)：4 PASS、5/5 COMPLETE、四种人工解除；产品冻结 b72dc699430b870bc46cbc18933e64ab2e6c4360（M1 证据仍归 c923c60）。用户确认方案 A：Unlock 与 Publish 严格独立。32项 E1；累计37次 PASS、33个不同用例，跨两个产品底本，不等同最终候选全矩阵。R11-F01 为部署工具中断诊断；R12 仅工具补强，待离线/后续实机回归。八份历史保护不变。具体 Q01–Q12 差距、审计保留、目标平台与迁移门槛见 [R12 冻结及最终资格收敛](R12-FREEZE-AND-QUALIFICATION.md)。所有 Q 仍 OPEN，未宣布 E3。
## 10. P1-A / P1-B

[P1-A](P1-A-LIVE-VALIDATION-2026-12-07.md) 4 PASS，当前 pin 四类 Clear receipt 代表性 E2；累计41 PASS、33不同用例。新增 [P1-B](P1-B-CONTROLLED-INTERLEAVINGS.md) 两个受控实机竞争候选，Q03 reverse / Q08 late snapshot，待实机；所有 Q OPEN，原延期不取消。


[P1-B 首次实机及调查回执](P1-B-LIVE-VALIDATION-2026-12-07.md)：Q03 reverse PASS，Q08 late snapshot FAIL（尚未进入受控竞争）；长时间 Gap 后 5/5 实际观察恢复、双端 normal 和 No/Clear/Idle 退役。累计42 PASS、34不同通过用例（当前 pin 9项实机），不另计调查回执。Q08 有界前置 Heartbeat 修订仅工具，待单项实机复验。全部 Q OPEN。


[P1-B 定向复验及 P1 收口](P1-B-RETEST-AND-P1-CLOSE-2026-12-07.md)：11096 Q08 late snapshot PASS（实际旧 H 迟到写入，新 Core hash、新 H last_cs/source 不变，正常退役）。累计43 PASS、35不同通过用例，当前 pin 10项实机；原 FAIL 保留，P1-A/P1-B 原定工作完成。P2/P3 待适用范围、平台及授权确认；所有 Q OPEN，E3 与原延期门槛不取消。
