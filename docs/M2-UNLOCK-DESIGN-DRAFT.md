# Q07 · 极简 Unlock — R11 实施设计 v0.4

状态：R11 实施及代表性实机验收通过；2026-12-07 R12 用户确认方案 A，冻结该产品底本。依据 [R09](R09-LIVE-VALIDATION-2026-12-06.md)、[R10](R10-LIVE-VALIDATION-2026-12-06.md)、C-B04-05/06、K-P-06、D07–D16。主动 Restart/transition 研究保留在 [v0.3 冻结版本](https://github.com/SiliCAT/nbd-monitor/blob/298ad5f7760ad2346891d83299ddad43128c98b9/docs/M2-UNLOCK-DESIGN-DRAFT.md)，不实施。现有 transition 存在即拒绝。

## 1. 不变业务原则

    sudo nbd-server unlock PORT

资源级非交互，管理员明确执行即授权执行时当前保护；管理员须事先停止旧客户端、卸载上层文件系统、禁止重连/其他写入，核对真实镜像及必要完整性。程序不能证明外部事实；不盲目自动重试，不把旧审核用于新保护。G→R 连续持锁，不启停原生 unit、不改变 Publication、Gate 或持久 publish、不恢复旧 Session、不改写失败为正常。解除后只有原有取得条件均成立才自然可用；遗留未发布仍未发布，显式 Publish 或合法 Unpublish 属 B02。真正新环境 Initialize 按原规则。

## 2. 合法对象及否决条件

同 Boot+Epoch：只接受可信 Blocked、当前 failed L3、匹配完整 Run/Publication/Resource/保护/归属。原生已确认 idle 或保守 occupied 均须审核原 PID/start 不再实际存活、Service inactive/failed、MainPID/ControlPID/Job、原生 cgroup 空或已消失；监听 listening、无 Job、Accept=no/FlushPending=yes、实际等待队列空，无冲突 TCP 状态。不能将瞬时空队列当作永久隔离，禁止旧客户端重连仍是外部条件。原 Run 必须有完整已记录退出事实；不伪造 released=yes。未知或仍存在实际占用、冲突、活动/预约 Held、同 Epoch 不完整 Held、无可信 Run 的 Blocked、未知 transition、损坏/不匹配身份，拒绝。仅对同一人工部分提交有限补完，不干扰正常 Confirm。Native 归属异常但 protection=clear 不归本业务。

遗留 Held/Blocked（旧 Boot 或 Epoch）：匹配持久身份与当前 managed 定义，当前可信初始化、owner idle 且无 publication/current/旧运行记录、服务/监听关闭。旧 dev:ino 同 Boot 作为保守匹配，跨 Boot 不假定永久身份；管理员核对实际对象，程序审核路径、当前身份及别名冲突。绝不复活旧 L3，Run 未知记 -。

## 3. 可靠解除顺序

复用现有持久 Clear + receipt 同次原子替换、文件和目录同步、L3 handoff。原 Run raw released/no 等事实不改；原 L3 保持 result=failed/reason/ended/原生字段，人工释放只转 phase=released，handoff 在可靠 Clear 后才 done。保守 occupied 仅在独立人工原生审核后 owner_idle；若已有部分 owner_idle 而原 Run 未确认自动释放，必须匹配先前人工凭据。所有步骤在连续 G→R 内完成。

最小独立人工审核凭据是本轮实现决策：在现有 persistent/resources 下受控 unlock 子目录保存每份原保护身份绑定的只读历史记录，可靠写入在 owner/L3/Clear 之前。沿用既有 record_read/record_lines/durable_replace，保留原 protection/reason/对象、原身份、当前审核环境、实际 UID、审核时间及原 Run 的释放事实；明确区分人工授权与外部事实程序证明。该记录不是第二份 Protection 权威，不用于授权新轮，不引入持久资源 schema 新字段、通用事务或独立日志服务。不自动删除或覆盖已有审核记录；精确匹配重试才复用。此处是为了避免 legacy Clear 清除唯一原 reason 与审查凭据，仅 Journal 不足。可靠 receipt 仍是解除事实；审查记录本身不代表解除完成。历史保留成本/退役另行研究。

失败：审核/记录写失败不改保护；owner/L3 部分提交仍 Blocked；Clear 可见但 sync 失败时同 Epoch handoff pending 拒绝新取得，合法匹配重试重新同步再完成。遗留无 Publication，可靠 Clear 未确认不得宣称成功；B02 Publish 须完成自身持久替换屏障才开 Gate，静态操作亦按既有同步规则。遗留匹配 receipt 可在当前审核 Epoch 补同步，保持无发布。冷启动只用实际可信持久事实，不恢复旧事务。不存在主动 Socket 操作或中间 transition。已经完成的命令不自动再次处置其他保护；CLI 新命令由管理员重新审核。

## 4. 验收

U01 活跃/预约/身份/记录/权限/旧参数拒绝；U02 native Job、PID、cgroup/队列、外部边界；U03 同 Epoch 已自动释放的 Blocked；U04 SIGKILL 保守 occupied 独立人工释放，原 Run 不变；U05 遗留 Held/Blocked 无旧档案、保持未发布；U06 真实跨 Boot/存储依赖待 L3；U07 审核凭据/owner/L3/Clear file/dir/handoff 部分提交；U08 同一 receipt 重试与新 Held 拒绝；U09 原发布不变及新环境合法 Publish；U10 failed 历史不改、日志不重新 final。先 E1 后新样本 E2。现有历史8份保护未经另行授权不解除；11085 使旧共享守卫不可直接通过，后续须核验具体遗留身份，不把任意 Held 当空闲。

R11 不关闭 Q07，不直接生产部署；原 Q03 独立客户端、Q02 断电、Q09 I/O、Q10 网络与中央日志、Q11/Q12 继续延期。

## 5. R11 实施回执

产品候选 b72dc699430b870bc46cbc18933e64ab2e6c4360，两个原有服务端业务脚本；客户端、unit、期限、资源 schema 不变。CI 47744796633/job146384025407 全部通过，旧16 + 新16 = 32个 E1 夹具 PASS。实际 `ss`/systemd/cgroup 审核及四项正负实机用例待验证。`ss -H -ant` 只允许原合法零队列监听和 TIME-WAIT；包括 SYN/FIN 等其他 TCP 状态保守拒绝，不以进程消失证明外部安全。人工日志在 CLI stderr（systemd 或调用者收集）；尚未完成中央日志交付专项，不能声称已送达中央。不得自动删除 audit。新安装 pin 与实机准入见 [R11](R11-UNLOCK-QUALIFICATION.md)。

## 6. R12 最终裁定

[R11 E2 回执](R11-LIVE-VALIDATION-2026-12-07.md) 4/4 PASS。方案 A：同 Epoch 保持原发布；遗留未发布资源 Unlock 后仍未发布，管理员独立执行 Publish。不自动恢复发布、不把两个业务合并为事务。原生 Socket Restart/transition 继续封存。审核档案长期保留策略及剩余准入见 R12 文档；不自动删除。