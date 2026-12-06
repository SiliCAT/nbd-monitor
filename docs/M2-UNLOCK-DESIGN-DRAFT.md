# Q07 · Unlock 与遗留保护解除 — R08 专项设计草案 v0.1

状态：**待审核；未实施。** 2026-12-06。产品底本 c923c60。依据 [业务契约 C-B04-05/06、C-B05-13](BUSINESS-CONTRACTS.md)、[技术约束 K-P-03/04/06、K-U-04/05、K-O-04、K-S-04](TECHNICAL-CONSTRAINTS.md)。本草案不替代上述约束；有歧义的政策明确列为实施前审核项，不把候选方案视为已批准产品行为。

## 1. 职责边界

Unlock 是管理员对明确保护对象的人工审核和解除，不是自动修复、不推翻 failed、不伪造正常释放、不恢复旧 Session、不重新启动客户端，也不提供通用 Force/Reset/Recover。Observer 心跳、客户端 final、进程不存在、镜像路径一致、新 Epoch idle、旧 deadline 经过，任何单项都不构成授权。正常 Confirm 的有限同轮补完仍由原业务负责；不能用 Unlock 代替正常退出。

冻结实现 release_run 始终拒绝 unlock_deferred_r01。R02/R05/R07 的现有样本继续保留；本文提交不打开 Unlock。

## 2. 三类审核对象

| 类型 | 持久保护及运行事实 | 建议范围 |
|---|---|---|
| U1 同 Boot + 同 Epoch | Blocked，当前 L3 failed，Run/归属/发布身份可核验 | 同轮人工解除；保留原 failed/reason 与原生结果 |
| U2 同 Boot + 不同 Epoch | 遗留 Held/Blocked；旧运行档案可消失 | legacy；不复活 L3 或伪造 Run |
| U3 不同 Boot | 遗留 Held/Blocked；内核 PID/dev:ino 等可能变化 | legacy；管理员独立核对真实存储对象与所有潜在写入者 |

同 Epoch 的部分提交 Held（未形成可信 current、正常交接未完成等）不默认纳入 U1；由 Q01/Q05/Q07 评估合法有限恢复路径，不能把缺失权威档案直接解锁。Native 归属异常而 protection=clear 是 B03/Q03 原生恢复专题，不是 Managed Unlock 的隐式副作用。

## 3. 管理员明确审核与候选 CLI

保留 unlock PORT SESSION 业务域。建议非交互、可审核的命令（尚未实现）：

    nbd-server unlock PORT SESSION \
      --resource RESOURCE_ID --boot PROTECT_BOOT --epoch PROTECT_EPOCH \
      --publication PROTECT_PUBLICATION --evidence REVIEW_FILE [--legacy]

位置参数仍是旧入口；无审核信息的两参数调用拒绝并提示所缺条件。所有确认身份来自可信保护记录，而非任意最新 Session。--legacy 必须与 Boot/Epoch 不同的实际情况一致；同 Epoch 不允许该选项绕过运行期核验。

REVIEW_FILE 候选为 root 管理的 0600 常规文件（非 symlink），严格字段解析、不执行或 source；记录完整保护身份、原保护类别及原因、镜像路径与旧 dev:ino、操作 UID（实际 root UID 与人工操作者标签区分）、审核时间、客户端卸载/设备及上层事实、外部写入排除、存储对象复核、数据完整性必要检查及证据引用。不得仅凭一个 yes 或任意文本自动授权。工具只能验证可机读部分和明确人工确认的存在，不能替管理员证明跨宿主或外部客户端事实。管理员负责持续维持隔离；不要求使用统一文件系统修复工具，不在未确认镜像独占时执行修复。

审核记录建议可靠保存在受控本地审计位置，按完整身份引用，不做历史数据库、不形成第二份当前保护权威。具体目录、最小格式、是否每次独立文件、操作者身份来源在实施审核中确认；审计与持久 receipt 均必须保全，日志只辅助，不能替代两者。审核过期、原对象改变或审核条件不再成立时拒绝；重试必须重新核验同一目标及当前安全条件。

