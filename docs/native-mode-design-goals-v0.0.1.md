# Native 模式：分支设计目标 v0.0.1

- 日期：2026-11-30
- 分支：`iteration/native-mode`
- 冻结基线：v0.0.9，commit `5b5c464cfffa2c15b7c5dc2dde66b53b331caa2f`
- 状态：设计目标，未实施、未验收。本文约束本分支，不改变现有生产基线。

## 1. 目标

将完整连接保护从 NBD 资源发布的必备条件转为显式可选的增强能力。新增 Native（原生模式），允许标准 NBD 客户端（如 Windows WNBD、Dracut NBD RootFS、原生 Linux nbd-client）直接连接指定资源，无须客户端 NBD-Monitor、admit、heartbeat、close 或 confirm。服务端仍负责资源发布、独立 Run 的生命周期记录及基础可观测性。

Protected（保护模式）保持 v0.0.9 语义和默认行为。Native 是独立服务端 Run 生命周期，不是缺少客户端证据的 Protected Session；禁止在保护失败时自动降级。

## 2. 分支的首要工程约束

- 采用入口分流和独立 Native 业务函数，禁止在 Protected 状态机各阶段逐项放宽安全条件。
- 目标是保持现有 Protected 的 export_run、finish_run、expire、observe_heartbeat 等核心函数的业务语义和实现不变；request、scan、unlock 等入口仅允许为模式隔离增加必要边界。若发现必须修改核心逻辑，应先形成专项设计说明并审核，而非顺手重构。
- 保持 Protected 客户端程序、控制协议、固定 17 字段状态档案格式、历史重放、时间契约、异常 Blocked 与人工解除规则不变；现有 systemd 单元原则上不修改。
- 保持既有配置默认 Protected，不要求生产配置迁移。现有 53 项计划验收是回归基线，不等于新分支已经通过验收。
- 任何模式共享物理资源约束、资源级锁、镜像独占与进程身份核验；不得通过模式切换或独立状态目录绕过 Protected 的封锁。

## 3. 最小功能范围

1. 资源级显式启用 Native；缺省 Protected；非法或重复模式配置拒绝。
2. 复用既有 systemd socket activation、FlushPending=yes、qemu-nbd --format=qcow2 --shared=1、命名导出及非 persistent 机制。
3. 以服务端 systemd INVOCATION_ID 建立独立 Run；记录启动、PID/进程启动身份、退出、释放事实；不制造虚拟客户端 Session。
4. 在 QEMU 退出后形成服务端可证实的终态；不等待客户端 Close Exchange 或 120s closing 窗口。
5. 复用 Journal 和中央日志交付；为 Native 日志明确标识模式与证据范围；兼容既有实时监控架构。
6. Protected 控制请求、扫描、历史重放及 unlock 不得误读、修改或裁定 Native 状态；同时不得损害现有 Protected 资源。

候选配置语法（尚未冻结）：

```ini
[10950]
image = /srv/images.nbd/windows-data.qcow2
export = WINDOWS
mode = native
```

不引入全局配置赋值（冻结版解析器不支持）。保留跨端口镜像 inode 独占检查，明确全局配置校验已有的共同故障域；首版不重构配置解析器。

## 4. 实现方向与安全边界

- 在 export / finish 等业务入口明确分流，独立 Native 状态存储与日志函数；共享底层资源锁、原子文件保存、进程身份检查等原语。具体函数名、字段布局及路径待实施设计确定。
- 候选档案结构：/run/nbd-server/port-PORT/lock（共享）、native.current、native/RUN.state（Native 独立档案）；Protected 原档案不迁移。应明确 Native 历史保留/清理策略，避免无界增长。
- 本轮模式在启动时确定并与 Run 绑定；finish 必须按实际启动身份及模式处理，不能仅依据可变化的配置。启动、finish、控制请求及扫描之间的竞态须在资源锁下处理。
- 第一版不支持在线模式切换。切换需要停止对应监听入口、确认旧 Run 终结且进程释放、核验待处理连接与旧档案，确保没有未决预约、closing/ready 或 Blocked 等保护状态。Protected Blocked 不得借修改配置解除。配置删除、错误、切换与服务退出重叠时的行为需明确并验收；不得以默默丢失旧事实作为成功。
- Native 对 QEMU 异常退出后是否允许再次连接尚待决策。候选方向是仅记录异常而不引入 Protected 式业务 Blocked，但必须确认旧进程释放、维持镜像独占；不主动抢占仍存活的 QEMU。释放无法确认时不得覆盖原实例。不得自动 unlock、重置或 detach 客户端。
- 数据 TCP 到来、导出 Run 启动、协议协商完成及真实 I/O 是不同事实，不得混用计数。Native 不承诺静默失联可检测或自动恢复。

