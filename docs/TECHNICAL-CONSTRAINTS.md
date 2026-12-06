# NBD Monitor · 技术约束与数据结构规范

> **TECHNICAL-CONSTRAINTS.md**  
> 项目：SiliCAT/nbd-monitor  
> 文档版本：v0.3（事务自主生命周期与触发解耦技术收敛稿，待独立审核）  
> 日期：2026-12-06  
> 上位规范：[DESIGN-DISCIPLINE.md](DESIGN-DISCIPLINE.md)、[ARCHITECTURE.md](ARCHITECTURE.md)、[BUSINESS-CONTRACTS.md](BUSINESS-CONTRACTS.md)  
> 设计基线：v0.0.9；Issue #1 / Issue #3；J01～J06 经用户审核认可默认方向；J01 明确为 Add 先状态后登记、Remove 先登记后状态；继承用户认可的「纪律前提下的最小实现」及删选决议；落实已审核的架构与契约 v0.2、J07（提交 `8ff802cfcffd5f00ca92ad8b2af364c69b7a73c8`）。

## 0. 文档定位及规范等级

本文将已经收敛的业务契约 C 落实为可直接审核代码和数据的技术约束 K。它回答：什么字段必须存在、什么值合法、什么身份能够关联、什么状态组合可授予业务权限，以及如何保证在并发、原生事件、部分写入和冷启动条件下仍然遵守这些规则。

上位关系：**纪律 D → 架构 A → 业务契约 C → 技术约束 K → 实施与验收 T**。本文不是新的业务需求清单。不得借实现便利扩大管理员权限、增加发布模式、自动解除保护或修改既有协议。`MUST` / “必须”是本稿获审核后应执行的约束；“候选实现”是可替换的技术选择，但替换必须满足对应 K，不得偷换 C。本文中的新格式均为目标规范，尚未实施、未实机验证；历史 v0.0.9 格式仍以冻结代码为准。

编号按主题设 `K-G`（通用）、`K-ID`（身份）、`K-R`（登记）、`K-P`（持久状态）、`K-U`（实际发布与原生入口）、`K-O`（归属）、`K-L`（生命周期）、`K-H`（Observer）、`K-T`（时序）、`K-S`（查询、事务触发及历史清理）、`K-M`（初始化迁移）。每项约束直接引用 C；最后提供 A01～A11 及完整 C 覆盖审核索引。路径、命令及字段采用具体候选形态，便于逐项讨论，不是已发布兼容接口。

## 0.1 纪律前提下的最小实现

**依据：** 《DESIGN-DISCIPLINE.md》D01、D04～D07、D09、D12～D16。本节为所有后续 K 的共同收敛原则；不修改上位纪律、架构或业务契约。

> 能通过合理的业务约束消除复杂性，就不要通过增加程序业务去管理复杂性。

初期版本以管理员、用户和维护者遵守《纪律》为设计前提。系统负责审核正式业务入口、维护必要状态不变量，并处理即使完全遵守纪律仍可能发生的并发、通信、存储、进程、部分提交及冷启动故障。**不为只有违反纪律才会出现的场景设计专门业务。**

### 0.1.1 删选判据

对每项新增数据字段、状态、函数、协调及恢复机制，必须回答：它服务于哪一项合法业务？如果所有参与者都遵守纪律，该问题还会发生吗？没有该机制时，哪一项已认可契约会失效？如果已有权威事实或业务约束足以处理，应优先复用；不能仅凭技术上容易实现而增加独立机制。

| 类型 | 初版处理原则 |
| --- | --- |
| 合法入口前置条件不满足 | 保留必要的解析、身份、互斥和资格审核，直接拒绝；不创造条件 |
| 合法业务本身可能出现的故障 | 保留可靠提交、时间保护、独占、退出事实、幂等重放及必要阻断 |
| 仅由绕过正式入口或违反外部管理纪律引起的场景 | 不设计专门持续检测、动态适配、自动协调、补偿或恢复 |
| 正常业务审核中已发现的事实缺失、矛盾或不可信 | 报告原因，保留必要证据，拒绝相关新授权；不自动修复；既有轮次按独立事实尽力收尾 |

不专门防范违规，不等于忽略已经发现的异常。拒绝是合法完整的业务结果；不要求每种异常都存在程序化恢复路径。对未发现的直接外部篡改，不承诺自动发现，也不把 root 对抗、全量回滚防护作为初版目标。

### 0.1.2 本版实际删选范围

| 机制 | v0.2 删选及 v0.3 收敛决议 |
| --- | --- |
| Resource ID | 保留稳定登记身份，关联登记、持久状态及原轮事实 |
| Definition Digest | 删除；不计算、不保存、不同步定义摘要；Modify 只写登记册 |
| 非法在线改配置、镜像热替换及模式切换 | 不设计追踪、多代定义协调、动态重绑定或热生效 |
| 外部镜像身份 | 保留当前支持范围内的普通文件、dev:ino、必要冲突审核及 QEMU 原生锁；不建立通用永久文件身份、存储拓扑追踪、backing chain 管理或外部写入者追踪 |
| 持久状态及备份 | 保留合法操作的持久提交、状态缺损拒绝及受控部署迁移；不设计防篡改、防整体回滚或非法备份自动恢复 |
| Transition | 只要求必要的安全阻断；优先使用既有 Held、closed gate、未完成交接或缺失完整登记等事实；仅在不足时增加最小技术标记 |
| Optional Observer | 保留静态显式安排、观察事实及隔离；不设计在线重配、自动协商或客户端/服务端自动协调 |
| Recovery | 保留只读诊断、原有合法重试和 Unlock；不引入通用 Recover/Force/Reset、自动修复或无条件清理 |
| Scan | 保留公共 Timer；事务自行审核期限和裁定，Scan 只枚举和分派；不增加每轮 Timer 或通用调度器 |
| 历史退役 | 所属业务按需清理；删除时机不决定重放资格，不设置独立周期清理任务 |

### 0.1.3 不能删减的安全边界

即使遵守纪律，合法 Add/Remove 可能在两次提交之间断电，Publish/Unpublish 可能与连接竞争，Admission 后可能没有 Acquire，正常裁定和持久 Clear 可能部分失败，最终回复可能丢失，Native/QEMU 可能异常退出，容器可能冷启动，观察者可能缺失或停止。因此仍须保留 J01～J07、B2 资源级持久状态、L2 独立归属、跨冷启动 Managed 保护、原线协议及原时间预算、严格只读查询和资源级故障隔离。已接受业务不能因当前登记册或无关镜像异常失去独立收尾能力（Issue #1）。

不新增测试去证明软件能够适应故意违反纪律的管理行为。测试仍须覆盖正式入口拒绝、普通读取发现缺损/矛盾、合法操作中的部分失败及异常断电；对于超出支持范围的人工干预，只验证能够直接观察到的异常不会成为新授权，不要求专用检测与修复机制。

## 1. 信息权威与通用数据约束

### K-G-01 · 三类信息及权威位置

依据：C-G-02、C-G-03、C-B04-07、C-B06-01、C-B06-06。

```text
/etc/nbd-server.conf                    # B01；资源定义及必要身份元数据
/var/lib/nbd-server/resources/
    10910.state                        # B02 发布安排、B04 保护；资源级持久提交
/run/nbd-server/
    registry.lock                      # B01/B02 公共管理协调；不参与旧轮收尾
    boot                               # 本次初始化身份（kernel boot_id + runtime_epoch）
    port-10910/
        lock                           # 稳定资源锁 inode
        publication                    # B02 实际采用定义、入口状态
        ownership                      # B03 当前归属或已确认空闲
        [transition]                   # 可选：仅当既有事实不足以阻断误授权
        runs/<invocation>.state        # B03 原生实例事实，按轮次关联
        current                        # B05 当前 Session 索引
        <session>.state                # B05 既有生命周期档案的扩展版
    ...
/etc/nbd-observer.d/                   # 可选；独立观察安排（候选位置）
/run/nbd-observer/                     # 可选；观察档案及自己的锁
/run/nbd-monitor/<device>/             # 客户端核心 context 与退出事实
```

路径是建议的 v1 布局。不强制每个逻辑对象必须单独一份文件；若合并，仍须保持字段的唯一维护者、身份约束及原子提交边界。不得合并为一个全局高频可写状态文件。持久 `protection` 只有一份权威；不得在 ownership 或 Session 档案中维护另一份可独立生效的保护。L3 可以保存已取得的退出证据和交接结果，但不能凭自身历史字段替代 B03/B04 当前事实。不强制独立 `transition` 文件；优先复用权威事实表达未完成交接。确有必要时的技术标记只用于阻断误授权，正常完成后清除，异常时保守保留；不是业务状态机或自动恢复授权（K-G-06）。

### K-G-02 · 格式、解析与安全写入

依据：C-G-02、C-G-03、C-G-06、C-B01-05、C-B04-07。

- 登记册采用现有 INI 风格；资源级状态和运行记录采用严格的逐行 `key=value`（候选 schema=1），或保留已有 Session 固定行布局并加明确版本识别。内部记录必须有明确字段集合、类型、版本与一致性验证；不得 `source`、`eval` 或将内容拼成 shell 命令。
- 记录中的空值和未知值有不同语义：`-` 表示按字段规则不适用/尚未取得；`unknown` 表示该字段允许表达但证据不足。布尔统一 `yes/no`；枚举严格区分大小写。拒绝重复键、未知必填版本、未知枚举、非法控制字符、截断和越界数字。未知字段不得被静默忽略后回写覆盖。路径为绝对路径，禁止 CR/LF/NUL 及不可解析的首尾空白；内部编码应可无损往返允许的路径字符，包括普通空格。分隔符和值转义规则须有测试。
- 内部记录目录 root 所有、0700，文件 0600，umask 077；登记册 root 可写，按实际部署最小读权限；拒绝内部状态、锁及临时文件的非预期 symlink、类型或所有权。外部镜像路径可合法经软链接解析，但必须核验实际对象；状态目录不能任意重定向。运行及持久目录不得由不可信用户写入。对 CLI 输入、端口、文件名一律验证并使用带 `--` 的正确引用。
- 普通 `/run` 更新使用同目录独占临时文件、完整写入、检查错误、原子替换；不在原文件上 truncate 后分段写。持久文件另遵守 K-P-04。读取不创建目录、锁或补写默认值；内部自动建立文件只属于明确的管理/初始化/业务提交入口。
- 对状态格式改动须有显式迁移，不支持任意旧记录作为新状态解析；历史 M0 磁盘档案与 v0.0.9 Boot 私有状态不可混用。

### K-G-03 · 结果与权限边界

依据：C-G-01、C-G-06、C-G-08、C-G-10、C-G-13、C-G-16、C-B06-04。

正式变更入口可返回成功、前置条件拒绝、执行中失败/不完整；候选 CLI 退出码 0/2/1（具体 CLI 文案待实施审核）。Unknown 是事实不可确认的诊断分类，不是存储一个 `unknown` 就获得处置权限。拒绝不改变所请求的授权；原契约独立发生的到期处理及日志除外。中途失败允许已提交事实存在，必须如实报告，不能宣称已回滚。`Available` 只是一项观察结果，不能作为后续 Acquire 的授权凭据。

### K-G-04 · 新业务和旧业务读取集

依据：C-G-05、C-G-09、C-B01-05、C-B03-06、C-B05-10、C-L1-03。

| 入口 | 必须读取 | 不得成为强制前置 |
| --- | --- | --- |
| Add/Modify/Remove | 登记册、相关持久与运行事实、相关冲突 | 无关镜像均可用 |
| Initialize/Publish | 登记、对应持久状态、相关身份/原生事实 | 旧轮全部历史可读 |
| 新 Admit/Acquire | 已建立的 publication、持久授权、归属、本轮及相关实际身份 | 重新解析全部登记、其他无关镜像 |
| Finish | 对应 Invocation 的原生归属、退出证据及保存的 mode | 当前登记、当前发布模式、Observer、无关全局锁 |
| Close/Confirm | 对应 Session/Run、必要 L2 证据与该轮保护交接 | 当前登记、其他镜像、Observer |
| Heartbeat | 匹配的核心只读身份和自己的观察安排 | 核心状态写入、持久提交 |
| Status/Diagnostic | 必要事实的并集 | 修改、修复或清理 |

服务端入口先解析命令或线协议并校验身份，再分派；删除 v0.0.9 主分派前的全局 `load_config` 依赖，而不是将所有检查原样挪入另一个公共函数。无关错误不得成为既有退出的提前返回条件；L3 或持久保护损坏时也尽力独立保存 L1/B03 事实。

### K-G-05 · 同资源锁和管理锁

依据：C-G-04、C-G-09、C-G-15、C-B02-04、C-B03-05、C-B05-12、C-O-06。

采用稳定 inode 的 `flock`；一项资源的授权性读—审核—提交在同一资源锁 R 内。B01/B02 跨资源登记和发布决策采用管理锁 G，保护全局登记的 read-modify-write 及发布身份集合。G→R 是唯一允许的多层获取方向；不允许 R→G，不让旧轮 Finish/Close/Confirm/解除保护/到期处理等待 G。无需第二套全局持久保护锁。需要审核多资源时在 G 下读取完整快照；如必须持有多个 R，按数值 Port 递增，禁止交叉等待。核心入口不持锁等待 Observer。对 Observer 使用独立锁 H；不得持 H 再请求核心写锁。

