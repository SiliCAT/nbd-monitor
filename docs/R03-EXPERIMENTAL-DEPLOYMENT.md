# R03 — 集中代码候选与实验部署

仅供隔离实验，底本 R02 见 [验收回执](R02-LIVE-VALIDATION-2026-12-06.md)。本轮 I04/I05，VERSION=0.1.0，不升级生产或自动解锁。

## 能力组合

- Native：只装服务端，原生 nbd-client；mode=native。
- Managed Core：服务端 mode=managed；客户端脚本、配置、原生 nbd@ 两个 drop-in；不装 Observer。无观察配置目录的全新部署为明确不安排；若目录存在，对每个 Managed 资源明确配置 yes/no。
- Managed + Observer：在合法静态窗口（未发布、idle、clear）安排服务端观察配置，并在客户端安装可选 nbd-monitor@.service。不要在线改观察预期。Core 和 Observer 无反向依赖。

## 部署

从固定实验 checkout 安装 server/ 文件到目标根路径，使用 root:root，保留可执行位；在干净环境下可以以 root 解包 `tar --no-same-owner --keep-old-files -xpf - -C /`（仅针对审核后的文件列表），或者逐个 install -o root -g root -m 0644/0755。先以 systemctl list-unit-files 和文件路径核验残留，不用 show 查询模板。初始 registry 仅供新实例，不能覆盖任何已有资源登记/持久保护。不要用 tar 覆盖系统通用目录权限；推荐逐文件 install。确认 /var/lib/nbd-server 在持久卷上、/run 是运行期存储，镜像由外部准备。依赖 Bash、GNU coreutils、util-linux、systemd、qemu-utils、nbd-client；无 Python。systemctl daemon-reload；enable --now nbd-initialize.service。仅 Initialize/Publish 管理数据 sockets。Control 早期监听不意味着授权，未初始化请求拒绝；Core Scan 在 Epoch 尚不存在时跳过。公共 timer 拉起独立的短时 observer-scan oneshot（Wants；R05 单向 Core→Observer 顺序，Core 不等待观察服务；无新 timer）。观察故障不修改核心保护；不可中断 I/O 仍有平台限制。

客户端安装 client/usr/local/libexec/nbd-monitor、client/etc/nbd-monitor.conf、原生 nbd@ 两个 drop-in，root:root。Native 不装这些。Core 模式无需 Observer 单元。观察组合额外安装 client/etc/systemd/system/nbd-monitor@.service，daemon-reload；可在原生连接已建立后显式 start nbd-monitor@nbd0.service，或 enable 使以后 nbd@nbd0.service 弱依赖启动。Observer 为 Type=simple，独立启动/停止；无 PartOf/Requires/BindsTo/原生等待排序，原生停止后 worker 由 stopping/closing marker 停止发送心跳，进程保持等待下一轮；可独立 stop/disable。停止观察不是取消服务器观察安排。不要在 R02 Blocked 现场直接覆盖运行中代码或重新使用保护镜像；R04 使用独立干净实验实例，保留旧证据。

## 观察配置及记录

root:root 0700 的 /etc/nbd-observer.d，文件 PORT.conf 为 root:root 0600，schema=1、port、resource_id、observe=yes/no，严格四个键。例如（替换为实际静态资源身份）：

```ini
schema=1
port=10921
resource_id=实际的32位资源ID
observe=yes
```

不存在整个目录且本轮无已建立的观察记录表示未安装/未安排；本轮已建立观察记录后配置目录消失为 unknown；目录存在而资源配置缺失、损坏或身份不匹配为 unknown。明确 no 为 disabled。Native/非活跃轮次为 not_applicable。服务端记录 /run/nbd-observer/PORT.RESOURCE.BOOT.EPOCH.PUBLICATION.SESSION.RUN.state，H 非阻塞，先在 R 下取可信 active 身份快照，再释放 R，才读写观察域；旧轮只能写旧文件。Heartbeat 先发兼容回复，再做独立观察。R05：Observer Scan 在本次 Core Scan 之后启动（After=nbd-scan.service）；Core 仍只 Wants、不等待观察完成，观察 oneshot 使用已有 10s 请求量级的外层运行保护，核心 5s timer 与 10s/30s 心跳参数不变。状态只读，awaiting/healthy/gap/unknown/disabled/not_applicable 不参与核心授权。首次 Gap 自原始 acquired 起算。客户 binding.NATIVE_INVOCATION 保存本轮 invocation/session/run；不等待观察，不覆盖另一轮。观察历史仅在本 Boot 保留，长时间运行的按需安全退役留 Q09，不增加周期清理。

## R02 缺陷与本轮范围

- F01a/b：部署规范修正模板预检及属主；不放松配置检查。
- F02：Scan 条件检查 Runtime Epoch 存在，初始化排序；Control 仍以权威 Epoch 为拒绝边界。
- F03：List 不把仅有合法空锁/空 runs 的目录当作未知资源；含历史或未知事实继续保留。不能读登记册、复杂历史分类等诊断留后续审核。
- F04：已验证同 Session 的 failed 回复可记录有效 Run；不从 rejected 推断 Run；匹配已知 binding，失败仍失败。
- F05/F06：保留系统原生 stop 返回值和发行版 unit；以 final/Journal 为业务证据。
- 补紧同轮 Admission 重试的锁内最新 deadline；Unpublish 持久 No 成功后才退役运行发布；静态 Modify/Remove 前重新同步持久 No。无新增时间窗口或保护解除业务。
- 不实施 Unlock、跨 Boot 恢复、生产迁移/回退。未执行的 R02 期限、冷启动、并发、真实文件系统测试留 R04/R05；Q01～Q12 按计划保持开放。

## 验收边界

R03 确定性测试：R01 旧冒烟与合成 active 观察 fixture（非真实 NBD），测试禁用/未知、从 acquired 首次 Gap、Recovery、旧轮拒绝、H 竞争、观察损坏、已建立安排丢失、核心档案不变；补测持久 No 失败拒绝进入静态窗口、空锁与残留区分、客户端 failed/rejected Run 关联。真实 systemd unit graph、Observer 独立启停、三个组合、实际超时/冷启动、原生读写及完整回归均需 R04。任何未通过检查不得宣称候选已完成。E1 不等于 E2/M1/生产。