## 4. 原生退出与静态入口

G→R：核对登记、持久状态、Resource/Boot/Epoch/Publication/Session 和原镜像。当前 Epoch 内要求有效的原轮 Session、Run、发布及 ownership，允许已证明 idle 或匹配的保守 occupied；后者必须有新的独立人工释放证据。实际 service quiet（含 MainPID、ControlPID、Job）、原 Invocation/PID/start、cgroup、可能持有镜像的进程/队列及外部写入均需审核。不能仅以失败 unit 或 PID 消失推定 released。

在仍受保护的情况下关闭匹配 Gate；若原 socket 仍存在，确认没有活跃或待处理导出、控制好外部访问后，在 G 仍持有时释放 R 调用 systemd stop socket，重新取得 R 并核验身份、无激活与队列、socket down、service quiet。不能自动 stop/kill 活跃 QEMU，也不能通过等待杀进程使 Unlock 成立。任何不明确的 transition 或身份冲突先拒绝。若无 runtime publication，确认其确实不开放及当前合法无占用，不补造旧 publication。所有外部业务在审核期间保持停止。

U2/U3 不读不存在的旧 /run 作为必要前提；但必须从合法当前 Initialize 与完整可信持久档案起步，核验当前登记和实际对象。旧 dev:ino 对跨 Boot 只是辅助，不能凭相等或不同证明底层文件身份。真实对象/依赖无法确定、登记遗失、保护损坏、重名或存储替换不明时拒绝普通 Unlock。

## 5. 候选事务顺序（需实现审查）

1. 在 G→R 内重新核对显式确认及合法状态，建立可靠人工审核记录；保持原 Held/Blocked。
2. 如需要先关 Gate、撤销实际 socket；外部隔离及原生事实复核完成。此阶段仍保留原保护。
3. 同 Epoch：保存独立人工释放依据，L3 允许转为 released/failed，原 result=failed、reason、ended、qemu_result/code/status 与原 Run 事实不被改写为 normal。原 Run 的 released=no 若原生 Finish 未确认，不伪造原始自动释放事实；人工释放是单独依据。旧占用只有在 B03 明确合法人工释放之后才转 idle。Legacy：不创建旧 L3，保持新 Epoch 合法 idle。
4. 退役旧 runtime publication、确保当前 owner 的 publication=-、数据 socket down、无 pending job；保持原持久 publish=Yes。若中断，保留保护，允许相同审核的有限补完；不得通过删除 transition 或任意写 idle 继续。
5. 在同一次可靠持久替换中 Clear + receipt_kind=manual 或 legacy_unlock，保留完整原轮 receipt 身份；已知且经核验 Run 才写 receipt_run，legacy 未知为 -。必须先有可靠审核记录；不借用 normal receipt。
6. 同 Epoch 完成 L3 handoff=done 或经审核等价标记；在可靠 Clear 及完成依据成立前，拒绝新授权。Legacy 不创建旧 L3。最终结果：Clear/Idle，实际关闭，原 publish 保留；返回成功前复核，记录一次人工解除事件而非再次 final normal/failed。
7. 重复 Unlock 仅在匹配同一已批准解除、可靠 receipt、必要 L3/审计及当前静态边界均成立时有限补完或报告已完成；新轮或新的保护存在时拒绝，不允许旧审核处置新身份。对 Clear 可见但同步不确定的重试重新确认文件与目录屏障，不回滚到旧值。

需要实现阶段验证：现行 load_authority、owner_matches_session、available_current、load_state、publish_locked 和 unpublish_locked 的组合能否容纳上述部分顺序；不得先删除唯一的身份依据再依赖它。候选采用已有 gate、保护、L3 handoff 和最小解除凭据，不新增通用恢复状态机。若确实需要新持久字段或版本迁移，必须先审核技术方案。清理历史时不得误删人工释放证据、失败记录或尚未完成 handoff；持久审计和必要原始记录保留政策另行确认。