- 所有需要 G 的管理操作必须遵循同一串行化规则；G 不用于每次数据取得或持久 Held/Clear 更新。全局管理锁等待应有显式限额/报错；无关管理操作可能短时串行，不应阻止既有生命周期完成。全局或底层共享 I/O 故障不能由锁设计完全消除。
- 在关闭准入且记录本次技术交接后释放 R，再执行可能同步等待 `ExecStopPost` 的 `systemctl stop` 或等待启动/停止；G 可以保护这次管理操作，但任何被等待的原生回调均不需要 G。回到 R 后重新核对身份、入口及事实，才能提交/报告成功。不得持 R 等待 QEMU 退出、客户端通信或 systemd job 完成；持久提交本身在 R 内完成并服从相应预算。
- 不在 QEMU 整个存活期间持有资源操作锁；`exec` 前关闭锁 fd，不向 QEMU、子进程泄漏锁。锁文件不在 Remove、Scan 或按需历史清理中删除或替换；本次 Boot 可继续保留空闲锁对象，避免不同 inode 上的互斥分裂。初始化必须预建可供只读查询的稳定锁；只读获取不得使用 `>` 截断或创建。
- 锁仅保护程序之间的正常调用，不等于认证或 root 防篡改机制。每项读写仍验证身份。

### K-G-06 · 部分提交的通用阻断规则

依据：C-G-06、C-G-14、C-G-16、C-B01-04、C-B02-05、C-B05-12。

只在**合法业务的部分提交可能导致错误授权**时建立足够的阻断依据，并在涉及新授权的提交开始前保证该依据有效。优先复用已有权威事实：未登记的残留状态、closed gate、Held/Blocked、未完成的归属或保护交接；若这些事实已经足以拒绝新授权，不再增加独立标记。只有既有事实不能在进程异常终止、锁释放后继续安全阻断时，才采用本 Boot 资源级最小 `transition`（候选字段：schema、resource_id、runtime_epoch、operation、必要目标身份）。该标记不属于业务状态，不包含排队任务或自动恢复程序。Unlock 有限主动监听清理是经审核的特例：原保护负责安全阻断，transition 额外限定中断后识别和恢复原监听的权限（仅凭 Blocked 与 Socket 异常不能判定清理来源）。复用同一路径，严格绑定当前资源/运行环境/发布及原保护身份，存在时继续拒绝新取得；不记录阶段，不自动恢复，恢复与复核完成且原保护仍有效时在 R 内退役。具体原生实现以 Q03 及专项草案验收为准。

| 合法业务 | 优先采用的阻断依据 |
| --- | --- |
| Add / Remove | J01 提交顺序、完整登记及状态关联检查；删除结果不确定时不得重用端口 |
| Modify | 单一登记册可靠提交，原安全静态窗口及原登记 ID 不变；不建立跨文件交接标记 |
| Publish / Unpublish | closed gate、持久发布安排及实际发布/原生事实；任何环节未确认完成不得开放新取得或确认静态窗口 |
| Reserve / Acquire | Held、匹配的预约/归属及必要原生记录；Native 无 Held，若现有归属/原生事实不足以阻断部分取得，使用最小技术标记 |
| Release / Block / Clear | 已有保护、释放事实及原轮交接状态；Clear 结果不确定且无法仅以既有事实阻断时使用最小技术标记 |

无副作用的前置拒绝、严格只读查询和 Observer 独立写入不创建核心技术阻断。任一权威写入结果不确定时，不能凭再次读取一个表面合法的新值确认可靠提交；必须保持适用阻断，或按该入口既有资格及可靠提交屏障重新核验。Modify 始终保留 No/Clear 和静态窗口；不确认失败的提交为成功；下一次 Publish 须核验并确保采用的登记定义已可靠落盘（K-P-04、K-U-02），而非追加定义同步事务。任何阻断不得阻止独立合法的旧轮事实收集。成功后在对应入口确认交接完成，才可结束阻断；Status 不执行此动作。

冷启动不恢复本 Boot 技术标记；依据可信持久记录和新 Boot 原生事实重新审核。J01～J04 的可靠提交顺序必须保证崩溃时可出现的旧/新组合不会造成越权。没有可信依据时拒绝并保留现场，不开发通用事务恢复系统。

## 2. 身份体系及冲突审核（A01、A05）

### K-ID-01 · 管理标识、登记身份和定义关联

依据：C-G-11、C-G-12、C-B01-01、C-B01-02、C-B01-03、C-B04-06、C-B04-07。

| 字段 | 候选编码 | 作用 |
| --- | --- | --- |
| `port` | 十进制 1–65535，无前导零，排除 11120 | 管理索引、systemd 实例名；可复用 |
| `resource_id` | 每次合法 Add 生成 32 位小写十六进制随机标识（UUID 去连字符） | 跨 Boot 同一登记的稳定身份；不是镜像 UUID |
| `boot_id` | Linux `/proc/sys/kernel/random/boot_id` 的规范化 UUID（32 位小写十六进制） | 内核启动及单调时间的范围 |
| `runtime_epoch` | 合法初始化时生成的 32 位小写十六进制 ID，保存于稳定的 `/run` | NBD 运行环境实例；区别共享内核 boot_id 的容器冷启动 |
| `publication_id` | 本 Boot 每次成功建立有效发布时新生成 32 位 ID | 区分同一登记的多次 Publish |
| `session` | 现有客户端 Session，32 位小写十六进制 | Managed 协议关联及预约身份 |
| `invocation` | systemd `INVOCATION_ID`，32 位小写十六进制 | 原生导出实例身份；Managed Run 等于其值 |
| `pid/start` | PID 正整数；`/proc/PID/stat` starttime 非负整数 tick | 进程实例的辅助证据；不跨 Boot |

`resource_id` 是新增**技术元数据**，不是第五项管理员可修订的业务属性。候选方案为将 `resource_id` 写入纯登记册对应段及持久状态，实现独立可核验的双向关联；不把 Publish/Protection 放回登记册。Add 生成，Modify 保持，Remove 后新 Add 必须重新生成。不得接受操作者提供旧 ID 作为新登记授权。任何 ID 碰撞或不可信来源拒绝。登记、发布、持久及轮次档案按需保存该 ID，查询不能仅凭 Port 对齐。

登记册与持久状态通过稳定的 Port + resource_id 关联。合法 Modify 不改变该身份，不需要同步持久状态。初版不引入 Definition Digest、定义版本或代际协调：依 D04、D05、D07，资源定义只能由 B01 在安全静态窗口修订，发布期间保持稳定。程序不承诺发现保留相同 ID 的直接外部定义修改；正常审核发现的非法定义、ID 不匹配、镜像身份异常或其他不可信事实仍须拒绝相关新授权。旧轮收尾继续采用自身有效发布及原轮档案，不读取当前定义来推导旧身份。

### K-ID-02 · 实际镜像身份与支持范围

依据：C-G-10、C-G-12、C-B01-05、C-B02-04、C-B03-02、C-B04-01、C-B04-08、C-L1-05。

实际镜像与登记身份是两件事。继承 `stat -Lc '%d:%i' -- "$image"` 基础检查：绝对路径、存在的普通文件、核验合法链接解析后的实际对象，以 `(st_dev, st_ino)` 识别本 Boot 可见的同一内核对象（包括硬链接/软链接别名）。登记时拒绝重复镜像及相关冲突；发布时保存实际采用路径及本 Boot 身份；Acquire 按有效发布快照进行必要复验，可见不符则拒绝，不重写快照。保留 QEMU 原生镜像锁，不绕过独占。只检查与授权必要的身份，不要求无关镜像全部健康。

跨 Boot 的 `st_dev` 可变，inode 可复用；路径、dev:ino 或 resource_id 均不是通用永久底层文件身份。持久 Held/Blocked 保留原轮实际镜像路径和原 Boot 核验身份作为人工审核证据。合法跨 Boot Unlock 必须由管理员核实实际受保护对象、其必要依赖及客户端安全条件；缺乏可信依据则拒绝。没有遗留保护的合法冷启动按新运行环境重新审核，不以旧 dev:ino 相等或不等作为独立安全结论。

初版支持范围以受控存储部署、可核验的内核对象身份、稳定的外部镜像及必要依赖、无外部不兼容写入为前提（D05、D06、D16）。如果挂载别名、共享 backing chain 或其他存储拓扑不能在该范围内确认独占，管理员必须限制使用方式；对正常审核中不能确认安全的相关资源拒绝新授权。**不设计** 跨存储通用永久镜像身份、拓扑/依赖图、外部文件移动或重定向跟踪、外部写入者追踪、主动镜像修复、写入镜像 UUID/xattr 等机制。基础检查不能消除 stat 到 QEMU 打开之间的任意外部竞争；管理员遵守稳定性纪律，不将对抗违规操作作为产品保证。

### K-ID-03 · 跨资源互斥如何不引入运行期全局锁

依据：C-G-04、C-G-09、C-G-15、C-B03-05、C-B04-08、C-L1-05。

候选机制：G 下维护/审核登记及 publication 的唯一镜像身份集合（可即时从独立档案读取，无额外权威索引）；Add/Modify、Initialize、Publish 的身份检查与新定义/有效发布的提交不可被相互冲突的管理操作穿透。未完成但可能占用身份的 publication/遗留保护亦纳入审核。Unpublish 只有在实际使用及激活边界已结束后才释放发布身份；不得提前移出集合。

每次 Acquire 在 R 下只使用自身已经独占审核的 publication 身份、实际镜像复验、当前持久保护和归属；不再扫描全局镜像或持 G。已存在的有效发布必须在整个发布期间保持身份不变。外部不受控替换不属于支持范围；必要复验发现身份变化则拒绝，不设计追踪或重新绑定。对 orphan state 的旧保护或未知身份，如果其受保护范围无法与候选资源区分，则不得授权该冲突范围内的新业务；不会因此阻断其他已存在的合法退出。若实际部署存在本机制无法证明独占的别名，初版限制该使用方式，不增加通用存储识别业务。

### K-ID-04 · 轮次关联和迟到事实

依据：C-G-05、C-G-08、C-G-11、C-B03-03、C-B03-06、C-B05-03、C-B05-10、C-B05-11、C-L1-03、C-O-03、C-O-04。

轮次的内部复合关联至少包含 `resource_id, boot_id, runtime_epoch, publication_id, mode`；Managed 另有 session，实际导出另有 invocation。保护的 owner 以 `resource_id + protect_epoch + protect_boot + protect_session` 为最低关联，Run 建立后可进一步关联 invocation。Native 有 invocation 而无 Managed session/run 协议对象。外部线协议仍传 Port/Session/Run，不增加 resource_id 传输；服务端内部必须通过已保存档案核对复合身份。历史请求按原 Session 精确查找并验证 Run；端口复用不覆盖旧历史，旧轮不得操作新 owner。原生 Finish 先按 invocation 查找本轮归属，不凭 current 或现行 mode 猜测。无法关联的事件记录未关联诊断，不计作任意 Run 的退出。

## 3. Resource Registry 与 J01（A02）

### K-R-01 · 登记 schema

依据：C-B01-01、C-B01-02、C-B01-05、C-G-02、C-G-11、C-G-12。

候选 `/etc/nbd-server.conf`：

```ini
[10910]
resource_id = 84fa9f8e1d8e458c9d82c60b6d1d95fd
image = /srv/images.nbd/@pogo/nix._1_
export = NIX
mode = managed
```

| 字段 | 规则 |
| --- | --- |
| 段名 | K-ID-01 Port；不可重复；空登记册合法 |
| resource_id | 生成后不可手工变更；全登记唯一 |
| image | K-G-02、K-ID-02；Add/Modify 新目标普通文件、绝对路径、必要身份核验 |
| export | 保留 `^[a-zA-Z0-9_.-]{1,128}$`；Port+Export 区分协议资源，不要求 Export 全局唯一 |
| mode | `managed` 或 `native`；不允许第三种 Observer mode；新格式显式记录 |

空行、注释允许，`[global]` 若保留仅允许已定义的全局元数据，不承担发布/保护。重复段、重复键、未知键、缺字段或无效 Port/ID 拒绝结构；区分语法错误与目标镜像无效。新格式禁止 `publish` 和保护键。旧配置未含 mode 时按 v0.0.9 迁移政策识别 Managed，而非静默运行时降级。`resource_id`、schema 迁移由离线受控流程建立。

### K-R-02 · Add 的提交顺序（J01）

依据：C-B01-01、C-B01-04、C-G-14、C-G-16。

1. 取得 G→R，审核可信登记、同 Port 无当前登记、无未退役的关联状态/未知残留、候选定义、身份及必要原生空闲。历史合法保留的旧记录/惰性锁不等于未处理归属，但必须能区分，不可覆盖。
2. 生成新 resource_id。通过持久状态接口建立对应 `publish=no, protection=clear` 的合法初始记录并可靠提交；不得以存在文件为由覆盖。
3. 可靠提交登记册新段，建立可核验的本 Boot 初始空闲依据（不启动 Socket/QEMU），核验完整关联后才确认 Add 成功。
4. 状态已写而登记尚未写时失败：留下未登记残留，不具备发布资格；后续 Add 不覆盖。只有能确认同一合法未完成操作且原前置条件仍成立，才由 B01 有限补完或审核安全退役。无法证明则保持拒绝，不猜测残留来自 Add 还是 Remove。

### K-R-03 · Modify 与身份关联

依据：C-B01-02、C-B01-04、C-G-13、C-G-15、C-G-16。

只在安全静态窗口改变 image/export/mode，Port、resource_id 不变。B01 取得 G→R，读取而不修改持久状态，确认稳定登记身份、`publish=no, protection=clear`、实际未发布、已确认空闲且无未完成业务；审核候选定义及相关冲突后，仅可靠替换资源登记册，核验新定义及不变的登记身份后才报告成功。合法 Modify 不需要同步定义摘要、写入持久资源状态、更新本次有效发布快照或建立跨文件提交标记；未发布的空闲依据与登记 ID 关联，不因定义修订生成新业务身份。