## 5. 观测与裁定

现有监控以 Run 为单位，区分实时状态和历史裁定。Native 至少应能记录 export_start、QEMU 退出事实及 final（事件细节待冻结），并以明确的 mode=native 区分；既有 Protected 日志可按原语义解析，不要求修改格式。

可观测目标：导出/结束轮次、QEMU 状态及退出码、已确认的服务端错误、进程释放、活跃 Run 数量及持续时间、当前 TCP 连接数、存储剩余空间。连接数和活跃 Run 数须各自定义；资源配置与运行证据不一致时保留未知。

- QEMU success/exited/0 且 released=yes 仅证明服务端相应退出及释放事实，不证明客户端正常 detach、文件系统卸载或双端正常退出。
- 服务端明确异常可以统计为已知异常；没有充分证据的客户端退出性质保持未知，不计作确认正常，也不伪造为不可识别异常。
- 区分已确认异常但无法分类、退出性质证据不足、缺失最终档案三类情况。
- Protected 正常率的既有统计语义不变；Native 不能冲淡 Protected 异常率。监控应可按 mode 分组，不要求修改日志传输协议或引入新的监控依赖。

## 6. 本分支明确不做

Observed 模式、Session Adoption/现存连接认领、Dracut 专用插件、Windows 监护插件、DISC/FLUSH trace 深度观测、TCP 静默失联主动处置、自动重连管理、新的快照维护策略、动态在线模式迁移、完整监控系统重构。

上述方向可另立专题，不作为 Native 基本能力的阻塞条件。Windows 与 NBD RootFS 是兼容目标，不表示对应客户端已实机验收。

## 7. 验收目标（计划）

| 编号 | 验收目标 |
|---|---|
| N01 | 旧配置缺省 Protected；合法 Native 配置、非法/重复 mode、跨模式镜像重复引用的校验 |
| N02 | Native 无控制通道参与，原生客户端真实连接、读写、正常 detach、连续重新连接 |
| N03 | Native 独立 Run/进程身份、启动/退出事实与日志对应；QEMU 失败、异常终止、释放未知时不伪造正常 |
| N04 | Native 不受 Protected 的预约、heartbeat、close timeout 或 replay 状态机误处理；控制请求隔离 |
| N05 | Protected 与 Native 并行运行，独占约束和故障域边界正确；迟到 finish/请求不能跨轮次修改状态 |
| N06 | 静态模式切换安全；运行中修改模式及尝试绕过 Blocked 被安全处理；实际 Run 模式不被配置变更覆盖 |
| N07 | 原 v0.0.9 Protected 专项回归，以原 53 项计划验收为基线，保留证据、说明覆盖与未覆盖项 |
| N08 | Native 与 Protected 中央日志及基础实时观测分类正确，未知不冒充正常，历史保留有界 |

先使用隔离测试资源，不对正式资源注入故障。Windows/Dracut 实机兼容另行测试，未完成不得宣称已经支持相应完整生命周期。新增代码、状态格式及策略先审核，再进入实施与验收。验收通过前不合并 main、不发布生产版、不修改现有部署。

## 8. 交付判据

新增 Native 原生连接与基础生命周期可观测能力，且 Protected 核心保护业务无退化；修改范围有明确差异清单，证据可追溯。新增功能不得以削弱已有保护为代价。