## 6. 特别需要审核的政策：Unlock 后再次冷启动

现行 Initialize 会为可信 publish=yes + clear 重建发布；Unlock 契约同时要求保留原 publish、解除时不自动 Publish、实际发布另经正式 Publish。

这存在必须显式决定的边界：如果 Unlock 成功后尚未执行显式 Publish 就再次重启，是否允许正常 Initialize 根据原 Yes+Clear 自动开放？

- A：只禁止 Unlock 事务本身启动 socket；后续合法冷启动沿用既有 Yes+Clear 自动恢复。实现最小，但不能承诺跨重启继续关闭。
- B：直到管理员再次显式 Publish（或 Unpublish 改为 No）都保持关闭，跨重启亦成立。需要审核最小持久阻断表示及可靠清除/迁移语义；不能仅凭 receipt_kind 永久阻断，因为正常 Publish 后仍应保留解除凭据。

建议采用 B 的保守语义；这是一项待批准的具体政策，不是现有冻结实现，也不能通过偷偷把 publish 改 No 来解决。必须在编写 Unlock 产品代码前决定。另须确认 U1 的保守 occupied 在缺乏实际主机/cgroup/外部存储核验能力时是否只提供拒绝路径，不能自动猜测。

## 7. 有限验收矩阵

| ID | 内容 | 计划环境 |
|---|---|---|
| U01 | 错误 SID/Resource/Boot/Epoch/Publication、旧审核、非 root、无明确证据、未知记录均拒绝；原持久 hash 不变 | E1 + 新 L1 样本 |
| U02 | 活跃、reserved、queue/job、未确认释放、另一个写入者，均拒绝；不停止活跃业务 | E1/E2，独立样本 |
| U03 | 同 Epoch close_timeout、已正常原生 Release；人工审核后 Clear，failed 保留，Gate closed | 新 L1 样本 |
| U04 | 同 Epoch QEMU 异常、保守 occupied；只有独立合法释放事实后才可解除，原 Run 不伪造 | 新 L1 样本，宿主事实不足则延期 |
| U05 | 跨 Epoch Blocked 与 Held；旧 /run 不存在不复活，身份/持久/实际资源正确 | L1，先独立样本；历史样本另行批准 |
| U06 | 跨真实 Boot / 底层存储异常 | L3 后续 |
| U07 | 人工记录写入、关门/归属、Clear 文件/目录、handoff 各阶段中断，失败拒绝新使用，同轮有限补完 | E1 先行，E2/E3 按平台 |
| U08 | 旧 Unlock 与新 Held/Run、旧 receipt、重复命令、重放失配，不能触碰新轮 | E1/E2 |
| U09 | 成功后实际关闭，显式 Publish/Unpublish，再正常连接；成功后未 Publish 就重启的政策验证 | L1 + 后续存储验收 |
| U10 | 真实失败历史、人工释放日志、中央日志及既有正常/失败统计不变 | Q09/Q10 回归 |

先在独立新镜像上验证全部可执行正负路径，再决定是否使用历史故障样本。现有 ct:nbd-test-r04 的 10935/36/37、11052/53 已经历 Epoch 切换，可用于 U05，不是 U03/U04 同 Epoch 样本；R02 10922 底本不同，保留不动。任何历史样本解除必须经单独批准，更新测试守卫中的固定哈希前先归档原事实，不以测试工具自动修改历史。

## 8. R08 裁定

完成初步设计审查、指出需决策的持久关闭政策与人工审核格式；不提交 Unlock 产品实现，不关闭 Q07，不修改产品状态机、不改变 schema。后续须批准具体政策、前置及持久顺序，制定 E1/E2 方案之后方可实施。