若修改未发布的缺失旧镜像，允许以合法新路径修正，但仍须独立排除旧保护、归属及不明冲突。单文件写入失败依 K-P-04 报告失败、不宣称已回滚；其旧/新完整定义均仍处于安全静态窗口，不授予实际发布。后续发布须重新核验当前定义并确保其可靠提交，不允许以未确认的定义投入使用。禁止为绕过入口的直接编辑设计关联补写、动态协调或修复程序。

### K-R-04 · Remove 的提交顺序（J01）

依据：C-B01-03、C-B01-04、C-G-11、C-G-15、C-G-16、C-S-04。

1. G→R，确认完整登记匹配、安全静态窗口、无待处理原生激活/退出、保留历史不受破坏；有 Held/Blocked/Unknown 不允许注销。
2. **先从登记册可靠删除对应段。** 这就是撤销登记资格，不新增 `retiring/removing/pending_delete` 等业务状态或命令。
3. 再由持久状态接口按 resource_id 和合法静态状态核验后删除对应 `.state`，同步其父目录；清理仅该登记可退役的本 Boot 当前事实。不删除镜像、backing 文件、锁 inode、需保留历史或故障证据。
4. 两项及必要收尾均可靠完成才确认 Remove 成功。若登记已删除、状态未退役，报告未完全注销；无登记便无合法新发布对象，同 Port 新 Add 不可覆盖残留。合法人工审核/同次有依据的重试通过 B01 完成退役，不通过直接 `rm` 消除异常。

| 登记 | 持久状态 | 解释及授权 |
| --- | --- | --- |
| 存在 | 合法且登记身份匹配 | 完整登记；其他资格另审 |
| 不存在 | 不存在 | 候选未登记；仍检查原生/历史残留 |
| 不存在 | 存在 | orphan，未授权新使用，不自动删除 |
| 存在 | 不存在或损坏/不匹配 | Unknown，不发布、不建立默认 Clear |

## 4. Persistent Resource State：权威保护及可靠写入（A01～A03、A06、A07）

### K-P-01 · 持久记录最小结构

依据：C-G-02、C-G-11、C-B04-02、C-B04-03、C-B04-04、C-B04-06、C-B04-07、C-B05-12。

建议每个资源一个 root 私有的 `/var/lib/nbd-server/resources/PORT.state`。逻辑 schema=1；示例为受管预约保护已建立、尚未 Acquire：

```ini
schema=1
port=10910
resource_id=84fa9f8e1d8e458c9d82c60b6d1d95fd
publish=yes
protection=held
protect_boot=7990e88b8f074fbbbd0068562ff49f03
protect_epoch=2d2869ef37214ad690c270a521517caf
protect_publication=04e4a9e8a0df4bd3ab48851abb529d32
protect_session=c89ec8ad6d4541b78b3c75913ad26953
protect_image=/srv/images.nbd/@pogo/nix._1_
protect_dev=57
protect_ino=123456
protect_reason=-
receipt_kind=-
receipt_boot=-
receipt_epoch=-
receipt_publication=-
receipt_session=-
receipt_run=-
```

以上 ID 为示意值，不得依赖示例直接部署。登记关联只用稳定的 Port + resource_id；不保存定义摘要。字段分组及值域：

| 字段组 | 合法值及不变量 | 权威维护 |
| --- | --- | --- |
| schema/port/resource_id | 版本、文件名与 Port 一致、ID 合法且与登记匹配 | B01 经状态公共接口初始化/退役；Modify 不写 |
| publish | yes/no，持续发布安排；不是 Socket 监听事实 | B02 |
| protection | clear/held/blocked；unknown 为外部审核结果而非合法持久值 | B04 |
| protect_boot/epoch/publication/session | held/blocked 必填，绑定同一轮，clear 时 `-` | B04 |
| protect_image/dev/ino | 原轮有效镜像路径及核验身份；held/blocked 必填；clear 时 `-` | B04 |
| protect_reason | held 为 `-`；blocked 为合法已取得失败原因，非空白自由脚本字符串 | B04 |
| receipt_kind/boot/epoch/publication/session/run | 最近一次合法解除凭据；见 K-P-03；未曾解除时全 `-` | B04 |

为跨 Boot 关联，持久保护与稳定的登记 resource_id 一并保存；Held/Blocked 禁止 Modify/Remove，原轮保护身份及镜像事实保持不变。最小保护 owner 不要求为跨 Boot 恢复保存原 PID；Run 在 Acquire 后由本 Boot 归属记录权威维护，正常解除凭据含 Run。跨 Boot Unlock 以旧 Boot/epoch + Session + Resource ID 核验，无需伪造旧 Run。初版不为任意存储拓扑增加通用稳定文件标识；人工审核使用已保存的原轮必要证据。保护 reason 采用可校验代码，详细说明写日志。未知不能由合法记录里的 `clear` 冒充。

### K-P-02 · 维护权限与持久状态不变量

依据：C-G-03、C-B04-01～04、C-B04-07、C-B02-05、C-G-13。

- 合法 Add：`no/clear`；正常发布：`yes/clear`；受管预约/运行：`yes/held`；异常封锁：`yes/blocked`。`yes/held` 或 `yes/blocked` 在冷启动合法存在，实际发布关闭。`no/held` 或 `no/blocked` 不是正常可达组合，须保留约束并报告不一致，不因 No 删除保护。Native 不建立新的 Held/Blocked，不能忽略遗留保护。
- B02 只更新 publish，B04 只更新保护及相关凭据；共同在 R 下读最新记录、核验其他字段并原子替换完整候选，禁止用旧缓存全量覆盖。B01 仅合法新建/安全退役；Modify 对持久状态严格只读。没有每轮 Heartbeat 持久写入。
- Hold 只从可信 Clear 进入对应 Held；重复同一轮不延长期限；不同轮拒绝。Block 只接受相应 Held 及合法失败裁定，保留原保护身份。Clear 只接受该轮合法未启动释放、正常完成或人工解除，具备真实原生边界；不能由 PID 消失、任意 timeout、配置/状态文件缺失、重启或 Observer 自动触发。
- 有效持久档案缺失、权限不可信、解析失败、登记 ID 不匹配或写入结果不确定，不得推导 Clear。不得通过创建 `unknown` 文件覆盖尚有诊断价值的权威内容；查询表达不确定即可。

### K-P-03 · 最小解除凭据（Clear Receipt）

依据：C-B04-04、C-B04-05、C-B04-06、C-B05-08、C-B05-12、C-B05-13、C-G-16、C-S-04。

J03 要求正常裁定和持久 Clear 均成立才返回首次 complete，并让历史 Confirm 仅响应、不处置。仅凭 `phase=finished` 或当前 `protection=clear` 无法做到这一点。

候选机制：**在同一次持久替换中，将 protection 改为 Clear 并保存精确的最近解除凭据。** `receipt_kind` 为 `normal / not_started / manual / legacy_unlock`；关联原 `boot, epoch, publication, session`，`receipt_run` 对 normal 必填、未启动为 `-`，manual 按已核验实际 Run（跨 Boot 遗留未取得 Run 时可为 `-`）。资源身份由同一记录的 resource_id 和原保护核验获得，不能以 Port 单独匹配。正常解除前 L3 已保存 normal、B03 已保存释放证据；凭据不独立产生正常裁定。该凭据只说明本次持久解除，不是第二份当前保护权威、不是全量历史库。保存人工审核依据/操作人按 K-P-06，不能凭 receipt 冒充原生证据。

同 Boot 的 L3 档案保存 `protection_handoff=done`（或等价已提交事实）及对应解除依据种类；只有核验持久提交成功/可靠确认相同凭据后才能设置。正常重放还须对应 `phase=finished,result=normal,run` 及期限。未取得该标记前禁止新轮 Hold 覆盖最新 receipt，防止下一轮开始后丢失证明。旧轮完成标记建立后，新 Hold 可以重用单个 receipt 存储槽（不需要持久化所有历史轮次）。技术阻断清除、允许新业务和首次 complete 均不能早于上述交接证明成立。对持久状态为 Clear、但 L3 标记未写成功的同次重试，核验旧 normal、release、精确 receipt，重新确保可靠提交后补写标记；不重新解除保护、不重算期限、不再次输出正常裁定。若 receipt 或旧轮证据不可信，拒绝新取得，待明确审核。历史重放不需要取得当前保护处置权。

冷启动不恢复旧协议重放窗口；若持久旧 Held/Blocked 仍存在即保留保护。若正常 Clear 与合法 receipt 已经成为可靠存储中的最终状态，但旧 Boot 未来得及完成本地 ACK，不能伪造客户端收到 ACK；按新 Boot 的合法 Clear 和初始化条件审核。正常审核发现记录损坏、缺失或不可信时拒绝新使用；未经审核恢复旧备份不属于合法操作，不设计其专用识别或恢复机制。该设计的保证依赖 K-P-04 的存储语义及受控恢复纪律，须做断电与故障注入。

### K-P-04 · 可靠持久提交（文件与目录）

依据：C-B01-04、C-B02-05、C-B04-02～04、C-B04-07、C-B05-12、C-G-16。

在同一受信任持久目录内写入新临时文件，检查完整写入/关闭相关错误，执行 `fsync`（或具等价保证的文件同步）并检查结果；原子 `rename` 到目标名，`fsync` 父目录并检查结果。创建目录时同样考虑父目录的持久性；删除文件后同步父目录。登记册同样采用可靠替换。Modify 只写登记册；若目录同步结果不确定，不能宣称 Modify 成功。Publish 在 G→R 下核验所采用登记，并确认该登记文件及父目录持久屏障成立，再可靠提交 Yes；如此不需要因合法 Modify 引入第二份定义版本或持久状态同步。成功应答必须晚于所需文件及目录屏障。不得只凭 Bash `mv` 成功、`sync` 已被调用但未核验结果、数据在页缓存可见或文件大小正确来确认防断电提交。候选实现为极小可靠提交 helper 或可严格证明等价的系统工具组合；语言/依赖另经实施审核，不引入数据库或持久服务。

| 故障点 | 必须维持的语义 |
| --- | --- |
| 临时文件写入/同步失败 | 不替换；保留原权威记录；不确认成功 |
| rename 失败 | 不确认成功，核验原文件及临时文件；不猜测 |
| rename 后目录同步失败或进程中断 | 可见新值不等于可靠提交；按 K-G-06 维持必要阻断；重新核验合法目标和可靠屏障，或人工审核。Modify 仍保持未发布，不需要跨文件交接 |
| 删除后目录同步失败 | 不确认注销/退役；不能自动授予新登记资格 |
| 冷启动 | 仅按合法持久记录、身份及新 Boot 安全审核；不能拿旧运行标记恢复权威保护 |

存储前提：部署必须确认持久路径实际跨 Boot、支持可靠文件同步和原子同文件系统替换、目录同步有效，且底层文件系统/远端协议/设备缓存遵守所要求的崩溃持久性。未满足前提的环境不能宣称此架构具备断电安全。共享存储卡死或内核不可中断 I/O 不能由用户态 timeout 绝对保证结束；保守不授予新权，不扩展时间预算。备份、恢复和迁移只能按受控部署规程开展，不得恢复旧 Clear 覆盖未知新保护。初版不设计防篡改、防整体回滚、非法备份识别或自动恢复业务；两份一致的历史副本也不能作为合法恢复授权。正常读取已发现的缺损或不可信状态仍按 D14 拒绝。

### K-P-05 · 安全静态窗口和可用性谓词

依据：C-G-13、C-G-14、C-B04-01、C-B03-01、C-B03-02、C-B02-03、C-B06-01。

定义下列逻辑条件（不额外存储 `available`）：

```text
static_safe = registered_and_matched && persistent_no && actual_unpublished
              && ownership_idle_proven && protection_clear_proven
              && no_pending_activation_or_exit && no_unresolved_transition
available   = effective_publication_valid && persistent_yes && gate_open
              && ownership_idle_proven && protection_clear_proven
              && identity_and_exclusion_valid && infrastructure_ready
              && no_unresolved_transition
managed_acquire = effective_publication_valid && persistent_yes && gate_open
                  && valid_matching_unconsumed_reservation && matching_held
                  && identity_and_exclusion_valid && native_activation_valid
                  && no_unresolved_transition
native_acquire = equivalent_new_use_checks && native_mode && valid_native_activation
```

上述 `no_unresolved_transition` 表示没有未解决的合法业务交接/提交不确定性，并不要求存在独立 transition 文件。`available` 查询只能表达所核验快照的条件；不要求查询实际打开镜像，不能保证下一次连接成功。授权入口必须重新核验。`Idle` 和 `Clear` 是相互独立的事实；`Idle + Held/Blocked` 不可取得；`Occupied + Clear` 对 Native 合法，对 Managed 不合法（待审核）；`Reserved + Held` 对 Managed 合法，但匹配预约才能取得。Native 没有 L3，不得因此默认当前归属为空。任何关键未知使对应谓词为假；不以 `/run` 中没有文件认定未发布/Idle。

### K-P-06 · Unlock、旧 Boot / Runtime Epoch 及审核凭证（J04、A07）

依据：C-B04-05、C-B04-06、C-B04-07、C-B05-13、C-B06-04、C-B06-05。

