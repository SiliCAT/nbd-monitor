# NBD v0.1.0 — M1 Working Prototype 冻结声明

日期：2026-12-06。状态：**M1 FROZEN / Experimental only；M2 尚未准入。**

冻结对象为经过实测的产品代码 commit [c923c60050e419240ae24e6c3dd7ecede2d3fcac](https://github.com/SiliCAT/nbd-monitor/commit/c923c60050e419240ae24e6c3dd7ecede2d3fcac)，分支 iteration/v0.1.0，VERSION=0.1.0。归档提交只含文档/README，不是另一个实测二进制或代码底本。冻结为可复现 commit 引用，不建立正式 tag/release，不合并 main，不升级生产。原 main 为 79b6c71ee573ab2862dcf9163823e4b27734a5a9、VERSION=0.0.9。M2 开工与正式生产发布另行批准。

## 1. 依据与工程轮次

遵循 [设计纪律](DESIGN-DISCIPLINE.md)、[架构](ARCHITECTURE.md)、[业务契约](BUSINESS-CONTRACTS.md)、[技术约束](TECHNICAL-CONSTRAINTS.md)、[实施与验收计划](IMPLEMENTATION-AND-VALIDATION.md) §3、§9、§11.3。E2 表示代表性实机证据；M1 主干通过不等于所有 K 或 Q 已全面通过。

| 轮次 | 底本与成果 |
|---|---|
| R01 | e666fd7 实施 I01～I03；c883624 最小收敛；04855ee 修正 PID 比较 |
| R02 | 04855ee，T-A～T-D 与 CORE 5/5；[回执](R02-LIVE-VALIDATION-2026-12-06.md) |
| R03 | 1534f9a，I04～I05、Observer 与 R02 缺陷集中修订；[部署说明](R03-EXPERIMENTAL-DEPLOYMENT.md) |
| R04 | 1534f9a，T-A/T-B/CORE/T-C/OBS PASS，T-O 部分，余四项延期；[回执](R04-LIVE-VALIDATION-2026-12-06.md) |
| R05 | c923c60，最小 Scan 收敛与定向实测 7/7；[回执](R05-LIVE-VALIDATION-2026-12-06.md)；[Actions](https://github.com/SiliCAT/nbd-monitor/actions/runs/47676387145) |

按计划完成两次集中代码实施、两次综合实测、一次定向收尾，前置工具修正不另计轮次；不抹去 R04 的部分通过记录。不同底本的证据按受影响路径回归规则复用，不宣称所有 R02/R04 用例在最终 SHA 上原样重跑。R05 只改 Scan 时序及非阻塞锁错误分类等四个产品文件，回归受影响业务和安全底线，未重新实施 Native/静态资源业务。初始阶段的设计文档继续生效，本声明不修改契约。

## 2. 架构雏形验收

| 层级 | 成立的代表性行为 |
|---|---|
| L1 Native Infrastructure | 发行版 systemd、原生 nbd-client、QEMU Socket Activation、真实设备与正常退出事实 |
| L2 Resource Management | 定义/持久/运行期分离；Add/Modify/Remove、Publication/Gate、独占归属、持久保护、Runtime Epoch |
| L3 Managed Core | 真实 Admission/Held、Acquire、Close/Confirm、正常 Clear Receipt/handoff；异常及期限拒绝；不依赖 Observer |
| L3-O Optional Observer | 明确观察预期，Heartbeat/Gap/Recovery，独立 H 锁、记录与按 Invocation binding；不拥有裁定权 |
| B06 / 公共设施 | 只读状态、结构化日志、同一公共 Scan timer；事务自审期限与补充主动 Scan |

Bash + 既有 GNU Coreutils/util-linux/systemd/qemu-utils/nbd-client，未引回 Python helper、独立数据库或自建调度器。原生正常释放路径信任受控 systemd/前台 exec 边界；不能把代表性正常退出当作所有并发/队列/异常释放证明。

| 部署组合 | 实机证据 |
|---|---|
| Native（无客户端 Core/Observer） | R02 两轮原生连接；R04 ext4 写读、卸载与重连 |
| Managed Core（无 Observer） | R02、R04 正常完整轮；R05 新 Epoch 下显式 observe=no，真实读写及正常退出 |
| Managed Core + Observer | R04 初次 Gap、启动/停止；R05 原轮近七小时后 Recovery、正常退出，新轮 H 锁隔离/恢复/正常退出 |

## 3. M01～M10 累积出口矩阵

| M | 证据/结论（主干 E2） | 未完成或进一步限制 |
|---|---|---|
| M01 | R02/R04 Add/Modify/Remove、静态拒绝、镜像冲突、端口复用新 ID；R01/R03 同步失败确定性检查 | 部分提交、合法残留处置 Q01/Q02 |
| M02 | R02/R04 Publish/Unpublish、Initialize；R05 新 Epoch 恢复合法发布且遗留 Blocked 不开放 | 活跃 Held 中断、宿主重启、断电及部分发布 Q02/Q06 |
| M03 | R02/R04 Native 实际数据、文件系统卸载、两轮正常 Release 与重用 | 原生异常、复杂队列 Q03/Q12 |
| M04 | R02/R04 镜像冲突/占用拒绝；R05 并发 Admission 一准一拒，隔离资源可独立到期 | 全部别名及双数据连接/排队竞争 Q03/Q04 |
| M05 | R02/R04 无 Observer 真实正常、双端身份、Clear Receipt/done；R05 重启后正常轮 | 交接各阶段错误注入 Q05 |
| M06 | R02/R05 QEMU SIGKILL；R05 120s Ready/Closing 超时、迟到 Confirm 被拒、F04 身份一致 | 完整控制通信丢失及旧协议矩阵 Q05/Q10 |
| M07 | R05 真 30s/120s、停 Scan 后事务拒绝、恢复后主动到期；R04 旧 Confirm 重放保持新 Held | 历史清理、有限重放窗口、延迟规模及所有触发排列 Q09 |
| M08 | R04/R05 首次 Gap/Recovery、停止观察仍活跃、近七小时中断恢复、持续 H 锁不阻塞 Core；未安排不虚报的代表性与确定性证据 | 全故障矩阵、静态预期/旧 binding 边界 Q08 |
| M09 | R04 Status/Report 只读及历史重放；R05 过期 Status 不裁定；结构化日志与双端原生事实 | 全线协议兼容、中央交付、分类、完整只读矩阵 Q10 |
| M10 | R02/R04 两次隔离干净部署；三种组合真实运行、R05 保全档案更新与受控重启 | 可重复正式安装、生产迁移和回退 Q11 |

结论：M01～M10 的代表性主干样本满足隔离 M1 出口，尚未取得 E3。未发现本次已经验收的开放路径出现安全越权；不构成无缺陷或全状态空间安全证明。特别是 M07 的完整历史清理、M08 全观察故障、M09 全协议兼容仍待专项，不以主干 PASS 覆盖未测项。

## 4. R02/R04 缺陷收口

| 条目 | 处理及状态 |
|---|---|
| F01a/b | 预检模板查询与 tar 属主：实验工具问题，R04 干净部署通过；正式安装/回退工具仍 Q11 |
| F02 | Scan 无 Epoch 时跳过，初始化排序；R04/R05 正常初始化；异常初始化排列仍 Q06 |
| F03 | 空锁目录与真实残留区分，R03 确定性及 R04 实机通过；复杂残留 Q01 |
| F04 | 客户端合法 failed 保存 Run，R05 T-D 实机通过，关闭本缺陷 |
| F05 | systemctl stop rc=0 与业务 failed 并存为既定机制，R05 重证，不修改 |
| F06 | 发行版 .device 排序警告仍出现，未见影响本次生命周期；P2/Q10 |
| R04-H | 原持锁窗口不足，测试不完整；R05 握手持锁证明隔离，关闭测试缺口 |
| R04-Scan | 单向顺序与冲突 rc 区分，R05 实机及确定性验证；时延分布、负载与长期日志 Q09 |

R05 额外观察：10932 原轮 NBD 存续 6h59m44s，其中观察者停止近七小时；不是连续 I/O 压测。H 隔离样本预约裁定延迟 0.23s（R04 样本 22.04s），不是统计改善幅度或 SLA。受控容器重启九个权威文件一致、三份 Blocked 保留，不等于断电持久性。

## 5. 冻结使用纪律及剩余工作

- 冻结代码仅用于隔离实验；复现实验固定完整 SHA，不能默认使用未来分支 HEAD。部署见 R03 文档及 R05 回执。
- 原生产 v0.0.9 不变；新旧运行档案不可混用。任何实际生产迁移、回退、正式 tag/release 或 main 合并必须先通过 M2 适用项并另行批准。
- Unlock 仍明确拒绝，不能删除保护、重启、重登记、回滚快照绕过。保留 R02 10922 和 R05 10935/10936/10937 故障资源、镜像与日志；所有旧运行期证据以重启前日志为准。
- Q01～Q12 全部仍开放，按 [M2 准入台账](M2-QUALIFICATION-BACKLOG.md) 逐项处理；不将历史 v0.0.9 的 53 个 PASS 继承为新版证据。真实断电、完整恢复、迁移回退、目标客户端及 E3 不属于 M1 通过声明。
- 发现 P0 必须停止受影响路径；不得以冻结为理由忽视新证据或安全缺陷。

**Exit decision: M1 freeze at c923c60050e419240ae24e6c3dd7ecede2d3fcac.** R01～R05 阶段完成，不默认追加 R06。M2 未开始实施，准入工作须按适用范围单独批准。
