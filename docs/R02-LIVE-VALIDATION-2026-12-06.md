# NBD v0.1.0 — R02 综合实机验收成果

- 日期：2026-12-06（EST，UTC−05:00）
- 工程轮次：R02；任务组 I01～I03，兼及 B06 最小只读视图
- 分支：`iteration/v0.1.0`
- 实测底本：[04855ee2d85ef1b285f5e097c9c17f52fd17691d](https://github.com/SiliCAT/nbd-monitor/commit/04855ee2d85ef1b285f5e097c9c17f52fd17691d)，VERSION=0.1.0
- 前置确定性检查：[R01 Actions 47628513093](https://github.com/SiliCAT/nbd-monitor/actions/runs/47628513093)
- 依据：[实施与验收计划 v0.2](IMPLEMENTATION-AND-VALIDATION.md)、[R01 实验部署](R01-EXPERIMENTAL-DEPLOYMENT.md)
- 结论：**R02 结束，代表性主体实机路径通过，准许进入 R03；M1 尚未达到完整出口，不准入生产。**

## 1. 证据来源与本轮边界

操作者提供的原始实机终端记录共 882 行，主日志为 `R02-resume-20261206-034732.khh5XqqY.log`；前置记录为 `R02-20261206-034029.vbkucJAf.log`、`R02-20261206-034300.lMxKHPBc.log` 及 Initialize 故障现场。以下 L 行号指操作者提交的 882 行记录，不是本文件的行号。本文件保留可审核的关键日志与身份摘录；不将重复 Journal、操作员工作目录等无关信息完整上传。原始日志由操作者保留。本轮没有修改产品时间保护参数，也没有使用生产镜像。

R01 先由 e666fd7 实现框架，c883624 删除 Python helper、Socket FD 属性深查与自行遍历 cgroup，改用 Bash/GNU Coreutils 文件同步并收敛正常释放证据。04855ee 在 R02 前纠正 ControlPID 的字面量比较笔误（应比较当前 Finish 的 PID），不改变架构或协议。以上最终版本实际部署并核对服务端 10 个文件内容与 checkout 一致。

本轮采用单次综合测试；只排除前置部署工具缺陷，不因主线通过而补记未执行测试。测试镜像是 128 MiB 稀疏 QCOW2；实际业务读写为 4 KiB 原始块设备写入及回读，不包含文件系统格式化、挂载、卸载或重启场景。E2 仅表示代表性实机证据，不是全面 E3。

## 2. 环境与部署实测

| 项目 | 实际环境 |
|---|---|
| 服务端 | ct:nbd-test，Debian 13.8 trixie，x86_64，Incus 容器 |
| 客户端 | Sandbox00（190），从母版重建，内核 6.12.117+deb13-amd64 |
| 管理方式 | 从单一 Sandbox01 工作终端执行 Incus 与 SSH；客户端管理地址 172.16.16.190 |
| 数据/控制网络 | 服务端 172.19.19.37，客户端 net1 172.19.19.190 |
| 服务端底层工具 | Bash、GNU sync、flock、qemu-nbd、qemu-img、systemctl；无项目 Python helper |
| 客户端底层 | 原生 /usr/sbin/nbd-client，发行版 nbd@.service；/dev/nbd0 起始为 0B |
| 镜像卷 | /srv/images.nbd，ext4，/dev/sda1 上独立 Incus 存储卷；148G 总量、128G 可用（创建前） |
| 持久状态 | /var/lib/nbd-server/resources，容器 Btrfs 根文件系统，/dev/loop0 |
| 运行状态 | /run/nbd-server，Runtime Epoch 独立于持久记录 |
| 本轮镜像 | /srv/images.nbd/R02.hplI7aSD/{native,managed,fault}.qcow2；无覆盖已有文件 |
| 端口 | 10920 Native；10921 Managed；10922 独立 Managed 异常实验；11120 Control |
| 客户端备份 | /etc/nbdtab.R02.lq01HYRT；Core 安装在 T-B 之后，不安装/启动 Observer |

部署时间线：

| 环节 | 结果 |
|---|---|
| 03:40:29 第一次预检 | 实验脚本误用 systemctl show 查询模板，提前停止；未安装、未创建镜像 |
| 03:43:00 修正预检后执行 | 三个镜像创建成功，服务端安装；03:43:21 Initialize 失败，日志 config_unreadable |
| 03:47:32 续测 | 检查源文件 UID 1000033、GID 1000033；全部 10 个服务端文件内容与底本一致；修正 root:root，保留原镜像和运行锁 |
| 03:48:48 | Initialize 成功，active (exited)，退出码 0；Control 监听 11120，Scan timer 等待 |
| 03:49～03:52:02 | T-A、T-B、CORE、T-C、T-D 顺序完成 |
| 结束 | 单次综合业务全部 PASS；保留失败资源及所有证据 |

Initialize 失败的直接原因是实验部署 tar 保留源属主，登记册严格拒绝非 root 文件。续测没有删除保护档案或重建 Epoch；失败时尚未建立持久目录与 Epoch，仅有 registry.lock。修正属主后同一项目代码初始化通过。初次失败期间 Control socket 已监听、Scan 每轮报 runtime_not_initialized，须在 R03 审核初始化依赖关系。实际成功日志见 L98–137。

## 3. 综合结果

| 测试 | 本轮样本判定 | 证据 |
|---|---|---|
| T-A | PASS | L138–165：资源登记/发布/撤销/退役及拒绝 |
| T-B | PASS | L163–344：Native 两轮真实连接、正常释放、数据校验 |
| CORE | PASS | L345–393：独立 Core 部署及原生 drop-in |
| T-C | PASS | L394–615：无 Observer 的正常 Managed 轮次 |
| T-D | PASS | L616–786、L856–881：QEMU 异常退出、持久阻断与拒绝 |

主线结果 5/5（包含部署检查 CORE），并非全部 M 项或 Q 专项通过。真实数据连接四轮：Native 两轮正常，Managed 一轮正常、一轮故意异常。不是五轮正常退出。

### 3.1 T-A — 静态资源管理

```text
event=add
event=modify
event=publish ... mode=native
publish=yes protection=clear ownership=idle gate=open status=available
not_static
image_conflict
event=unpublish
publish=no protection=clear ownership=idle ... reason=not_published
event=remove
```

- 已发布资源禁止 Modify，重复登记同一镜像被拒绝；撤销发布后允许 Remove。
- 10920 首次 Resource ID 为 8039ed05120f4c52b0844af1e72f5ff4；退役后重新 Add 为 09c561b4d588456b87008bc1589c3a73，符合端口与资源身份分离。
- 退役或被拒绝 Add 后 List 仍列出 10920/10922 Unknown（L148–149），需审核裸锁、历史与未知残留的区分。不得通过隐藏真实异常解决显示问题。

### 3.2 T-B — Native

两次使用原生 nbd@nbd0.service，没有项目客户端 Core 或 Observer。设备显示 128M，占用期间 protection=clear、ownership=occupied；在用 Unpublish 被拒绝 resource_in_use；两次 detach 后归属 idle，可再次连接，最后 Unpublish 成功。

| 原生 Run / Invocation | PID | 原生结果 | released |
|---|---:|---|---|
| 555faefa0c0340a0b3970700a79e3eae | 1488 | success / exited / 0 | yes |
| 08834bf3dba2467e9dd8b830881a560e | 1628 | success / exited / 0 | yes |

两轮共用 Resource ID 09c561b4d588456b87008bc1589c3a73、Publication a469861e74b847ce88c8c7e3b1497984，均 session=-。第一次实际写入与回读 SHA256 相同：

```text
bf1ef570d4f9cad0492a388fe7a1e3265ee808f7f4451981192186a5c41b49ec
```

服务端 03:50:04/03:50:21 启动，03:50:14/03:50:26 分别记录 native_finish success/exited/0 released=yes 并由 systemd 正常停用。最终 MainPID=0、ControlPID=0、inactive/dead，客户端 nbd0=0B。（L174–194、L197–300、L319–339）

正常原生路径证实精简后的 Socket Activation 和 systemd 原生身份/退出核验在当前环境可运行；不证明复杂队列竞争或异常释放的充分性。没有第二客户端同时占用的实机样本。

### 3.3 CORE — 客户端最小部署

nbd-monitor 0.1.0；原生 service 保留发行版定义，安装 monitor.conf（ExecStartPre admit、ExecStartPost observe-start、ExecStopPost finalize）与 timeout.conf（30s/180s）。未安装/启动独立 nbd-monitor@.service；不以心跳作为 Core 成立前提。（L345–393）

### 3.4 T-C — Managed Core，无 Observer

资源身份链：

| 字段 | 实际值 |
|---|---|
| Resource ID | 30559706eba0496da5658aa847c664e4 |
| Boot | 3b2f90877de54e2397568ba59505efb0 |
| Runtime Epoch | d024c794dc314101ac4763dd0815ae94 |
| Publication | 65dfb3ea953145dc98accf3bbabfa0cc |
| Session | 0dd2644f1e55496a911c8d2b7123853d |
| Server Run | e80d5aad8c9d4197814b79003b92bd2e |
| Client Invocation | 7dc9d7147f65424daa3a2f0fb9fb5e8b |

03:51:03 admission，03:51:04 导出启动；真实连接状态 held/occupied/active，写入和回读 SHA256 一致：

```text
04cbdc36b4b03667768a0a00f6bbec0cc30093cb1d8c87d0b4b8b95fa0515e7f
```

03:51:13 服务端 native_finish success/exited/0 released=yes；客户端 native_stop success/exited/0 disconnected；03:51:14 客户端记录 exit normal。随后 03:51:24 数据 socket 已撤销。

持久状态（摘录）：

```ini
publish=no
protection=clear
receipt_kind=normal
receipt_boot=3b2f90877de54e2397568ba59505efb0
receipt_epoch=d024c794dc314101ac4763dd0815ae94
receipt_publication=65dfb3ea953145dc98accf3bbabfa0cc
receipt_session=0dd2644f1e55496a911c8d2b7123853d
receipt_run=e80d5aad8c9d4197814b79003b92bd2e
```

Session 位置式档案解读为 phase=finished、result=normal、released=yes、handoff=done；Run 档案为 result=success/code=exited/status=0/released=yes；客户端 final 解读为 result=normal/native=success/device=disconnected，Session 和 Server Run 与服务端一致。（L405–485、L487–551、L602–610）

结论：无 Observer 的 Managed 主干真实贯通；正常 Clear 与 receipt、handoff 和双方结果匹配。这里只证明正常提交路径与最终可见证据，不等于断电持久性或全部 Clear 交接故障排列已验收。

### 3.5 T-D — Managed 异常，持久保护

独立 10922，Resource ID dd4e565ff0b546698e78ede6371e16d2，Publication 1b9df0d951b54ce495efae159c08e519，Session 0f88a97e17d548a9964449d609d6d962，Run ad146aab978741248a8e218963a4e224，Client Invocation 05f38d64404b4539a28967f43ba9f7b5。

| 时间 | 证据 |
|---|---|
| 03:51:46–47 | Admission 成功，连接 128M，held/occupied |
| 03:51:54 | 专用 qemu-nbd MainPID 2505 被 SIGKILL；systemd Result=signal，ExecMainStatus=9 |
| 同秒 | native_finish signal/killed/KILL released=no；业务 final failed/server_exit_unconfirmed |
| 随后 | 新 Admission 返回 rejected/unavailable；Unpublish 返回 resource_in_use |
| 03:52:01–02 | 客户端原生 ExecStop=0、device=disconnected；finalize=1，业务 failed/server_exit_unconfirmed |

持久保护关键证据：

```ini
publish=yes
protection=blocked
protect_publication=1b9df0d951b54ce495efae159c08e519
protect_session=0f88a97e17d548a9964449d609d6d962
protect_image=/srv/images.nbd/R02.hplI7aSD/fault.qcow2
protect_dev=2049
protect_ino=263798
protect_reason=server_exit_unconfirmed
receipt_kind=-
```

Session：blocked / failed / handoff=pending；原生 Run：signal/killed/KILL/released=no；ownership=occupied；服务端 systemd failed、MainPID=0、ControlPID=0。客户端 final：failed / server_exit_unconfirmed / native=success / device=disconnected / run=-。（L629–786、L856–866）

原生 detach 成功没有覆盖服务端失败；保留 Blocked 与归属符合 R01 仅确认正常释放的策略。Gate 仍为 open、publish=yes 是现场真实状态，并不等于可授权：当前保护和归属禁止新 Admission。本次负向证据是实际控制请求拒绝与 Unpublish 拒绝，不宣称又进行了新的原生数据连接尝试。系统 stop 命令返回 0 不代表 normal，须读取同轮 final 和 Journal。

## 4. M 项证据评级及缺口

按实施计划 §3、§9 的证据等级和 M 项要求区分本次样本与完整项。E2 表示已经取得的代表性主干证据，仍有列出的缺口；未执行的子项不标 PASS。

| M | 已获证据 | 当前等级/结论 | 未验收部分 |
|---|---|---|---|
| M01 | Add/Modify/Remove、镜像冲突、端口复用新 ID | E2 主干 | 静态权威档案前后完整比对、部分提交 |
| M02 | Initialize、Publish/Unpublish | E2 正常路径 | 冷启动发布恢复、遗留保护阻止开放、部分发布 |
| M03 | 两轮 Native、原始块读写、正常释放/重用 | E2 主干 | 文件系统挂载/卸载、完整异常释放 |
| M04 | 镜像重复登记拒绝、占用时撤销拒绝、新 Admission 拒绝 | 部分 E2 | 实际第二占用/并发、原连接不受影响的专项证明 |
| M05 | 无 Observer Managed 正常、数据 hash、双端 normal、receipt/done | E2 主干 | 更完整时序与故障交接 |
| M06 | 真实 QEMU SIGKILL、Blocked、拒绝、客户端失败 | E2 代表性异常 | Close/Confirm 缺失/超时、旧轮迟到、交接失败矩阵 |
| M07 | R01 确定性到期/Scan 冒烟；本轮 timer 活动 | E1；实机 DEFERRED | 30s 预约、120s Closing、停/恢复 Scan 与到期拒绝、旧轮重放、按需清理 |
| M08 | 未实施 Observer | E0/DEFERRED | 正常心跳、Gap/Recovery、观察独立故障、未安排不虚报 |
| M09 | show/list 实机状态和日志，R01 只读确定性测试 | 部分 E2 | 实机只读前后权威档案比对、status/report 兼容及日志完整性 |
| M10 | 干净服务端、Native 与 Managed Core 两种组合 | 部分 E2 | 可重复部署、第三种 Managed+Observer、初始化依赖 |

实际执行的 5 项均 PASS；R02 原计划中未执行的冷启动、期限、文件系统、重放和互斥边界明确 DEFERRED。未发现本次已执行路径的开放安全越权证据；不能由此推断未测试路径不存在问题。

## 5. R03 待处理事项

| ID | 事实 / 判断 | 分级 | R03 最小处理方向 |
|---|---|---|---|
| F01a | 初次脚本误查询 systemd 模板运行属性 | P1，实验工具，已排除 | 最小安装/预检使用已安装单元列表 |
| F01b | tar 保留源 UID/GID，Initialize 拒绝配置 | P1，部署工具，已排除 | 可靠 root 属主、权限及部署校验，不弱化读取约束 |
| F02 | Initialize 失败时 Scan 周期报 runtime_not_initialized；Control 已监听 | P1 | 审核 unit 依赖及启动失败边界，避免无意义扫描，保持未初始化不授权 |
| F03 | Remove 与拒绝 Add 后 List 裸锁项 Unknown | P1 | 正常退役/空锁与未知权威残留区分；真实未知仍拒绝 |
| F04 | T-D 客户端 final run=-，服务端已有 Run，Session 与原因一致 | P1 待审 | 在 I04/I05 审核失败回复身份及可信 Run 记录；无证据不得填充或把失败改 normal |
| F05 | systemctl stop rc=0，ExecStopPost=1，unit failed | P2 观察 | 明确以本轮 final/Journal 为裁定，已有契约不要求改 systemd 返回值 |
| F06 | 发行版 nbd@.service 的 Before=dev-nbd0.device ignored | P2 观察 | 原生 unit 时序警告；本轮连接正常，不据此修改发行版定义 |

本轮不要求为了 F04～F06 扩大业务。异常 retained ownership 不是本轮故障；Unlock 仍 deferred，Q07 后续按批准范围研究。R03 集中实施 I04/I05，并继续审核安全边界；R04 重测修改影响与 M01～M10 缺失的主干证据，R05 仅在必要时定向补充。

## 6. Q 专项及生产准入

全部 Q01～Q12 保持开放，以原计划为准。具体证据及剩余范围：

| Q | 本轮可复用证据 / 尚待 |
|---|---|
| Q01 | 合法登记/退役主干；部分提交及残留处置未测 |
| Q02 | Bash sync 正常路径实机；同步失败仅 R01 确定性；断电及底层持久性 E0 |
| Q03 | 正常 Acquire/Release；并发、队列、异常后重用未测 |
| Q04 | 镜像冲突、端口新身份；别名及资源故障隔离矩阵未测 |
| Q05 | normal receipt/done/双端一致；部分提交与精确重放未测 |
| Q06 | 新环境 Initialize；真实冷启动恢复/异常遗留未测 |
| Q07 | Blocked 保留；不宣称合法 Unlock 已实现 |
| Q08 | 无 Observer Core 主干；Observer 独立故障未测 |
| Q09 | 定时器存在；真实期限、触发、竞争、清理未测 |
| Q10 | 正常与代表性异常日志；v0.0.9 全量回归、C1、适用 keepalive 专项待测 |
| Q11 | 干净实验部署；生产迁移/回退未测 |
| Q12 | Debian Linux Native 代表性证据；其他目标原生客户端未验收 |

## 7. 最终现场与退出决定

| Port | Mode | Publish | Protection | Ownership |
|---|---|---|---|---|
| 10920 | native | no | clear | idle |
| 10921 | managed | no | clear | idle |
| 10922 | managed | yes | blocked | occupied |

最终 nbd0=0B，客户端 unit 留有异常终态；原始 nbdtab 备份及三个实验镜像保留。10922 保留原持久保护、运行档案及镜像，不删除、不重置、不重登记、不通过重启/回滚绕过保护；未具备合法恢复能力时继续隔离。未触碰生产实例。

**Exit decision: proceed to R03 correction / I04–I05.** R02 代表性主体实机验收通过并收口；本文件冻结本轮证据与精确实验 commit，不冻结 M1，不建立正式 release/tag，不合并 main。按既定计划 R04 完成三个组合及剩余 M 项，必要时 R05 定向复验；M2 生产准入另行审核。