同 Boot 且同 Runtime Epoch 延续原人工解除语义，采用非交互资源级 `unlock PORT`，扩展前置检查到资源 ID、原生身份、持久 owner、状态及队列/激活；必须显式人工审核客户端卸载/设备、镜像、外部写入安全条件。既有 failed/reason 不得改写为 normal。先保存原轮合法解除依据及 L3 释放记录，再可靠 Clear 并完成交接，失败保留保护或技术阻断。`phase=released` 不单独证明可用。保持合法 Publication ID、Gate、最终监听和持久 publish；不退役发布或要求重新 Publish。有限主动监听清理只在原保护有效且无合法活跃占用时进行，复用 K-G-06 的 transition 绑定具体保护、报告中断残留并限定同目标补完，恢复原监听后才进入 Clear；原生机制及锁/Job 边界须先验收。必要的技术阻断仍由保护交接及既有取得谓词维持，未完成可靠交接不得授权新轮；队列/激活等无法可信审核则拒绝，不擅自停止服务。

跨 Boot 或跨 Runtime Epoch 使用同一非交互 `unlock PORT`，程序在锁内从可信持久记录绑定并核验 Resource、原 boot/epoch、Publication、Session 和保护对象，不恢复旧 Session，不选择任意历史轮次。管理员执行即明确授权当前保护，负责审核至执行期间对象不更替；不需要额外 CLI 身份参数、交互或 --legacy。不额外建立恢复命令。已绑定身份的事务重试及跨锁复核不得处置另一份保护；无残留的新命令是新的人工授权，禁止未经重新审核的自动重试。必须用可信持久保护作为权威起点，当前登记关联及受保护镜像可明确核验；若定义遗失/不匹配或状态损坏则不走普通解锁。旧 Held 也需明确审核，不补造旧 blocked/failed。操作者记录审核依据（当前 UID、指定身份、原保护类别、外部客户端/镜像安全确认及必要证据位置），以受控本地记录及结构化日志保存；仅日志可丢失，不能代替持久 Clear 凭据。使用最小可靠人工审核依据（操作者、明确命令授权及必要证据引用），优先复用既有档案，不要求独立 REVIEW_FILE；不恢复旧 Session，不建立证据摘要库或持久历史数据库。没有可信审核依据时拒绝。Clear 后保持 `publish` 原值及当前实际发布状态，不自动 Publish。当前合法实际发布存在且全部取得条件成立，直接恢复既有可用资格；当前未建立实际发布则保持未发布，若需要投入使用再由 B02 Publish。静态修改仍须合法 Unpublish 及完整静态窗口。此后真正新运行环境的 Initialize 遵循 C-B02-01、D03 及 K-P-03：可信 Yes 与可靠 Clear 且其余条件成立可重建发布，No 不开放；不为 Unlock 新增跨重启关闭字段。持久解除或其他关键事实不可信时仍拒绝。

## 5. Publication Record、原生入口和 Initialize（A04、A05、A09、A11）

### K-U-01 · 当前 Boot 的有效发布快照

依据：C-B02-01～04、C-G-05、C-G-13、C-G-14、C-L1-01。

候选 `publication` 记录：schema、boot_id、runtime_epoch、resource_id、port、publication_id、image、export、mode、image_dev、image_ino、`gate=closed/open`。这些是本次有效采用的定义和准入门，不是持久 publish 副本。允许在 Publish 尚未完成时保存 closed 快照；它不代表完整实际发布。已发布需要持久 Yes、gate 已开放及原生监听/必要事实核验。状态视图应区分准备/闭门、实际发布不一致、已正式发布，不引入可由用户操作的第三个发布模式。新业务不重新读取当前登记配置；旧轮绑定自己保存的快照或复合身份。快照缺失/不匹配不能被推定为未发布，必须结合合法初始化/撤销证明及原生状态。

### K-U-02 · Publish / Unpublish 的实现顺序（J02）

依据：C-B02-02～05、C-G-15、C-G-16、C-L1-02、C-L1-04。

```text
Publish: G→R 审核静态或 Yes+未实际发布的合法重试条件
         确认采用的登记定义已可靠提交（K-P-04）
         保存 closed gate 与有效快照，预留身份（必要时补充阻断）
         释放 R → L1 启动 socket → R 重新核验身份及入口
         可靠提交 publish=yes → 核验完整事实
         开放 gate 并完成交接 → 成功
Unpublish: G→R 原子审核 idle + clear + 无未完成归属/激活，关闭 gate
           释放 R → 停止 socket、核实排队/原生服务及 StopPost 边界
           R 重新核验 → 结束有效发布，可靠提交 publish=no
           核实静态窗口成立、完成交接 → 成功
```

成功的 gate 开放与阻断解除在 R 内形成一个不可被 Acquire 穿透的许可边界。若打开 gate 前原生监听启动了服务实例，该实例也必须按 K-U-03 通过 gate 及 mode 审核；拒绝的实例只能保存自己的启动失败事实，不能影响其他轮次。禁止 Publish 主动执行 QEMU。若有待处理实际归属，Unpublish 先拒绝而不是关闭 socket 迫使其退出（现有 service `Requires=...socket` 会传播停止）。对于刚发生但尚未取得归属的 socket activation，必须在关闭 gate 后确认其不能取得资源并安全结束相关激活/StopPost，再确认撤销。所有部分失败保留可核验事实，不自动反向执行未知操作；如 Yes 已可靠提交，即便 CLI 未成功回复，冷启动仍按 Yes 及安全审核处理。若 Unpublish 失败且持久仍 Yes，不进入静态管理。重复 Publish 已完整发布只确认原结果，不重启在用服务。

### K-U-03 · 保留原生 socket activation 及 Keepalive

依据：C-L1-01、C-L1-02、C-L1-04、C-L1-05、C-G-07、C-B03-02。

两种模式共用 `nbd-export@.socket`/`.service`、`export PORT`/`finish PORT`。保留 `Accept=no`、`FlushPending=yes`、单连接 `qemu-nbd --format=qcow2 --shared=1 --export-name=... -- IMAGE`、非 persistent、不禁用镜像锁、`Restart=no`、`KillMode=control-group`。TCP keepalive 继承 Issue #2 经审核的服务端配置（现行 main 的 60s / 15s / 6 次；不得以协议心跳替代）。实际产品配置与安装迁移须回读核对，不盲目修改外部 nbd-client 行为。

`export` 校验合法 systemd Invocation、`LISTEN_PID=$$`、`LISTEN_FDS=1` 及本服务预期监听 fd/端口身份（不能只凭环境变量或直接命令授权）；检查 gate、publication、持久状态、实际镜像及 B03 归属；Managed 核验对应有效预约，Native 直接取得。完成必要记录后保持原 PID `exec qemu-nbd`，不额外 fork 常驻代理；关闭操作锁 fd。拒绝路径不得运行 QEMU。Keepalive 只是原生连接存活探测，不等于资源释放或正常卸载；Admission 不是强认证，数据入口限受信网络及受控客户端。原生数据请求与预约并无密码学绑定，不能宣传可抵御同网段不受信抢占者。

### K-U-04 · 原生退出、激活与队列边界

依据：C-B03-03、C-B03-06、C-L1-03、C-L1-04、C-B04-05、C-B02-03。

分开三种证据：原进程退出事实（Invocation/PID/start、systemd 结果）、镜像物理占用已解除、下一轮原生激活边界可用/静态管理安全。`ExecStopPost` 本身仍在 service 生命周期内，不能在其中等待本 unit 进入 inactive（死锁）。核验原导出进程已消失/退出、相关可能持有镜像的其他进程不存在；排除 PID 复用，核对实例、控制组及服务边界，不把 StopPost 自身视为 QEMU 仍持有镜像。证据不足保留占用或 Unknown。原生 Finish 可先记录事实及物理 Release，随后原生 service 确认完成及 queued activation 条件由下一授权/管理审核重新确认。

`FlushPending=yes` 是现有队列清理防线，不能替代 gate 或证明所有 TCP 记录消失；TIME-WAIT 等不必一概解释为资源占用。安全静态窗口要求 socket 不再监听、服务/激活/StopPost 不会继续取得或持有资源，不能只看 `ActiveState=inactive` 或 `ss` 某一行。新轮次必须受 systemd 单实例、队列清理和 L2 许可共同约束；不得重启活跃 service 强行制造空闲。需要测试拒绝激活、入队/出队、Unpublish 并发、原生异常及迟到 Finish。

### K-U-05 · 新 Boot 的初始化边界

依据：C-B02-01、C-B02-06、C-G-14、C-B04-06、C-B06-05、C-L1-02。

`initialize` 由一次性 systemd 服务调用（候选 `nbd-initialize.service`），不增加守护进程。记录本次内核 boot_id 和独立的 runtime_epoch；仅在明确新运行环境冷启动/首次受控部署时建立合法初始归属。初始化在任何实际数据取得之前完成资源级安全审核，且 `export/admit` 自身仍 fail closed。持久 Yes+Clear 的资源按 K-U-02 受控建立实际发布（Initialize 不改持久 Yes）；No 不开放；旧保护、坏状态或不明确身份拒绝开放。合法无占用证明来自新 Boot 边界、原生无冲突及可信登记/持久状态，不只是 `/run` 为空。对无登记 orphan 状态仍可报告并参与相关冲突审核。单项失败不阻止独立资源；全局登记结构不可解析时不创建新有效发布。

启动排序须证明不依赖会产生循环的 `Before=sockets.target`+同步启动同目标的方式。候选：数据 socket 不再逐端口 enable，由 init 在其依赖的本地持久文件系统、必要网络/存储准备之后启动；控制 socket/timer 保持按需，初始状态不可用时新请求拒绝。可采用受控数据 socket activation 依赖/准入防线双重保护，具体 unit graph 及 `systemd-analyze verify` 后实测。禁止依赖仅有 `After=` 而没有实际启动/可用前提。当前有效 socket 的既有业务不得因无关 init 失败被集体停止。对同 Boot 重新启动 init：只核验既有标识、不覆盖/清空已有运行记录；缺失初始化档案但不能证明全新安全环境时拒绝，不将其当作首次 Boot。容器可能共享宿主 boot_id，因此采用独立 runtime_epoch 随所有授权性运行记录关联，并将保护/解除凭据的原 epoch 一并持久化。只有经 unit/部署边界证实确属新运行环境时才生成新 epoch；普通服务重启和手工删除 `/run` 不构成新环境证明。合法运行中发现运行目录缺失且无法确认全新环境时，报告不确定，拒绝新授权；仅允许受控人工初始化审核，不设计自动重建或专用检测目录被人为删除的机制。不能通过重新生成 epoch 自动清除持久保护。实际 Incus 容器运行目录寿命及合法冷启动证据须实机验证。

## 6. Ownership 与原生运行事实（A05、A06、A11）

### K-O-01 · 当前归属及原生 Run 结构

依据：C-B03-01～03、C-B03-05、C-G-11、C-B05-11、C-L1-03。

`ownership` 的权威内容：schema、boot_id/runtime_epoch、resource_id、port、publication_id、mode、`ownership=idle/reserved/occupied`；Reserved 含 session、固定 `deadline_cs`，无 invocation；Occupied 含 invocation、PID、start tick、取得时间 `acquired_cs`，Managed 还含 session；Idle 无当前 owner，但保留或引用本次已确认空闲的依据。必要的上次轮次结束信息可以通过独立原生档案引用。Unknown 是诊断推导，不能以写一个 idle 来修复。未发布的新登记/冷启动可合法具有明确的 idle 记录（publication_id 为 `-`）。

每一已取得的原生实例 `runs/<invocation>.state`（或等价按轮次保存的公共记录）关联 resource_id、publication_id、boot/epoch、mode、session（Native 为 `-`）、invocation、pid/start、取得时间、实际定义/镜像身份引用及原生退出结果、释放证据、退出时刻。`SERVICE_RESULT/EXIT_CODE/EXIT_STATUS` 保存为独立事实（合法枚举/数值、未知明确标识）；释放字段 `released=yes/no` 只有证据足够时置 yes，无法核验不等于未发生退出。不得以原生结果成功自动置 Managed normal。当前 ownership 是授权事实，原生历史是已取得证据；禁止通过更新旧历史直接替换当前归属。

### K-O-02 · Reserve 与合法预约结束

依据：C-B03-01、C-B03-04、C-B03-05、C-B04-02、C-B04-04、C-B05-02、C-S-01、C-S-03、C-S-06。

Managed Reserve 在 R 内核验 available、身份、模式、client/export、session 未被使用，固定 deadline 从首次接受起算。先可靠 Hold，再保存 Reserved、L3 Session/current 等必要记录，完成交接后才 admitted；所有部分失败保持阻断。没有必要为预约延长而周期写入。相同当前合法且未消耗、未关闭、未到期的 Session/Client 重试只返回 admitted，原 deadline 不变；不得为同 Session 新建 Run。到期或原生合法未启动 Close 的核心判据继承 v0.0.9：phase reserved，Run/PID/start/原生退出及取得证据均未建立、released=no，且 L2 能证明未取得实际导出资格；矛盾事实不释放。客户端 device=connected 形成原契约的 reservation_device_conflict；device=disconnected 可合法结束未启动预约；device=unknown 保存事实、禁止以后消耗该预约，保持固定 deadline，按原未启动证明到期处理。不能仅凭未发现 QEMU 或 Heartbeat 缺失解除预约。合法结束先保存 not_started 依据、归属释放，再持久 Clear 并记录交接；不计作实际 Run normal。

预约事务拥有固定期限及结束规则。Admit/Export/未启动 Close 与 Core Scan 调用同一预约审核逻辑（K-S-03），在 R 内重读本轮身份与事实；在 `now >= deadline` 时不得返回新 admitted 或消耗预约，即使 Scan 尚未运行。合法未启动结束与 Held 解除必须使用本段同一判据，不增设 Scan 专用释放路径。旧目标触发不结束后来预约；重复结束不重复形成终态日志或解除保护。

### K-O-03 · Acquire 与预先记录

依据：C-B03-02、C-B03-05、C-B05-03、C-L1-02、C-G-15。

R 内核验 K-P-05、K-U-03；Managed 在取得前调用 K-O-02 的同一预约期限审核，不能把之前收到 admitted 或 Scan 未发现过期作为取得凭据。Managed 原预约不可重复消耗，只有与持久 Held owner 匹配的本轮可取得；Native 无预约且 Clear。保存原生 invocation/PID/start 及 mode、取得事实、占用；Managed 建立 Run 关联并保存 active 事实，全部必要档案提交后才 exec。若任何记录失败不执行 QEMU，并按 K-G-06 利用已有 Held/归属/未完成交接等事实保持阻断，只有不足时增加最小标记；ExecStopPost 仅对对应 invocation 进行事实收集和合法 Release。禁止把 Acquire 部分失败无条件当作未启动预约自动 Clear。Occupied 表示已授予独占，不表示文件打开/协商/挂载成功。

### K-O-04 · Finish 与 Release

依据：C-B03-03、C-B03-06、C-B05-10、C-B05-11、C-L1-03、C-B04-08。

按 invocation 查找本轮原生事实，不需读取登记或当前 mode。核验 PID/start（`/proc/PID/stat` 解析 comm 中括号/空格，区分读取错误与真实消失）、原生控制组及相关占用边界；保存 systemd 退出事实，证明物理释放后才能解除本轮 current ownership。原先 `process_released()` 的 PID/start/Z/X 证据可作为组成部分，但不是整个原生占用和激活证明。若进程存在或证据不足，保留 Occupied/Unknown，不能清除。保存失败不丢弃已取得事实；尽力独立记录日志并保留必要阻断。对没有获得归属的 invocation 只记录相应拒绝/原生事实，不消费或解除其他轮次预约；迟到 Finish 仅在匹配原档案和合法保留范围内补充原轮，不写新 current。Managed 物理 Release 不解除 Held；Native 不创建 L3、失败/正常裁定或新 Managed Blocked。Managed Finish 依据原轮身份进入 K-L-03 的同一退出期限审核；已过期仍独立记录原生退出事实，不将晚到的事实解释为正常裁定，不让旧 Finish 推进新轮。合法结束原生轮次可按 K-S-04 清理符合条件的本资源历史。

### K-O-05 · 正常状态转换与异常组合

依据：C-B03-05、C-B04-01～04、C-B05-05～08、C-G-06、C-G-13。

| 事件 | Ownership | 持久 Protection | L3（Managed） |
| --- | --- | --- | --- |
| 发布成功且空闲 | idle | clear | 无当前轮或合法已结束 |
| 合法 Reserve | reserved | held | reserved |
| 合法 Managed Acquire | occupied | held | active |
| Close/Finish 已开始 | occupied 或 idle | held | closing |
| 正常 Close 条件齐备 | idle | held | ready |
| Confirm 裁定已保存，Clear 未可靠完成 | idle | held 或提交不确定 | finished/normal，交接未完成 |
| 正常交接完成 | idle | clear | finished/normal，交接完成 |
| 异常裁定 | occupied 或 idle（也可能未知） | held → blocked；失败保留约束 | blocked/failed |
| 合法未启动结束 / 人工解除 | idle | clear | released，保留原 result/reason |
| Native Acquire/Release | idle → occupied → idle | clear（无遗留保护） | 不适用 |

这是正常完成后对应关系及典型部分失败，不是从 phase 推导权威归属的程序。任何不一致都要保留原事实、拒绝依赖其安全性的新授权；不自动改写历史使表面一致。

## 7. Managed Core、协议及交接（A06、A11）

### K-L-01 · Session 档案及权威字段

依据：C-B05-01～04、C-B05-08、C-B05-10～13、C-B03-06、C-G-02。

冻结 v0.0.9 服务端现有 keys：`session client run pid start phase deadline native device client_fault qemu_result qemu_code qemu_status released result reason ended`。新结构保留这些业务语义和输出字段；不得把既有 `native`（客户端原生 detach 结果）误用作新 `mode`。L3 档案额外关联 `schema, resource_id, boot_id/epoch, publication_id, mode=managed, protection_handoff`。对原生 pid/start/qemu_*、released 等字段，优先引用 B03 对应原生实例；若为兼容历史输出保存快照，必须标明取得证据的原身份，不允许它独立决定当前归属。`current` 仅为当前 Session 指针，必须与同资源及身份匹配，不能代替历史查找。L3 没有 Native Session。

| 字段 | 值域/含义 |
| --- | --- |
| phase | reserved/active/closing/ready/finished/blocked/released |
| result | pending/normal/failed/not_started |
| deadline, ended | 同 Boot 单调厘秒整数；deadline=0 用于原 active，ended=0 为未结束 |
| native | `-` 或 success/failed/signaled/not_executed/unknown |
| device | `-` 或 disconnected/connected/unknown |
| client_fault | `-` 或 control_timeout/control_error |
| reason | `-` 或冻结契约对应的原因代码（不得改写已裁定历史） |
| run | `-` 或匹配 B03 的 invocation |
| protection_handoff | pending/done（当前裁定到持久保护的交接记录，不是当前保护权威） |

phase=reserved 时 run 未建立；active/closing/ready/finished 正常路径要求 Run 合法；blocked/released 可由未启动异常产生，无 Run 不得冒充实际运行。normal 只能对应合法 Run 的 finished 及其合法历史，不用 `released` 伪造 normal。所有固定行旧格式须以 schema 或可明确识别的新布局迁移，不靠行数猜测新旧。

### K-L-02 · 冻结控制线协议

依据：C-B05-01、C-B05-02、C-B05-04～06、C-B05-10、C-B05-14、C-B06-02、C-O-02。

维持控制端口 11120、protocol=1、每连接单请求/回复、ASCII 词元及现有最大行 512 字符边界。原请求语法：

```text
1 admit PORT SESSION EXPORT CLIENT
1 heartbeat PORT SESSION
1 status PORT SESSION
1 close PORT SESSION NATIVE DEVICE CLIENT_FAULT
1 confirm PORT SESSION RUN
```

原响应：`1 REPLY SESSION RUN REASON`，未建立 Run 用 `-`；客户端仍检查版本、Session、Run、reply/reason 及语义一致性。保留 `admitted`（run=-, reason=-）、`active/closing`、`waiting/ready/complete`（合法 Run、正常回复 reason=-）、`failed/rejected` 和 `available/unavailable` 的原用途，不扩展线协议字段或新成功词。校验长度、字段数、端口、Session/Run 格式、Export/Client 和原 native/device/fault 枚举；不可关联请求不虚构成功。新内部错误须使用兼容原因代码或无成功应答的控制失败路径，不能迫使旧客户端接受新消息。保留 admit 幂等、close 同一事实重放/矛盾拒绝、confirm 旧轮重放。Native 不接受新的 Managed Admit；历史合法 Managed Confirm 不由现在 mode 拒绝。Heartbeat 即使观察未安排，也可按原兼容方式读取现有受管阶段并回复，但不自行启用预期或写权威状态。

### K-L-03 · Close、Ready 与失败裁定

依据：C-B05-04～08、C-B05-11、C-B05-13、C-B03-04、C-S-01、C-S-03、C-S-06。

Close 在匹配 Session 上独立保存客户端原生退出报告；合法异常/unknown 是事实，不以成功为保存前提。原相同报告重复不得覆盖已保存值；矛盾报告返回原 `conflicting_close` 边界。原始 Closing 从首次合法 close/正常 finish 等符合原契约的事件起算，不因顺序不同或重复通信重置。等待真实退出事实时可返回 waiting；ready 必须同轮客户端 native=success、device=disconnected、client_fault=-，服务端 QEMU success/exited/0、已确认物理释放、合法期限与身份满足；不以仅存 ready 标志替代必要证据。异常、超时或身份矛盾按 v0.0.9 对应规则形成失败裁定并交 B04 Block；已形成终局后迟到客户端/QEMU 事实只能补充原证据，不推翻既有 verdict。若 B04 Block 未可靠完成，原 Held 或不确定状态仍阻断。已确认 Native 原生异常退出不进入此规则。未启动预约分支依 K-O-02，保持原 not_started/冲突裁定口径。

退出事务自主管理 Closing/Ready 的固定 Deadline。Finish/Close/Confirm 和 Core Scan 调用同一退出审核逻辑（K-S-03）：R 内重新核验本轮身份、当前阶段、原始截止和当前单调时间；尚无合法正常裁定且到达截止时，依原规则形成 `failed / close_timeout` 并向 B04 交接 Block。Scan 不自行推导原因或写裁定；已形成裁定、迟到事实和有限保护交接依原契约处理，不能重复裁定或改写旧结果。

### K-L-04 · Confirm、持久 Clear 和可重放凭据（J03）

依据：C-B05-06、C-B05-12、C-B05-14、C-B04-04、C-G-16、C-S-03、C-S-04、C-S-06。

```text
匹配 Session/Run + Ready + 原期限内合法 Confirm
  → R 内保存 finished/normal（冻结裁定及 ended，不先 Clear）
  → 保留交接阻断，B04 核验匹配 Held + B03 release
  → 可靠持久替换：clear + 同轮 normal receipt
  → 保存 L3 protection_handoff=done
  → 核验完成并解除交接阻断
  → complete
```

首次正常裁定前必须执行 K-L-03/K-S-03 的同一退出审核，不能依赖 Scan 已处理超时。保存正常裁定是原 deadline 内的裁定时点；后续持久交接不重新开启 Closing，不能把已保存 normal 在期限到达后改为 close_timeout。首次 complete 必须晚于可靠持久提交及历史完成依据；若写入失败，保留正常裁定，不发 complete。候选兼容表达为不发送成功回复并按原传输失败/超时路径结束该控制实例（客户端可按原有预算重试；不能发送新的 `pending_clear` 等协议词）。重试必须核验同一原身份，仍在原有有限重放条件内；若 Held 仍属本轮可完成 Clear，若已经 Clear 则只能按 K-P-03 的同轮 receipt 核验并补写完成标记；对历史 done 只回原 complete。对旧轮请求即使新 Held 已建立，也不触碰新 owner。超出合法重放窗口且交接不明时保留证据及保护，显式审核；不无限期重试。历史响应资格必须依据 K-S-04 独立审核，不以历史文件是否还存在为依据。T01-G 的服务端 normal / 客户端未收到最终回复可同时成立。

### K-L-05 · 客户端核心 context 与身份校验

依据：C-B05-09、C-B05-15、C-O-04、C-O-01、C-G-07。

核心 `/run/nbd-monitor/<device>/context` 由原生 `nbd@.service` 本轮 ExecStartPre 自己建立，至少 schema、native_invocation、session、host、port、admission=pending/admitted、必要的设备身份/本地 Boot；不依赖 Observer `monitor` 文件或其 Invocation。Core 在原生启动后可保存 `online`（原生 ID 关联）供 Observer 读取；Finalize 保存 stopping/stopped/closing/final 等本轮事实及原生 detach/设备观测，原有本地 `close.lock` 和重复 Finalize 识别保持。`/etc/nbdtab` 及 monitor 配置只在新登记解析，旧退出按 context 的保存端点与本轮身份，不被运行中配置改变。原有 `native_stop_status` 对真实 systemd Invocation、ExecStop code/status、两次设备 sysfs 观测的验证继续保留。context 不可信时不得向任意服务端发 Close；不以新端点或历史 final 猜测当前结果。

原 binding 为可选身份快照，不是 Run 关联权威。候选按 native_invocation 独立文件保存只允许首次有效 Run（Session/原生身份匹配，原子替换；不可用旧文件覆盖新轮）；Finalize 只读取已经存在的可信快照，不等待，也不以关闭 Observer 删除原有证据。没有 binding 时，仍由合法 close:waiting/ready 回复独立取得 Run，并用同一 Run confirm；此后所有回复 Run 必须一致。控制回复验证、原有设备检查、预算及 final 结果记录继续回归。未来 Dracut 只受益于该身份/执行环境开放性，本轮不实现跨 switch_root/shutdown 环境。

### K-L-06 · 客户端 systemd 依赖最小修订

依据：C-B05-15、C-O-01、C-O-06、C-L1-01。

核心 drop-in 保留 `ExecStartPre=... admit %i`、`ExecStartPost=-... observe-start %i`（必要核心 online 事实或等价实现）、`ExecStopPost=... finalize %i`，移除对 `nbd-monitor@%i.service` 的 `Requires=` 及核心启动必须等待其 ready 的关系。原生 `ExecStart/ExecStop`、30s/180s 外部保护、原生网络/远程文件系统退出顺序保持经审核的基线。Observer 服务采用独立可选安装/启用，可通过弱依赖/显式启动跟随原生连接，不能通过 Requires/BindsTo 反向使核心停止，不能通过 Before/After 等同步等待让核心启动或退出依赖观察进程。`PartOf` 若保留仅允许从原生到 Observer 的生命周期传播，必须实测人工 stop Observer 不停止 nbd@、原生退出不等待 Observer 持续通信。核心可不安装 Observer 单元即可通过 admission/detach/finalize。具体 unit graph 用实际 systemd 验证，不只靠删除一行 Requires。

## 8. Optional Observer：独立安排、档案及观察权限（A08、J05）

### K-H-01 · 显式观察安排及其作用域

依据：C-O-01、C-O-05、C-O-07、C-B05-15、C-G-07。

候选采用观察者自己的每资源配置 `/etc/nbd-observer.d/PORT.conf`（仅观察模块维护、与 resource_id 关联），最少 `schema, port, resource_id, observe=yes/no`。不塞入登记册、持久资源状态或核心线协议。未安装或未安排观察的合法部署为 Disabled，明确配置 No 为 Disabled；正常读取中已知应有的配置缺失、配置损坏或关联不可信为 Unknown。不另建一份观察配置的权威副本来检测人为删改；若单凭缺失无法区分合法未安排和意外丢失，应报告未确认而非 Healthy。候选迁移将旧确实启用 Heartbeat 的资源显式设 Yes，确认无观察安排的设 No；不要将所有资源统一猜测。客户端是否启用 Observer 服务由其自身配置/部署确定，服务端安排表示期望，不假定客户端进程一定存在。Native 不安排 Managed Heartbeat。

观察安排的修订限定在安全静态窗口，由 Observer 的配置业务或受控部署维护；B06/B02 仅提供必要只读审核，不参与观察写入。发布期间安排稳定是纪律前提，不为在线直接修改安排设计检测、版本追踪、自动协调或适配。下一次合法 Publish/Initialize 后的 Run 按明确安排观察；人工停止已安排进程不等于取消观察，仍可形成 Gap。不要求两端自动协商，服务端 Yes 而客户端没有启动 Observer，只如实记录观察缺失。安排不可读不阻断核心发布/连接/退出。核心保存原生取得时刻，Observer 读取该事实即可建立首次缺失观察覆盖，不让核心等待观察初始化。

### K-H-02 · 观察记录及状态推导

依据：C-O-02～05、C-B05-09、C-S-05、C-B06-01。

建议按 `resource_id + boot/epoch + session + run` 保存 `/run/nbd-observer/` 下独立观察记录（不使用单个可被旧轮覆盖的全局 heartbeat 文件）。字段：schema、关联身份、expectation=yes/no/unknown（仅 Observer 自己的事实）、start_cs、last_cs（未收到用 `-`）、gap=yes/no、last_source=export/heartbeat/`-`，必要的观测错误诊断。以合法活跃核心事实为对象；预期 Yes 从原 Export 时刻计首个 30s Gap，收到合法 Heartbeat 记录时刻，首次 Gap 和 Recovery 保留 v0.0.9 日志语义；Disabled 不产生虚假 Gap，Unknown 不推导 Healthy。观察状态推导为 disabled/awaiting/healthy/gap/unknown/not_applicable；Gap 不是 failed，不改变生命周期。关闭、ready、blocked 等非 active 不继续记录该轮正常心跳；允许原兼容回复读取阶段。不以 heartbeat 持续存在证明进程或文件系统安全。首次 Scan 或 Heartbeat 可依据静态观察安排与已保存的原生取得时刻建立本轮观察；无须额外证明管理员没有在线改变安排，也不追踪非法变化。正常读取发现文件/关联异常时报告 Unknown，不能凭首个 heartbeat 反推早先预期。

### K-H-03 · Observer 故障隔离及本地 binding

依据：C-O-03、C-O-04、C-O-06、C-G-09、C-G-15、C-B05-15。

核心不调用需要等待的观察写入，不在 R 内读取不必要的 observer 配置或持 H。Observer 可读取核心原子身份快照，按自身锁/非阻塞审核维护本轮观察，确认身份后写本轮专属文件；迟到写入不能覆盖新轮或修改核心。Heartbeat 请求兼容响应优先，观察失败记录自身日志，不生成核心失败裁定；若自身快照不一致只拒绝/报告观察错误，不尝试修正核心。公共 Timer 的核心触发与可选观察分派独立，初版可先分派核心自检再分派观察；观察子业务的等待须有限且不能因单项失败阻止核心后续轮次（K-S-03）。Observer 不调用核心 expire；历史清理不再作为 Scan 独立任务。客户端 binding 使用 K-L-05 的按原生实例关联一次性记录；停止 Observer 时不要求等待其退出才 Finalize。Observer 缺失、启动失败、崩溃、文件写入失败和长期无通信均应有独立验收，不仅验证“零成功 heartbeat”。

## 9. 时间保护及并发交接（A06、A11）

### K-T-01 · 冻结时间参数与计时域

依据：C-B03-04、C-B05-05、C-B05-14、C-S-01、C-S-06、C-O-05。

| 参数 | v0.0.9 值 | 范围 |
| --- | --- | --- |
| admission_window | 30s / 3000 cs | 服务端首次合法预约；不续期 |
| heartbeat_interval | 10s / 1000 cs | 可选客户端 Observer |
| heartbeat_gap_window | 30s / 3000 cs | 已安排的服务端观察 |
| close_window | 120s / 12000 cs | 服务端 Closing 原起点 |
| replay_window | 150s / 15000 cs | 服务端非当前历史保留及响应资格边界，当前终态按原契约；见 K-S-04 |
| finalize_window | 150s / 15000 cs | 客户端 finalize 入口起，含本地锁等待 |
| request_window | 10s / 1000 cs | 单次控制请求，不超过剩余预算 |
| retry_interval | 1s / 100 cs | 普通通信故障重试 |
| waiting_interval | 5s / 500 cs | close waiting 轮询 |
| control RuntimeMaxSec | 15s | 独立外部保护 |
| native start/stop | 30s / 180s | 原生外部保护，不增加协议预算 |
| scan timer | OnBootSec=5s / OnUnitInactiveSec=5s / AccuracySec=1s | 周期触发，不是硬实时保证 |

继承同主机、同 Boot 的单调厘秒时间语义（现有 `/proc/uptime`）；不跨主机相减，不把 wall clock/NTP 调整影响 deadline。到期条件 `now >= deadline`，客户端确认成功须在其硬截止之前获得并校验；服务端 Confirm 正常裁定也须在合法期限内。原始时间起点不改；保留原末端预算压缩（单次请求取 min(request_window, remaining)，等待不得耗尽所余预算）。周期到期处理允许实际调度延迟，但新授权/裁定必须由事务自行复验时限（K-O-02、K-L-03、K-S-03）；Timer 到达时刻不代替锁内真实审核时间。初版保持无外部请求时的主动到期，不以按需到期替代；Status 不做 expire。

### K-T-02 · 锁与持久 I/O 纳入现有预算

依据：C-G-09、C-G-15、C-B05-12、C-B05-14、C-O-06。

进入有限请求/Finalize 后，获取资源锁、读写记录、持久提交、重试等均消耗其原剩余预算，不能各自重新计时或新加“持久提交窗口”。客户端本地 `close.lock` 等待纳入原 150s。服务端核对 deadline 时须在可能阻塞操作之后重新读单调时钟，不能用获取锁前的旧 now 授权。对已合法形成正常裁定的后续 Clear，迟到不改写 normal，但超过原控制实例/重放条件不承诺成功回复，仍保留必要证据和保护。可用限时 flock/外部 unit 预算约束等待，但不得承诺能杀死不可中断 I/O；遇到不确定提交用 K-G-06。对共享持久存储性能必须做实测，原时限不可未经契约修订擅自增大。原生 Finish 必须保留已取得事实，不因旧 deadline 过期而跳过保存。

### K-T-03 · 必须可验证的并发不变量

依据：C-G-04、C-G-15、C-B02-04、C-B03-05、C-B05-12、C-O-06。

| 竞争 | 不变量 / 线性化依据 |
| --- | --- |
| 两个 Add | G 防止登记覆盖丢失；冲突身份仅一项授权 |
| Modify/Remove 与 Publish | G→R；定义与持久关联、发布身份不允许交叉成功 |
| Unpublish 与 Reserve/Acquire | R 内 idle 核验+关 gate；先取得归属则撤销拒绝，先关门则新取得拒绝 |
| 两个新取得 | R 内权威归属及 Held；同轮幂等不增加归属 |
| Release/Clear 与新 Reserve | 独立物理释放、持久 Clear 和交接完成均成立，才能重新取得 |
| 旧 Finish/Confirm/Unlock 与新 Run | 匹配复合身份，旧响应无新处置权 |
| 业务事件与 Core Scan 同轮竞争 | R 内同一审核规则；每轮只形成一次终态及合法保护交接，已成立裁定不重写 |
| 迟到的轮次绑定触发与新轮 | 目标复合身份匹配才可处置；无绑定资源触发只允许重读当前事务并审核其自己的期限 |
| Observer 与 Finalize | 不反向持锁/等待，独立绑定按原生实例，不能修改退出事实 |
| 进程在持久 rename 后退出 | 既有事实或必要最小标记及可靠提交证明，不能靠 flock 释放打开新授权 |

不引入通用并发平台；所有正常业务入口必须遵守相同的锁、身份和授权顺序。测试应覆盖进程终止、并发请求及不同资源无关 I/O 故障，不能只用顺序单元测试代替。

## 10. Status / Diagnostic / Scan / 日志（A10）

### K-S-01 · 状态视图及原因表达

依据：C-B06-01、C-B06-02、C-B06-03、C-G-08、C-G-13、C-O-05。

查询枚举登记、持久 `.state`、本次 Boot publication/ownership/Session/原生状态的必要并集；不可因为无登记而隐藏 orphan 保护。`list/show/check` 候选输出含 port、resource_id、registered、image/export/mode（定义与实际分列）、desired_publish、actual_published、gate、ownership、protection、lifecycle_phase、observer_expectation/status、available、reason；Native 的 L3 字段为不适用，未安排 Observer 不是错误。用明确字段值 unknown / not_applicable，不能将未知归并成 no/idle。`actual_published` 与 Socket Active 分列，Available 按 K-P-05 计算。若配置损坏仍尽力提供独立运行事实，并明确相关配置无法核验。Diagnostic 只汇总正常读取已经取得的事实，不增加非法变更追踪或修复业务。对于无法通过现有合法入口处理的异常，保留现场并停止新授权即可；不要求自动恢复。不会生成第四份权威状态表。

候选本地原因类别：not_registered、not_published、publish_failed、state_missing、state_invalid、identity_mismatch、image_missing、identity_conflict、reserved、active、closing、ready、held、blocked、release_unconfirmed、handoff_incomplete、legacy_protection、infrastructure_not_ready、observation_unknown；可附详情和多个阻碍条件，主 reason 固定优先级（未知/身份冲突优先于可用性表面状态）。这些不是新线协议枚举。旧 `status/report` 仍返回 `available/unavailable` 及原来合法受管 reason（reserved/active/closing/ready/blocked 等）；新内部不确定条件用兼容的受限 reason（建议 `unknown`、`not_published` 等仅在冻结客户端能接受的语法内，具体映射需回归测试），禁止未知误报 available。管理 JSON/表格具体输出格式留实施阶段，不需新增 API/HTTP 服务。

### K-S-02 · 严格只读及并发读取

依据：C-G-08、C-B06-01～04、C-B06-06、C-S-06。

禁止 Status/Diagnostic 创建或 truncate 锁/状态目录、执行 expire、更新观察、清理历史、修复 socket、修改档案或其业务相关元数据。读锁可只读打开已存在的稳定锁 inode，再获取共享 flock；没有锁且无法可靠确认快照时报告 Unknown，而非创建锁。读取权威文件避免 atime 副作用成为业务元数据变更的争议；候选部署使用 noatime 或只读 `O_NOATIME` 等可验证机制，验收前明确文件系统 atime 口径。允许并发其他合法写入，但查询自身无业务副作用。多资源视图不要求全局瞬时原子快照，各资源给出单次自洽读取；若非锁定的原生事实在观测中变化，重读有限次或报告不确定，不能继续执行业务修复。状态查询不参与长期等待 I/O 或全局写入。回归 v0.0.9 T04 及真实 blocked/expired 等场景。

### K-S-03 · 事务自主生命周期与公共触发设施（J07）

依据：C-S-01～06、C-G-09、C-B03-04、C-B05-07、C-B05-14、C-O-06、C-B06-02。

**事务拥有期限和裁定规则，业务事件是主要触发，Scan 是补充触发。** Transaction 表示既有预约或退出过程，不引入通用事务对象、调度器、新常驻进程或新的持久状态。

初版保留 `nbd-scan.timer`/`nbd-scan.service` 及 K-T-01 原有参数。Scan 只枚举相关 `/run` 事实中的对象并分派，不解析总登记册或验证无关镜像，不以枚举时的状态/期限作裁定依据，不直接写任何权威业务状态。核心分派调用预约审核及退出审核，Optional Observer 分派调用自身观察审核；Native 不参加 Managed 裁定。历史清理不再作为独立周期任务。

| 触发 | 所属审核入口 | 边界 |
| --- | --- | --- |
| Admit / Export / 未启动 Close | B03/B05 预约审核（K-O-02～03） | 到期不再授权，合法未启动结束及保护交接依原规则 |
| Finish / Close / Confirm | B05 退出审核（K-L-03～04），B03 保存原生事实 | 到期拒绝新的正常裁定；已成立裁定、晚到事实及有限交接按原契约 |
| Unpublish 等管理事件 | 必要时调用同一所属到期审核，再核验管理入口资格 | 不等待，不强制结束有效事务，不自动 Unlock；不为满足管理请求创造条件 |
| Core Scan | 上述相同预约/退出审核入口 | 无独立 expire 裁定路径；初版补充无请求时的主动到期 |
| Heartbeat / Observer Scan | K-H-02～03 | 仅观察域，不触发核心 expire |
| Status / Diagnostic | K-S-01～02 | 严格只读，不进行到期或历史清理 |

**统一审核的必要顺序：** 所属入口在 R 内重新取得权威状态和身份，读取本轮原始 deadline 与当前单调时间；按 K-O-02/K-L-03 和 K-T-01～02 决定合法状态转换、裁定及 B04 交接。不以调用来源改变期限、判据或权限。不持锁等待外部事件；可采用已持锁的内部审核函数，禁止同一调用重复获取 R 造成自锁。对已经保存的合法终态及有限补完，按原契约执行，不重复裁定。Finish 等入口必须独立保存已取得事实，不得因到期而跳过。

按资源枚举的无轮次绑定触发，只能在锁内按重新取得的当前事务事实审核；如果枚举或事件已绑定具体轮次，则必须匹配 resource_id、runtime_epoch、publication_id、Session/Run 等适用身份，旧目标不存在或已被替代即不对新轮执行该目标的业务。不得把陈旧快照或 Timer 触发时间用于当前授权。重复触发不得重复写终态/统计日志或解除其他轮次保护。已有权威事实足以判定时不增加 trigger ID、触发队列、事务版本或专用状态文件。

核心与观察共享触发设施而非业务依赖；Observer 不安装、停止或故障时核心仍主动到期。单项错误、锁忙或档案缺损独立报告，继续其他安全对象；`set -e` 不得中止整轮。采用有限等待及必要的资源/观察分派隔离，不能因观察阻塞耗尽核心时间预算；共享底层 D-state 不承诺硬实时，实测不足则复审触发实现，不放宽裁定规则。Scan 自身不重新 Publish、Unlock、停止服务、补造退出事实或清除持久保护；这些只由有权所属业务依契约处理。

**未来边界：** 本轮不取消核心时间触发，也不预建一次性 Deadline Timer 或按需到期补偿。未来替换只改触发设施；若选择按需到期，必须先审核无请求时裁定/日志延迟及冷启动遗留保护增多的业务差异。只有核心主动触发已被替代或经批准修改时效契约，Scan 才能完全归属 Observer 并随其移除。

### K-S-04 · 历史响应资格与按需清理（J07）

依据：C-S-04、C-B05-08、C-B05-10、C-B05-12、C-B01-03、C-G-16。

保持 v0.0.9 当前终态及非当前历史的保留口径；**逻辑响应资格与实际删除分离**。当前合法终态仍按原 current 规则处理，不以 150s 一律拒绝。对已被新轮替代的已结束历史，按本 Boot 的 `ended` 和 replay_window=150s 审核；候选明确边界为 `now - ended < replay_window`，到达截止后即不因文件仍存在而获得额外重放资格。不得因重放刷新 ended；如果当前终态在被替代时已超过窗口，非当前历史不另开新窗口。此为将原扫描删除条件显式用于响应授权；冻结版依实际扫描删除存在调度延迟，需回归核验此边界与 v0.0.9 合法重放口径的兼容性，不宣称原实现精确按时拒绝。历史 Confirm 仅在合法 Session/Run 及完成依据成立时返回 complete；历史响应不处置当前归属/保护。未完成交接不得以存在 receipt 或旧档案无限延长重试权限，原有限补完依 K-P-03/K-L-04。

历史退役由产生或结束相关档案的所属业务按需触发，例如成功建立新轮、合法结束轮次（包括到期产生的结束事件）。Managed 历史由 B05 协调，原生记录由 B03 维护，Native 不依赖 L3；在各自授权及必要 R 内核验本资源、原身份、非当前、已结束、保留窗口到期、没有未完成交接或必要证据引用，才可删除。清理原生记录不得早于仍引用它的 L3 或必要恢复证据。对当前轮、未确认物理释放、仍需保护审核、故障证据或未知事实保留；不删除持久保护、未处理 orphan、锁 inode，不因注销清空历史，端口复用仍按原 resource_id 区分。无新历史产生时允许合法历史留存，不设独立清理 Timer；高频轮次采取有限的资源级清理，不做全局遍历、不阻断关键裁定和控制应答预算；清理失败仅记录/隔离，不撤销已成立事实或扩大权限。历史文件仍存在不表示可以再次响应或执行。

验证：无业务时历史可延迟删除；合法新轮/结束事件能清理符合条件的旧记录；窗口前、等于、之后的响应判据和物理保留相互独立；当前终态、未完成交接和必要故障证据不被误删；无 Observer 及 Scan 暂停的受控验收中同样成立。

### K-S-05 · 日志及监控语义

依据：C-B06-06、C-B05-08、C-B05-11、C-O-02、C-G-10。

保留冻结版 Managed 结构化日志字段 `event, port, session, client, run, result, reason, native, device, client_fault, qemu_result, qemu_code, qemu_status, released` 及原观测事件语义；允许增加 schema/resource_id/boot/mode 等诊断维度，但不改变既有字段含义。原正常/失败裁定形成一次，重复 Confirm/手工解除不再次计入 normal/failed；normal 裁定与持久 handoff 完成分别记录，不能用重复 final 冒充已解除。部分故障可能导致日志缺失/重复交付，历史权威为本地事实而非远端日志，统计按轮次去重。未启动预约、拒绝激活、Native 原生退出、观察缺失与实际 Managed Run 正常/失败分开。Native 以 invocation、mode=native 及原生结果记录，不伪造 Managed Session/Run。现有统一日志接口 C1：正常向 journald 输出、系统级 rsyslog 转发；不在核心实现专用可靠远端投递，不以远端日志确认作为提交条件，不因日志缺失解除保护。本轮不开发指标/Web UI。

## 11. 初始化、迁移、部署及回退（A09）

### K-M-01 · 初次建立新格式与旧版迁移

依据：C-B02-06、C-B01-04、C-B04-06、C-G-11、C-G-14、C-O-07。

只允许经受控、逐资源审核的安全静态部署迁移：核实旧定义、真实数据监听/服务、客户端卸载和归属、安全保护及历史证据；旧 `/run` 空、旧 version 或旧 enable 不是 Clear 的充分依据。迁移将可信旧定义转为显式 mode=managed（旧版受管默认）、生成新 resource_id 和合法持久状态；先按 J01 建立状态再写入对应新定义，协调旧单元启用及本次 init。旧已启用的数据 socket 仅在管理员明确核验后转化为持久 Yes，不凭启用状态跳过发布安全审核；旧未启用资源不默认为 Yes。旧 observer 已启用的诊断安排显式迁移。迁移期间关闭新取得，保留旧证据及可核验备份，不混用旧/新运行期记录。存在旧保护或不确定状态时拒绝正常 Clear 导入，先按经审核的既有恢复流程处理；不把未能迁移的资源无声丢弃。

### K-M-02 · 持久目录与生命周期安装边界

依据：C-B02-01、C-B02-06、C-B04-07、C-B05-15、C-G-09。

`/var/lib/nbd-server/resources/` 必须真正跨服务器/容器冷启动持久存在，生命周期服务不得将其配置成会在 unit stop 自动清除的 RuntimeDirectory。容器重建/卷迁移需要同时保全登记与可信持久状态；核实真实 mount、所有权及同步语义。`/run` 仅当前运行环境使用；不能随普通 unit stop 清理整个公共运行档案，继续保留 RuntimeDirectoryPreserve 类保护或等价生命周期。安装程序幂等但不重建已存在且状态异常的资源文件；卸载/回退不是清除权威保护的授权。首次缺少全局持久目录的合法新部署与既有部署意外丢失必须由部署审核区分；不能仅 `mkdir -p` 后把所有登记默认 Clear。客户端可仅安装核心而不安装 Observer，服务器共享 L1/L2，Native 模式不得要求 L3 客户端。

### K-M-03 · 迁移/回退不得绕过新保护

依据：C-B02-06、C-B04-06、C-B06-04、C-B06-05、C-G-06、C-G-10。

若回退 v0.0.9（不识别新持久状态及 Native），先关闭新取得并人工核验各项资源无未处理保护/归属、退出及历史证据保存；不得启动旧 socket/service 绕过 Held/Blocked 或把旧备份当作安全回滚。存在旧保护必须保持拒绝，直至通过合法路径处理，不能由回退程序自动删档。保留迁移前后版本、受控部署档案、单元及发布安排；不设计非法备份自动恢复或运行期指纹跟踪。明确旧客户端协议回归与版本组合边界。正式实施次序及测试工具由第五篇确定。本篇不实施 Dracut NBD Boot、Web UI、Exporter、镜像管理或远端存储身份扩展。

## 12. 技术收敛决议、待审核选择与验证边界

### 12.1 本篇提出的具体技术选择

以下为 v0.3 按 §0.1 删选并同步 J07 后的技术选择。用户已认可删选原则及主要方向；具体实现、字段组合、参数仍待审核和验收。保留 V 编号供与 v0.1 对照，不将其理解为已实现或必须采用特定物理布局。

| 编号 | 技术选择 | 理由及代价 | 对应 K |
| --- | --- | --- | --- |
| V01 | 仅保留稳定 resource_id；删除 Definition Digest，Modify 只写登记册 | 区分合法端口复用；无需同步定义内容或摘要，不为绕过纪律的直接修改增加检测业务 | K-ID-01、K-R-01～04、K-P-01～02、K-U-01 |
| V02 | 资源级持久状态保留最近 Clear receipt，同 Boot L3 保存交接完成依据 | 原子证明 Clear 属于哪轮；防止旧 Confirm 解新 Held；增加一个有限凭据槽，不持久化所有历史 | K-P-01～04、K-L-04 |
| V03 | 优先复用已有阻断事实，仅不足时使用极小本 Boot transition 标记 | 合法业务部分失败不误授权；不为单文件 Modify 或其他无需额外阻断的业务引入事务标记 | K-G-06、K-U-02、K-O-02～03 |
| V04 | 全局 G 仅管理登记和发布身份集合，R 保护单资源状态，Observer 独立 H | 避免旧轮退出等待全局管理锁；要求发布期间身份稳定、受控存储别名 | K-G-05、K-ID-02～03、K-T-03 |
| V05 | 独立静态 Observer 配置；不支持在线变更观察预期 | 保留首次缺失诊断；不污染核心；不设计两端自动协商、在线协调或动态适配 | K-H-01～03 |
| V06 | 资源级非交互 Unlock，程序绑定并核验完整保护身份；同入口处理遗留保护 | 不恢复旧会话，不凭 Port 跳过审核；身份不明继续拒绝；有限主动清理及残留补完须原生验收 | K-P-06 |
| V07 | 新 Boot 一次性 Initialize，按资源开放 gate，不依赖每端口 enable | 唯一持久发布来源；采用独立 runtime_epoch；需核验合法容器冷启动证据与 systemd 依赖 | K-U-05、K-M-01～02 |
| V08 | J07：事务统一期限审核；保留公共 Timer 分派；历史按需清理 | 不新增调度器或事务档案；需验证身份隔离、主动到期、历史授权与删除分离 | K-O-02～04、K-L-03～04、K-H-03、K-T-01～03、K-S-03～04 |

### 12.2 不得由文档假定已经解决的技术风险

| 专题 | 尚待实现或验证的实质问题 |
| --- | --- |
| 断电持久性 | fsync/rename/目录同步在实际持久卷、容器及远端存储中的保证；合法操作中途故障及意外冷启动 |
| 身份 | 合法 Add/Modify/Remove 的 Resource ID 稳定与复用测试；支持范围内的文件身份及冲突审核；跨 Boot 旧保护对象人工核验可行性 |
| 原生边界 | ExecStopPost 内可取得的真实进程/控制组退出证据；FlushPending 与新激活窗口；Native 异常后再次使用 |
| 时间 | 持久 I/O、锁等待与现有 10s/15s/120s/150s/180s 预算兼容性；D-state 不是用户态可绝对约束的等待 |
| Observer | 实际 unit graph 无反向依赖；按静态安排及原 Export 时刻观察首次缺失、观察 I/O 隔离；关闭后仍正常收尾 |
| 迁移及恢复 | 旧配置与旧 Enable、旧保护、容器新实例识别及无安全绕过的回退 |
| 协议 | 正常裁定与 Clear 之间部分失败的原客户端可重试控制错误；历史重放的精确保留边界；Status 原因映射 |
| 触发与清理 | 同一审核入口在业务事件/Scan 下的等价裁定；无请求主动到期、Timer 延迟不授予过期授权；按需清理的保留及预算；非当前历史 150s 授权边界与旧实现回归 |

代码实现须以这些 K 为验收要求，不得仅证明正常路径。若现有环境或时间预算不能满足某项要求，应报告阻碍、保持保守拒绝或回到 C 审核，不直接扩大预算/放松保护。具体 helper、unit 名称、文件 schema、CLI 参数及现有身份字段必要性（boot_id 与 runtime_epoch、publication_id 是否可在证明不丢失合法业务关联的前提下进一步简化）可在实施规划审核；核心身份、权限、提交顺序和状态不变量不得被当作自由实现细节。

### 12.3 v0.3 写入权限核验（继承 v0.2 删选）

| 合法业务 | 登记册 | 持久资源状态 | 本 Boot 相关事实 |
| --- | --- | --- | --- |
| Add | 新建段（第二步） | 初始 No/Clear（第一步） | 建立可信空闲依据，不发布 |
| Modify | **唯一持久写入对象** | **只读** | 不重建发布档案或身份；原静态事实继续有效 |
| Remove | 删除段（第一步） | 安全退役（第二步） | 仅退役允许清理的当前事实 |
| Publish / Unpublish | 只读 | 仅修改 publish | B02 维护实际发布及 Gate |
| Reserve / Acquire / Release | 不依赖当前登记 | Managed Hold 或合法未启动保护解除由 B04 落实；Native 不新增保护 | B03 维护独立归属，必要时交接 B05 |
| Block / Clear / Unlock | 不作为旧轮收尾前置；遗留人工解除按需核验登记关联 | B04 维护保护及有限解除凭据 | 原轮事实/交接，不改写历史裁定 |
| Observer | 不写 | 不写 | 仅观察域自己的配置及观察记录；不写核心 |
| Scan | 不写 | 不直接写 | 仅分派；所属事务/Observer 按自身权限提交 |
| 历史清理 | 不写 | 不写 | 所属业务按需退役符合条件的非当前历史 |
| Status / Diagnostic | 只读 | 只读 | 只读，不推进任何业务 |

Add/Remove 保留不可避免的登记与持久状态创建/退役交接，其余合法静态定义修订不再有跨持久信息域写入耦合。Publish 对登记的可靠性审核不是修改登记定义。未决定的字段简化须有业务契约和必要验收依据，不在此版无证据删除既有身份。

### 12.4 对后续实施与验收范围的约束

- 不为 Definition Digest、非法在线配置适配、外部镜像追踪、防篡改/防回滚、通用事务或通用恢复框架安排实施任务或专项验收。
- 保留合法 Add/Remove 两次提交之间的中断、Modify 单文件失败、资源级持久 I/O、Gate 与原生激活并发、旧轮 Confirm 重放、原轮保护解除与新轮取得、合法冷启动及 Observer 完全缺失等故障验证。
- 对主动违规场景不承诺完整检测。可用少量负向测试证明正式入口拒绝越界请求，及正常读取已发现的缺失、身份不匹配、矛盾或不可信事实不会授予使用权；不把这些测试扩大为要求自动定位和修复非法变更。
- v0.0.9 已取得的原协议、正常/异常退出、幂等、期限及严格只读成果不因删选而减少；新增持久保护与 Native、Observer 解耦仍需独立实机验证。
- J07 专项：受控暂停/延迟 Scan 后，过期 Admit/Export/Confirm 不获授权；恢复 Timer 后无外部请求的预约及退出仍主动到期；业务事件与 Scan 同轮竞争、旧绑定触发与新轮、Observer 故障及缺失均不改变裁定；按需清理不扩大历史重放权限且不提前删证据。暂停只用于测试，不是初版允许停用核心 Timer 的部署模式。
- 不安排未来纯按需到期、独立 Deadline Timer 或通用事务调度器的实施；后续若需替换触发设施，另行审核主动裁定及日志时效。

## 13. 追溯索引与交付说明

### 13.1 A01～A11 技术落点

| 架构问题 | 主要技术约束 |
| --- | --- |
| A01 资源与保护身份 | K-ID-01、K-ID-02、K-ID-04、K-P-01、K-P-06 |
| A02 状态建立与退役 | K-R-01～04、K-G-06、K-P-04 |
| A03 可靠提交 | K-P-01～04、K-T-02 |
| A04 发布事务 | K-U-01～04、K-P-05、K-G-06 |
| A05 并发与互斥 | K-G-05、K-ID-03、K-O-03、K-T-03 |
| A06 L2/L3 交接 | K-P-03、K-O-01～05、K-L-01～04、K-G-06 |
| A07 遗留保护解除 | K-ID-02、K-P-06、K-U-05、K-M-03 |
| A08 Observer | K-H-01～03、K-L-05～06 |
| A09 Initialize/Migration | K-U-05、K-M-01～03 |
| A10 事务触发 / 历史清理 / Status | K-O-02～04、K-L-03～04、K-H-02～03、K-T-01～03、K-S-01～05 |
| A11 原生/时间边界 | K-U-03～04、K-O-04、K-T-01～03 |

### 13.2 C → K 完整追溯表

下表列出每项业务契约的直接技术落点；由各 K 的“依据”引用生成。区间引用按包含端点展开，不要求技术实现与 C 一对一。该索引用于审核覆盖，不代表全部实现已完成。

| 业务契约 | 直接技术落点 |
| --- | --- |
| C-B01-01 | K-ID-01、K-R-01、K-R-02 |
| C-B01-02 | K-ID-01、K-R-01、K-R-03 |
| C-B01-03 | K-ID-01、K-R-04、K-S-04 |
| C-B01-04 | K-G-06、K-R-02、K-R-03、K-R-04、K-P-04、K-M-01 |
| C-B01-05 | K-G-02、K-G-04、K-ID-02、K-R-01 |
| C-B02-01 | K-U-01、K-U-05、K-M-02 |
| C-B02-02 | K-U-01、K-U-02 |
| C-B02-03 | K-P-05、K-U-01、K-U-02、K-U-04 |
| C-B02-04 | K-G-05、K-ID-02、K-U-01、K-U-02、K-T-03 |
| C-B02-05 | K-G-06、K-P-02、K-P-04、K-U-02 |
| C-B02-06 | K-U-05、K-M-01、K-M-02、K-M-03 |
| C-B03-01 | K-P-05、K-O-01、K-O-02 |
| C-B03-02 | K-ID-02、K-P-05、K-U-03、K-O-01、K-O-03 |
| C-B03-03 | K-ID-04、K-U-04、K-O-01、K-O-04 |
| C-B03-04 | K-O-02、K-L-03、K-T-01、K-S-03 |
| C-B03-05 | K-G-05、K-ID-03、K-O-01、K-O-02、K-O-03、K-O-05、K-T-03 |
| C-B03-06 | K-G-04、K-ID-04、K-U-04、K-O-04、K-L-01 |
| C-B04-01 | K-ID-02、K-P-02、K-P-05、K-O-05 |
| C-B04-02 | K-P-01、K-P-02、K-P-04、K-O-02、K-O-05 |
| C-B04-03 | K-P-01、K-P-02、K-P-04、K-O-05 |
| C-B04-04 | K-P-01、K-P-02、K-P-03、K-P-04、K-O-02、K-O-05、K-L-04 |
| C-B04-05 | K-P-03、K-P-06、K-U-04 |
| C-B04-06 | K-ID-01、K-P-01、K-P-03、K-P-06、K-U-05、K-M-01、K-M-03 |
| C-B04-07 | K-G-01、K-G-02、K-ID-01、K-P-01、K-P-02、K-P-04、K-P-06、K-M-02 |
| C-B04-08 | K-ID-02、K-ID-03、K-O-04 |
| C-B05-01 | K-L-01、K-L-02 |
| C-B05-02 | K-O-02、K-L-01、K-L-02 |
| C-B05-03 | K-ID-04、K-O-03、K-L-01 |
| C-B05-04 | K-L-01、K-L-02、K-L-03 |
| C-B05-05 | K-O-05、K-L-02、K-L-03、K-T-01 |
| C-B05-06 | K-O-05、K-L-02、K-L-03、K-L-04 |
| C-B05-07 | K-O-05、K-L-03、K-S-03 |
| C-B05-08 | K-P-03、K-O-05、K-L-01、K-L-03、K-S-04、K-S-05 |
| C-B05-09 | K-L-05、K-H-02 |
| C-B05-10 | K-G-04、K-ID-04、K-O-04、K-L-01、K-L-02、K-S-04 |
| C-B05-11 | K-ID-04、K-O-01、K-O-04、K-L-01、K-L-03、K-S-05 |
| C-B05-12 | K-G-05、K-G-06、K-P-01、K-P-03、K-P-04、K-L-01、K-L-04、K-T-02、K-T-03、K-S-04 |
| C-B05-13 | K-P-03、K-P-06、K-L-01、K-L-03 |
| C-B05-14 | K-L-02、K-L-04、K-T-01、K-T-02、K-S-03 |
| C-B05-15 | K-L-05、K-L-06、K-H-01、K-H-03、K-M-02 |
| C-B06-01 | K-G-01、K-P-05、K-H-02、K-S-01、K-S-02 |
| C-B06-02 | K-L-02、K-S-01、K-S-02、K-S-03 |
| C-B06-03 | K-S-01、K-S-02 |
| C-B06-04 | K-G-03、K-P-06、K-S-02、K-M-03 |
| C-B06-05 | K-P-06、K-U-05、K-M-03 |
| C-B06-06 | K-G-01、K-S-02、K-S-05 |
| C-G-01 | K-G-03 |
| C-G-02 | K-G-01、K-G-02、K-R-01、K-P-01、K-L-01 |
| C-G-03 | K-G-01、K-G-02、K-P-02 |
| C-G-04 | K-G-05、K-ID-03、K-T-03 |
| C-G-05 | K-G-04、K-ID-04、K-U-01 |
| C-G-06 | K-G-02、K-G-03、K-G-06、K-O-05、K-M-03 |
| C-G-07 | K-U-03、K-L-05、K-H-01 |
| C-G-08 | K-G-03、K-ID-04、K-S-01、K-S-02 |
| C-G-09 | K-G-04、K-G-05、K-ID-03、K-H-03、K-T-02、K-S-03、K-M-02 |
| C-G-10 | K-G-03、K-ID-02、K-S-05、K-M-03 |
| C-G-11 | K-ID-01、K-ID-04、K-R-01、K-R-04、K-P-01、K-O-01、K-M-01 |
| C-G-12 | K-ID-01、K-ID-02、K-R-01 |
| C-G-13 | K-G-03、K-R-03、K-P-02、K-P-05、K-U-01、K-O-05、K-S-01 |
| C-G-14 | K-G-06、K-R-02、K-P-05、K-U-01、K-U-05、K-M-01 |
| C-G-15 | K-G-05、K-ID-03、K-R-03、K-R-04、K-U-02、K-O-03、K-H-03、K-T-02、K-T-03 |
| C-G-16 | K-G-03、K-G-06、K-R-02、K-R-03、K-R-04、K-P-03、K-P-04、K-U-02、K-L-04、K-S-04 |
| C-L1-01 | K-U-01、K-U-03、K-L-06 |
| C-L1-02 | K-U-02、K-U-03、K-U-05、K-O-03 |
| C-L1-03 | K-G-04、K-ID-04、K-U-04、K-O-01、K-O-04 |
| C-L1-04 | K-U-02、K-U-03、K-U-04 |
| C-L1-05 | K-ID-02、K-ID-03、K-U-03 |
| C-O-01 | K-L-05、K-L-06、K-H-01 |
| C-O-02 | K-L-02、K-H-02、K-S-05 |
| C-O-03 | K-ID-04、K-H-02、K-H-03 |
| C-O-04 | K-ID-04、K-L-05、K-H-02、K-H-03 |
| C-O-05 | K-H-01、K-H-02、K-T-01、K-S-01 |
| C-O-06 | K-G-05、K-L-06、K-H-03、K-T-02、K-T-03、K-S-03 |
| C-O-07 | K-H-01、K-M-01 |
| C-S-01 | K-O-02、K-L-03、K-T-01、K-S-03 |
| C-S-02 | K-S-03 |
| C-S-03 | K-O-02、K-L-03、K-L-04、K-S-03 |
| C-S-04 | K-R-04、K-P-03、K-L-04、K-S-03、K-S-04 |
| C-S-05 | K-H-02、K-S-03 |
| C-S-06 | K-O-02、K-L-03、K-L-04、K-T-01、K-S-02、K-S-03 |

### 13.3 依据及版本边界

- 已审核的 `DESIGN-DISCIPLINE.md` v0.1（GitHub 提交 `749a05a732addde8a17fceea539abd769c747b59`）、`ARCHITECTURE.md` v0.2 与 `BUSINESS-CONTRACTS.md` v0.2（GitHub 提交 `8ff802cfcffd5f00ca92ad8b2af364c69b7a73c8`）。J01 实际写入顺序及 J07 事务自主生命周期与触发解耦均已获用户认可。本次只修订 K；C-B01-02/C-B01-04 的“关联”仍由不变的 Port + resource_id 满足，合法 Modify 不写持久状态。
- [v0.0.9 冻结提交](https://github.com/SiliCAT/nbd-monitor/tree/5b5c464cfffa2c15b7c5dc2dde66b53b331caa2f) 的服务端 `server/usr/local/libexec/nbd-server`（blob `4794269ea59c4c53210942673529d85d075535e4`）、客户端 `client/usr/local/libexec/nbd-monitor`（blob `8d87f9f6b67f08fe9beda0daab14f8c28f438be1`）及 socket/service/timer、客户端 monitor drop-in；现有 Keepalive 是随后 Issue #2 的成果，不误称冻结 v0.0.9 socket 已含该配置。
- 《NBD v0.0.9 — 最终验收成果与生产恢复》及 T01～T06-A 验收成果：53 项计划记录 PASS（包括故障注入和边界验证，非 53 次正常退出），26 次真实客户端 reboot；未完整验收服务端突然断电及冷启动，不能作为本篇新持久机制已经验证的证据。
- 《统一的标准日志交付接口》、中央日志交付实机验收成果；保留 C1 基础交付边界。
- Issue #1 / #3 及本轮关于 Heartbeat 可选化和 B2 持久状态的设计研究。第五篇 `IMPLEMENTATION-AND-VALIDATION.md` 应把上述 K 转化为分阶段实施、迁移、故障注入及原有回归矩阵；按 §0.1 和 §12.4 限定合法业务的实施范围；V01～V08 的具体实现候选仍需审核，不将已删除机制带入代码。

**当前交付状态：v0.3 技术收敛审核稿；50 项 K 编号保留，继承 v0.2 删选并落实 J07。两篇上位 v0.2 文档已提交 GitHub；本技术稿未提交，不修改产品代码，未实施或实机验收。**

---

**技术约束不增加业务权力，只将已认可的业务权力边界变成程序可验证、可拒绝、可测试的事实。**
