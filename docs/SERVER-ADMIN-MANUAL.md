# NBD v0.1.0 — 服务端管理员手册

- 手册版本：v1.1（2026-12-07）
- 产品版本：v0.1.0 / M2 · R12 · P1 成果冻结
- 适用代码：[b72dc699430b870bc46cbc18933e64ab2e6c4360](https://github.com/SiliCAT/nbd-monitor/commit/b72dc699430b870bc46cbc18933e64ab2e6c4360)
- 配套：[客户端用户手册](CLIENT-USER-MANUAL.md) · [R12 产品冻结](R12-FREEZE-AND-QUALIFICATION.md) · [P1 收口](P1-B-RETEST-AND-P1-CLOSE-2026-12-07.md) · [M2 准入台账](M2-QUALIFICATION-BACKLOG.md)

**适用范围：隔离实验。** M1 三种交付组合已取得代表性实机证据，当前冻结产品完成 R11 Unlock 及 P1-A/P1-B 定向验收（E1/E2）；M2 最终资格仍 OPEN，未取得 E3 或生产准入。P2 的独立客户端、网络、持久 I/O/真实断电、物理 Boot、ARM64 及中央日志等转为长期专项研究；P3 的干净安装、迁移与回退仍待审核。本手册说明已实现的操作规范，不是 v0.0.9/M1 升级或灾难恢复 SOP。示例地址、端口、路径必须按实际批准的新实验资源替换；不得在历史保护样本（含 R02 10922、R04/R05 10935–37、R10/R11 保留的 11041、11052、11053、11078、11085）上擅自操作。安装示例按冻结源码审核，未作为本轮新的实机部署执行。

## 1. 管理员需要理解的产品

本产品用 QEMU NBD 将已有 QCOW2 文件作为网络块设备交付给客户端，并在原生连接之外提供资源管理和可选的生命周期保护。它不是共享文件服务器：一个可写资源应由一个客户端独占，客户端自己管理镜像内部的文件系统、挂载和应用。服务端不格式化、不挂载镜像内部文件系统。

| 角色 | 职责 |
|---|---|
| 管理员 | 准备外部镜像和网络、安装服务端、登记资源、控制发布、安排观察、检查保护和退出证据 |
| 客户端用户 | 配置设备映射、发起连接、使用块设备、卸载并安全停止、核对最终结果 |
| NBD 服务 | 管理资源身份、发布、独占、保护、协议和记录，不替管理员判断外部数据是否已修复 |

### 1.1 三种交付组合

| 组合 | 服务端 mode | 客户端 | 管理员何时选择 |
|---|---|---|---|
| Native | native | 原生 nbd-client，无项目 Core | 仅需标准 NBD 导出，接受原生释放边界 |
| Managed Core | managed | nbd-client + Core drop-in | 需要双端退出事实交接与持久保护 |
| Managed + Observer | managed | Core + 可选 Observer | 同上，并需要运行期心跳与 Gap/Recovery |

Observer 不是另一种 mode，而是 Managed 资源的独立观察安排。停止 Observer 不会停止 NBD，也不会自动解除保护。Native 不执行 Managed Admission/Confirm，不能宣称拥有 Managed 持久退出保护。一个服务端可以同时登记 Native 和 Managed 的不同镜像；客户端全局 Core drop-in 的适用限制见用户手册。

### 1.2 一项资源的四个层次

| 层次 | 含义 |
|---|---|
| Definition | 登记端口、镜像、导出名、mode、Resource ID |
| Publication | 是否计划对外发布，以及当前发布快照和 Gate |
| Ownership | 当前是否空闲、被预约或被实际导出占用 |
| Protection | 持久安全状态：Clear、Held、Blocked |

端口不是资源永久身份。Add 产生 Resource ID；Modify 保持原身份；删除后重新登记会产生新身份。一次 Publish 产生 Publication ID；一次 Managed Admission 产生 Session ID；原生服务 Invocation 对应 Server Run。容器重启后新 Runtime Epoch 与旧运行期事实分离。

一般生命周期：

    Add → No/Clear/Idle → Publish → Yes/Clear/Idle
      → Native Acquire/Release，或 Managed Admission/Acquire/Close/Confirm
      → 正常 Clear/Idle → Unpublish → No/Clear/Idle
      → Modify 或 Remove

异常 Managed 轮次可能进入 Blocked；即使设备已经断开、原生服务已经退出，仍不得继续发布或使用。Native 异常时可能保留 occupied，不能凭 protection=clear 推断可重用。

## 2. 部署前准备

建议使用全新的 Debian trixie / systemd 实验容器或主机，已验证的代表性服务端为 Debian 13.8 Incus 容器，客户端为 Debian 内核 NBD。非 systemd、其他发行版、Windows 以及 NBD Boot 不在本手册已验收范围。

- 服务端依赖 Bash、GNU coreutils、util-linux、systemd、qemu-utils、iproute2（Unlock 只读原生审核使用 ss）；不需要 Python 或独立数据库，也不需要服务端加载内核 NBD 设备。
- /srv/images.nbd 为示例镜像卷，必须由管理员预先准备，确认挂载真实存在，避免写到未挂载的根目录。
- /etc/nbd-server.conf 与 /var/lib/nbd-server/resources 是权威信息，必须处于可持久写入的存储；/run/nbd-server 与 /run/nbd-observer 必须为运行期存储。容器重新生成不等于普通容器重启。
- 所有目标系统命令以 root 或 sudo 执行。源码目录可以由普通用户拥有，安装后的项目文件必须为 root:root。
- 网络须在受控环境限制 TCP 11120 及实际数据端口的访问来源。两种 socket 默认监听 0.0.0.0；控制协议未认证、未加密，client_id 只是标签，export 名不是密码。Admission 不认证真实客户端，也不把数据连接加密绑定到 Session。禁止将其当作不可信多租户隔离或公开互联网服务。

示例预检：

    sudo apt-get install --no-install-recommends qemu-utils
    command -v bash sync flock qemu-img qemu-nbd systemctl ss
    findmnt -T /srv/images.nbd
    findmnt -T /var/lib
    findmnt -T /etc
    findmnt -T /run
    df -h /srv/images.nbd /var/lib
    sudo ss -lnt
    systemctl list-unit-files 'nbd-*' --no-pager

确认旧版脚本、unit、配置、保护状态不存在；不要使用 systemctl show 查询未实例化模板。不要删除发现的旧文件来使预检通过。若是旧部署或残留现场，停止安装并转 Q11 审核。

## 3. 安装与首次启动

### 3.1 取得固定底本

在可信工作区获取仓库并 checkout 冻结 commit。不要以未来分支 HEAD 代替实测底本。

    git clone https://github.com/SiliCAT/nbd-monitor.git
    cd nbd-monitor
    git checkout --detach b72dc699430b870bc46cbc18933e64ab2e6c4360
    git rev-parse HEAD
    cat VERSION

产品版本字符串仍为 0.1.0，与旧 M1 相同；以精确 Commit 和已安装文件内容（必要时 SHA256）区分底本，不以版本字符串单独判断部署一致性。下列安装清单适用于固定底本的全新实例，不是升级脚本。

下面是全新服务端的逐文件安装示例。在目标主机上的上述 checkout 根目录运行。也可以从管理工作站将审核后的文件复制到目标主机的临时 staging 目录，再按相同清单 install。不要将整个 server/ 目录直接覆盖系统根目录。

    sudo bash -euo pipefail <<'INSTALL'
    files=(
      etc/nbd-server.conf
      etc/systemd/system/nbd-initialize.service
      etc/systemd/system/nbd-control.socket
      etc/systemd/system/nbd-control@.service
      etc/systemd/system/nbd-export@.socket
      etc/systemd/system/nbd-export@.service
      etc/systemd/system/nbd-scan.service
      etc/systemd/system/nbd-scan.timer
      etc/systemd/system/nbd-observer-scan.service
      usr/local/libexec/nbd-server
      usr/local/libexec/nbd-resource.sh
      usr/local/libexec/nbd-observer.sh
    )
    # 仅适用于全新实例；所有目标先检查，再安装。
    for d in /var/lib/nbd-server /run/nbd-server /run/nbd-observer /etc/nbd-observer.d; do
        if [[ -e $d || -L $d ]]; then echo "STOP: $d exists" >&2; exit 1; fi
    done
    for f in "${files[@]}"; do
        [[ -f server/$f && ! -L server/$f ]]
        if [[ -e /$f || -L /$f ]]; then echo "STOP: /$f exists" >&2; exit 1; fi
    done
    for f in "${files[@]}"; do
        mode=0644
        case $f in
          usr/local/libexec/nbd-server) mode=0755 ;;
          etc/nbd-server.conf) mode=0600 ;;
        esac
        install -D -o root -g root -m "$mode" -- "server/$f" "/$f"
        cmp -- "server/$f" "/$f"
    done
    INSTALL

注意：sudo 默认继承当前工作目录，须确认当前目录确实为审核后的 checkout；源代码的身份/内容由操作者先核实。上述检查不是自动迁移器，若安装部分失败，保留现场、审核后处理，不盲目重跑。管理脚本没有 PATH 全局入口，以下统一使用绝对路径。

### 3.2 初始化与检查

    sudo systemctl daemon-reload
    sudo systemctl enable --now nbd-initialize.service
    sudo /usr/local/libexec/nbd-server --version
    sudo systemctl status nbd-initialize.service nbd-control.socket nbd-scan.timer --no-pager
    sudo /usr/local/libexec/nbd-server list
    sudo ss -lntp

预期 nbd-server 0.1.0；Initialize active (exited)；Control socket 11120 listening；Scan timer active(waiting)；全新空登记册 list 没有资源行。只 enable Initialize；Control/Scan 由其 Wants 启动。Control 可早于 Initialize 完成开始监听，不代表可以授权。不要独立 enable/start 数据 socket；它由 Publish/Initialize 管理，且模板没有 Install 段。

首次初始化生成 /var/lib/nbd-server/resources、/run/nbd-server/boot 和 registry.lock。权威状态目录要求 root UID 0、0700，私有状态文件 0600 且非符号链接。若 Initialize 失败，先查日志，不要手工制作 boot 或 resources 文件。initialize 子命令依赖 systemd Invocation，不是普通 shell 重建命令。

## 4. 管理命令速查

以下章节用 N 作为当前 shell 的函数（不是安装后的命令或服务）：

    N() { sudo /usr/local/libexec/nbd-server "$@"; }
    N --help

| 命令 | 功能 | 前置条件 |
|---|---|---|
| N add PORT --image PATH --export NAME --mode native或managed | 新建登记及初始 No/Clear | 端口未占用、无权威残留、镜像存在且不冲突 |
| N modify PORT [--image PATH] [--export NAME] [--mode MODE] | 修改一个或多个定义字段 | 合法静态窗口 |
| N remove PORT | 退役登记及相应持久状态 | 合法静态窗口；不删除镜像 |
| N publish PORT | 建立运行发布并开放 | Clear、Idle、事实完整、无未结束轮次 |
| N unpublish PORT | 安全撤销发布 | Clear、Idle、无未结束轮次 |
| N unlock PORT | 人工解除 Managed 持久保护 | 当前保护经管理员独立审核，满足 §10.3 的身份与原生边界；不是强制断开或自动发布 |
| N list | 列出登记与需审核的残留 | Initialize 已建立 Epoch |
| N show PORT | 单资源状态 | 同上 |
| N check PORT | 与 show 同一只读入口 | 同上；不是 fsck 或修复 |
| N --version / --help | 版本与语法 | 无需管理锁 |

PORT 为 1–65535 的十进制正整数且不能为 11120，不使用前导零。NAME 为 1–128 个英文字母、数字、下划线、点或连字符（区分大小写）。PATH 为绝对路径，建议简洁无空格、无链接、固定存储卷上的常规文件；实现检查常规文件及 dev/inode 冲突，不等于检查整个 QCOW2 依赖链或数据完整性。服务端固定 --format=qcow2 --shared=1。所有资源必须在外部遵守独占，不使用可能共享底层写入的镜像链，不在线替换文件、重命名或通过 qemu-img 修改镜像。

request、export、finish、initialize、scan、observer-scan 为内部 systemd 入口或专项调试入口，不作为日常用户接口。Unlock 为正式管理员入口，root 执行、非交互、只接受一个 PORT，不启停 Socket。R11 已取得代表性 E1/E2；旧 M1 底本拒绝 Unlock。完整适用矩阵仍 OPEN，详见 §10.3。

## 5. 从零交付一项 Native 资源

以下示例端口 11030，镜像由管理员准备。如使用已有镜像，跳过创建步骤；先确认它没有其他使用者、没有持久保护、且是适合该资源的 QCOW2。不要创建同名覆盖。

    # 创建独立实验目录；每次产生新路径，不覆盖现有镜像。
    IMG_DIR=$(sudo mktemp -d /srv/images.nbd/manual.XXXXXXXX)
    sudo qemu-img create -f qcow2 "$IMG_DIR/native.qcow2" 128M
    sudo qemu-img info "$IMG_DIR/native.qcow2"

    N add 11030 --image "$IMG_DIR/native.qcow2" --export LABNATIVE --mode native
    N show 11030
    sudo cat /etc/nbd-server.conf

预期 publish=no protection=clear ownership=idle status=unavailable reason=not_published。Add 不启动数据 socket。

    N publish 11030
    N show 11030
    sudo systemctl status nbd-export@11030.socket --no-pager

预期 publish=yes protection=clear ownership=idle gate=open status=available。没有连接时数据服务可能 inactive；这是正常的 socket activation。将服务端数据 IP、11030、LABNATIVE、native 告知用户，让其按用户手册操作。控制端口不用于 Native 数据流。

连接建立后，管理员用 N show 11030 核对 occupied，protection 仍为 clear；用户必须先卸载所有使用该设备的文件系统再停止原生 service。完成正常释放后 idle、available；可继续交付下一轮。不要在连接期间停止服务器 socket 或 qemu-nbd。

## 6. 交付 Managed 资源与可选观察

### 6.1 Core（不需要 Observer）

    # 继续使用上节新建的独立实验目录
    sudo qemu-img create -f qcow2 "$IMG_DIR/managed.qcow2" 128M
    N add 11031 --image "$IMG_DIR/managed.qcow2" --export LABCORE --mode managed
    N show 11031

若整个 /etc/nbd-observer.d 不存在且本轮无已建立观察记录，表示不安排 Observer；如果管理员已使用该目录，必须为每个 Managed 资源显式安排 yes/no。目录存在而文件缺失不是可靠的 disabled。可按下节方法先创建 11031.conf，observe=no，然后 Publish。

    N publish 11031
    N show 11031

告知用户：mode=managed、IP、数据端口 11031、export=LABCORE、control=11120、Observer 未安排。用户必须安装 Core。Admission 在持久 Held 提交后才允许原生 Acquire；实际连接后 protection=held ownership=occupied phase=active。正常结束必须双端原生事实齐全、Confirm 有效、Clear receipt 已可靠提交、handoff=done。管理员看到 Clear/Idle 才可继续考虑复用或撤销发布。

### 6.2 Core + Observer

    sudo qemu-img create -f qcow2 "$IMG_DIR/observed.qcow2" 128M
    N add 11032 --image "$IMG_DIR/observed.qcow2" --export LABOBS --mode managed
    N show 11032

必须在未发布、Clear、Idle、无活动轮次的合法静态窗口安排观察。观察文件不是 nbd-server add/modify 的字段；管理员按实际 Resource ID 配置。以下为全新观察安排的示例：

若 11031 已经 Publish，请先在用户正常结束后执行以下命令，并确认静态窗口。首次创建观察目录会改变其他未配置 Managed 资源的默认观察状态，因此在创建目录之前，必须确认本服务端所有 Managed 资源均已进入合法静态窗口，并为其逐一准备明确的 yes/no 安排。下例假设只有 11031 与 11032 两个 Managed 资源。

    N unpublish 11031
    N show 11031
    N show 11032

确认上述检查通过且没有其他活动 Managed 资源后，再创建观察目录（若已存在，先核验其属主与权限，不盲目修改）：

    sudo install -d -o root -g root -m 0700 /etc/nbd-observer.d

以下函数仅新建文件，若文件已存在则停止，由管理员在合法静态窗口审核修改。

    arrange_observer() {
        local port=$1 observe=$2 view rid
        [[ $observe == yes || $observe == no ]] || return 1
        view=$(N show "$port") || return 1
        [[ " $view " == *" publish=no protection=clear ownership=idle "* ]] || return 1
        rid=$(sed -n 's/.*resource_id=\([a-f0-9]\{32\}\) .*/\1/p' <<< "$view")
        [[ $rid =~ ^[a-f0-9]{32}$ ]] || return 1
        printf 'schema=1\nport=%s\nresource_id=%s\nobserve=%s\n' "$port" "$rid" "$observe" |
            sudo bash -c 'umask 077; set -o noclobber; cat > "/etc/nbd-observer.d/$1.conf"' bash "$port"
    }
    arrange_observer 11031 no &&
        arrange_observer 11032 yes &&
        N publish 11031 &&
        N publish 11032

该示例的 view 检查是必要条件而非完整静态授权证明；先确认真实 socket 已关闭、service 静止、无 transition 或残留，管理操作期间协调禁止其他操作者改动。配置文件严格四个键，0600、root:root、非 symlink。端口重新登记后 Resource ID 变化，旧配置不能自动沿用。Remove 不替管理员自动处理独立观察配置，需合法静态审核后更新或退役旧观察安排。用户安装并启动 Observer 后，可以在 N show 11032 中看到 awaiting/healthy/gap 等。

## 7. 如何解读状态

    N list
    N show 11031
    N check 11031

典型状态：

| 场景 | publish | protection | ownership | phase / status |
|---|---|---|---|---|
| 已登记未发布 | no | clear | idle | - / unavailable |
| 已发布待连接 | yes | clear | idle | - 或已完成 / available |
| Managed 预约 | yes | held | reserved | reserved / unavailable |
| Managed 使用中 | yes | held | occupied | active / unavailable |
| Native 使用中 | yes | clear | occupied | - / unavailable |
| Managed 已物理释放、待 Confirm | yes | held | idle | closing 或 ready / unavailable |
| Managed 正常完成 | yes | clear | idle | finished / available（若其他事实合法） |
| Managed 异常 | yes | blocked | occupied 或 idle | blocked 或旧 Epoch 无 phase / unavailable |
| 遗留 Managed 保护 | yes | held 或 blocked | idle | - / unavailable，实际发布未建立 |
| 同 Epoch 人工解除完成 | yes | clear | idle | released / available（原发布仍合法且其他事实完整） |
| 遗留人工解除完成 | yes | clear | idle | - / unavailable（仍无实际发布） |

- publish 是持久发布意图，不等于当前 socket 已开放。重启后 Blocked 可以仍是 yes，实际 gate=unknown、数据 socket 未启动。
- protection=clear 不等于 available。必须结合 Ownership、Gate、Publication、service、socket、镜像身份。
- status=available 仅为读取时刻的判断，不是预约承诺。unavailable 不一定是错误（正常使用中也是 unavailable）。
- phase 属于当前保存的 Managed Session，可能是已完成历史；Native 没有 Managed Session。reason 是只读状态原因，不是所有故障的完整诊断。
- show/check/list 不调用 expire，不清保护，不生成业务结果；已经超过 deadline 但尚未裁定时可能仍显示 reserved/ready。list 顺序无保证，且可能展示未登记的权威残留（unknown）。不要把 Unknown 视为可删除。
- mode 字段来自当前发布或归属快照，未发布 Modify 后可能仍显示旧归属 mode；定义以登记册为准，下一次 Publish 绑定新 mode。
- 命令退出码 0 说明查询执行成功，不代表资源可用；应解析 status/reason 并结合实际 unit。

### 7.1 Clear receipt：解除保护不等于正常退出

持久资源档案中的 receipt_kind 说明对应保护如何解除；初始无解除回执时为 -。四种合法解除回执均已在当前底本取得代表性 E2：

| receipt_kind | 含义 | 产生方式 |
|---|---|---|
| normal | 实际 Managed Run 双端正常完成 | 正常 Close/Confirm |
| not_started | 未形成实际 Run 的预约合法结束 | 预约到期或合法未启动关闭 |
| manual | 当前 Boot/Epoch 的失败轮次经人工审核解除 | Unlock |
| legacy_unlock | 遗留 Boot/Epoch 的 Held/Blocked 经人工审核解除 | Unlock，旧 Run 未知时为 - |

Clear 只描述当前持久保护，不代表上一轮正常结束；receipt 可能属于旧轮。必须核对 Resource ID 及 receipt_boot/epoch/publication/session/run，结合当前归属、发布和 Session/Run 档案。manual 不会改写历史 result=failed、reason、ended 或原始 Run 的 released=no；人工解除完成的旧 Session 可为 phase=released、handoff=done，而非 finished/normal。legacy_unlock 不复活旧 Session，不能要求存在旧运行期档案。

### 7.2 Observer

| observation | 意义 |
|---|---|
| not_applicable | 非活跃 Managed 观察场景，例如 Native 或已完成 |
| disabled | 当前轮明确未安排 |
| awaiting | 已安排、尚未记录首个心跳 |
| healthy | 近期有有效心跳 |
| gap | 已记录缺口 |
| unknown | 观察安排/身份/证据不完整，或尚未完成缺口审核 |

观察是辅助状态；禁止以 healthy 代替核心安全判据，也不要以 gap 判定数据连接失败。Heartbeat 回复 active 表示该请求的 Core 身份及活跃状态得到确认，不保证本次 H 档案已写入；非阻塞观察采样允许跳过。长时间 Gap 不会自动终止 Core、解除保护或阻止正常退出；恢复合法心跳可在同一轮建立观察。R12/P1 已取得约 75 分钟未记录有效心跳后的恢复与正常退出证据（不是持续 I/O 压测）。旧 Run 的 H 写入及 Gap/Recovery 日志也可能迟到，必须按旧身份解释；P1-B 已验证受控迟到旧 H 写入不污染新 Core 或新 H。

## 8. 日常修改、停供与退役

合法静态窗口：用户已安全停止，持久 No/Clear、Idle、无运行发布/transition、数据 socket 已关闭、service quiet、无未完成交接，并通过持久同步。管理员需协调所有客户端，禁止新连接。

    N show 11030
    N unpublish 11030
    N show 11030
    N modify 11030 --export LABNATIVE2
    sudo cat /etc/nbd-server.conf
    N publish 11030

修改镜像路径或 mode 同理，要求目标镜像不冲突，用户也需对应修改客户端配置与部署组合。禁止直接编辑 /etc/nbd-server.conf 或文件推送覆盖登记册。对于使用中的资源，Unpublish 会拒绝 resource_in_use；先协调用户正常停止，不以 systemctl stop 数据 socket 绕过。只有 Unpublish 成功，且合法静态窗口成立后，才允许 Modify/Remove。

    N unpublish 11030
    N remove 11030
    N list

Remove 不删除 QCOW2，不保证所有历史 Run/Session 目录随即消失；正常退役的空锁目录被隐藏，真实残留仍可能可见。镜像删除、归档、备份、扩容是独立外部业务，须确认没有被保护/引用且已获批准；不属于 NBD 命令。

## 9. 时间与故障判断

| 机制 | 当前参数及意义 |
|---|---|
| Admission | 服务端 30s 预约；未实际 Acquire 的合法预约可自动到期 |
| Core Scan | OnBootSec=5s、OnUnitInactiveSec=5s、AccuracySec=1s；补充主动审核 |
| Active | 无业务生存截止，Observer 缺失不会使 Active 自动失败 |
| Heartbeat / Gap | 10s / 30s，观察性质，不裁定；首次缺失从 acquired 起算 |
| Closing / Ready | 服务端 120s，从首次进入 Closing 开始，不因重试续期 |
| Finalize | 客户端 150s，从进入 finalize 起算；原生停止外层 180s |
| Control | 单次客户端请求 10s，服务端请求 unit 15s；不同起点、不是固定余量 |
| History | 150s 重放参数；有限历史按需清理，不是统一自动删除承诺 |
| TCP keepalive | 数据 socket 60s/15s/6；非所有网络或 I/O 故障的释放上限 |

业务自身审核 deadline，Scan 不是授权源。R05 Core Scan 先于 Observer Scan，正常非阻塞锁冲突静默跳过。扫描、系统调度、锁与持久 I/O 可能延迟观察结果；不能以周期参数承诺最长响应时间。不要为解决故障临时缩短时间参数。

## 10. 故障处理手册（只读优先）

### 10.1 常见现象

| 现象/原因 | 管理员动作 |
|---|---|
| Initialize config_unreadable | 查登记册是否存在、是否 root 所有且非链接、读取权限；核对安装底本，不覆盖现有记录 |
| runtime_not_initialized / runtime_unavailable | 查 Initialize Journal、持久卷及 Epoch；不手工创建 Epoch |
| invalid_candidate / image_conflict | 核对镜像路径、dev/inode、已有定义与保护；不用别名/新端口绕过 |
| not_static / unfinished_lifecycle / resource_in_use | 核对用户是否仍连接、Closing 或 Held；等待合法完成 |
| not_publishable / publication_incomplete / publication_unknown | 保留闭门与所有权威状态，检查发布过程及 unit；不手工启动 socket |
| export_mismatch | 核对 export 字符串和数据端口 |
| unavailable / session_used | 核对当前轮次、保护和预约；不盲目重复连接 |
| Blocked / server_exit_unconfirmed | 查同轮 Run 原生退出事实和客户端 final，隔离镜像 |
| Blocked / close_timeout | 即便原生 released=yes，仍缺有效 Confirm；保留保护 |
| observation=gap/unknown | 核对观察预期、客户端 Observer、控制网络及观察日志；不得自动裁定或清保护 |
| unlock_not_current_blocked / unlock_not_protected | 不符合当前轮解除资格或无须解除；不以重试/改状态规避 |
| unlock_native_not_quiet / unlock_original_process_present | 原生静止事实不成立；保持隔离，查进程、unit、cgroup 与 TCP 队列 |
| unlock_audit_* / clear_* / unlock_handoff_native_not_quiet | 审核或提交可能中断；保存现状和退出码，不开放、不盲目重试，见 §10.3 |

未形成实际 Run 的预约超时可能合法 Clear（receipt_kind=not_started）；不是实际 Run 正常结束，也不是需要人工清除的 Blocked。真正 Blocked 或遗留 Held 必须先隔离受影响资源并保留现场。已实现的人工解除业务见 §10.3；未知状态不能当作解除许可。不得回滚快照、删除 state、改 port/mode、重登记或通过重启规避保护。

### 10.2 现场采集

先记录端口、时间、资源身份、客户端名称和本轮 Session/Run。以下均为只读；按实际端口替换：

    PORT=11031
    N show "$PORT"
    N list
    sudo systemctl status nbd-initialize.service nbd-scan.timer --no-pager
    sudo systemctl status "nbd-export@$PORT.socket" "nbd-export@$PORT.service" --no-pager -l
    sudo systemctl show "nbd-export@$PORT.service" \
        -p ActiveState -p SubState -p MainPID -p ControlPID -p InvocationID -p Result -p ExecMainCode -p ExecMainStatus
    sudo journalctl -b -u nbd-initialize.service -u nbd-scan.service -u nbd-observer-scan.service --no-pager
    sudo journalctl -b -u "nbd-export@$PORT.service" --no-pager
    sudo journalctl -b -u 'nbd-control@*.service' --no-pager
    sudo ss -lntp
    sudo ss -H -ant "( sport = :$PORT )"
    sudo systemctl show "nbd-export@$PORT.socket" \
        -p ActiveState -p SubState -p Job -p Accept -p FlushPending
    sudo systemctl show "nbd-export@$PORT.service" \
        -p Job -p ControlGroup -p KillMode -p SendSIGKILL
    sudo cat /etc/nbd-server.conf
    sudo cat /run/nbd-server/boot
    sudo cat "/var/lib/nbd-server/resources/$PORT.state"
    sudo ls -la "/run/nbd-server/port-$PORT" "/run/nbd-server/port-$PORT/runs"

若当前目录或文件不存在，这是诊断事实；不要创建。必要时读取 publication、ownership、current、相应 Session.state 和 runs/Run.state；不要执行或 source 这些文件。原始日志保存在受控位置，脱敏后交付，不包含无关用户数据。Journal 持久性取决于系统配置。关联事件须按其提供的 Resource ID、Boot/Epoch、Publication、Session、Run 等身份字段，并结合原始档案核对；并非每条日志都包含所有字段。仅凭端口或发生时间不能判定事件属于当前连接，迟到旧 H 日志不得覆盖当前 Run 健康解释。Unlock 成功日志 event=manual_unlock（遗留补同步可为 manual_unlock_resync）由管理 CLI 输出到 stderr，需由调用方保全，不能假定已进入 Journal 或中央接收端。当前底本中央日志实际交付与完整回归仍属 P2/Q10。


### 10.3 人工解除保护（Unlock）

Unlock 是管理员授权下的 Managed 保护解除业务，不是强制断开、文件系统修复、原生服务重启或发布命令。执行 `N unlock PORT` 即授权执行时该端口所对应的当前保护；它没有交互确认或预期 Session 参数。必须在独占管理窗口重新核对身份，禁止其他操作者和客户端同时改变目标。历史保留的研究样本不因本手册而获得解除授权。

#### 10.3.1 判断能否解除

| 当前对象 | 处理 |
|---|---|
| 普通 Clear（normal/not_started 或无回执） | 不适用 |
| 同 Epoch 活跃或预约 Held | 拒绝；走正常生命周期或合法预约到期 |
| 同 Epoch 可信 Blocked，原生 Run 已释放、Idle | 审核后可解除 |
| 同 Epoch 可信 Blocked，原生 Run 已结束但保守 Occupied | 完整原生静止与外部审核后可解除 |
| 遗留 Boot/Epoch Held 或 Blocked | 当前可信初始化、Idle，无旧运行期档案及实际发布，审核后可解除 |
| Native 归属异常、未知身份、活动进程、冲突或损坏档案 | 不适用或拒绝 |

原生审核还要求 Managed 定义与保护对象匹配、持久 publish=yes、镜像路径/身份与独占检查成立；同 Boot 核对 dev/inode，跨 Boot 不把旧 dev/inode 当作永久身份。当前 Epoch 的合法失败必须有完整、匹配的失败 Session 和真实已结束 Run，原 PID/start 已不再实际存活；合法原 Publication/Gate 保持存在，原生监听仍 listening，Accept=no/FlushPending=yes，队列为空。遗留路径必须无 current/publication、旧 Session/Run 及实际监听。程序检查 service 静止、PID、Job、cgroup（适用时）及 TCP 状态；除合法监听及 TIME-WAIT 外的冲突状态保守拒绝。未知 transition 或不完整权威事实拒绝。

#### 10.3.2 执行前与执行后

1. 隔离：协调旧客户端正常停止上层应用、卸载和断开，禁止重连（含自动挂载/自动连接）及任何其他镜像写入者。不要为制造空闲而强行杀进程或 stop 数据 Socket。
2. 取证：按 §10.2 保存目标 Resource/Boot/Epoch/Publication/Session/Run、当前保护与原生退出、客户端 final/设备状态、实际 unit/队列，以及原始 Journal；遗留旧运行期事实不存在时如实记录。核对镜像真实路径、存储及身份；按需以独立安全的离线流程验证镜像和文件系统。程序不能证明外部安全事实，Unlock 不修复镜像。
3. 授权：审核保护的原因及重新使用的风险，确认确实是批准解除的当前保护。继续保持独占管理和外部隔离；如果事实发生变化或未知，停止。
4. 执行：仅在上述条件全部满足后，使用已经定义的 N 函数（§4）。PORT 必须替换为已审核的实际端口，不是历史测试端口。

       N unlock "$PORT"
       echo "UNLOCK_RC=$?"

   保存命令完整 stdout/stderr 和退出码；非零或通信中断不宣称成功。不能自动重试。
5. 验证：无论命令结果如何，先只读复核（如失败则保持隔离）。

       N show "$PORT"
       sudo cat "/var/lib/nbd-server/resources/$PORT.state"
       sudo ls -ld /var/lib/nbd-server/resources/unlock
       sudo ls -l /var/lib/nbd-server/resources/unlock
       sudo systemctl status "nbd-export@$PORT.socket" "nbd-export@$PORT.service" --no-pager -l
       sudo ss -H -ant "( sport = :$PORT )"

   按本次保护身份找到对应 audit，核对原始保护与审核依据，保存原始记录。成功要求 protection=clear、ownership=idle、匹配的 manual 或 legacy_unlock receipt；同 Epoch 还须核对旧 Session phase=released/result=failed/handoff=done，原 reason/ended 及 raw Run 未被改写。遗留不要求旧 Session 存在。audit 存在不等于成功，Clear 单字段亦不足以证明完成。
6. 重新交付：按下节独立判断发布及可用性。所有外部安全条件持续成立，管理员明确批准后才允许新的 Admission。新的连接不是恢复旧 Session。

#### 10.3.3 Unlock 和 Publish 独立（方案 A）

| 事实 | 同 Epoch 可信 Blocked 解除 | 遗留 Held/Blocked 解除 |
|---|---|---|
| 持久 publish | yes，保持 | yes，保持 |
| Protection / Ownership | Clear / Idle | Clear / Idle |
| Publication / Gate | 原合法 Publication、Gate 不变 | 无实际 Publication，Gate unknown |
| 原生 Socket | 原 listening 不变 | 仍关闭 |
| 正常完成 receipt_kind | manual | legacy_unlock |
| 后续 | 其余条件成立即可合法新轮，无须再 Publish | 仍 unavailable；明确决定是否独立 Publish |

遗留解除后即使 publish=yes/protection=clear，也不能按已开放交付（实测 show reason 可为 unknown，不能只认 not_published 字面值）。如批准重新交付，且独占、镜像、Clear/Idle 与其余准入条件全部满足，另行执行：

    N publish "$PORT"
    N show "$PORT"
    sudo systemctl status "nbd-export@$PORT.socket" --no-pager

核对新 Publication、gate=open、status=available 和实际 listening；不以手工启动 Socket 代替 Publish。若不需要继续发布，按合法 Unpublish 流程撤销持久意图。已经合法发布的同 Epoch 资源不需要为 Unlock 再次 Publish；不通过 Restart 改造发布。

#### 10.3.4 失败与部分提交

非零、超时、失联或未知事实均须保留现场并停止新连接。audit 可靠写入在人工归属/Session/Clear 处理之前；可能已有审核档案或局部状态变化，甚至 Clear 可见，但同步或 handoff 未完成。不能手工补写 receipt、改写 Run、删除 audit 或回滚保护。实现仅允许同一人工部分提交/遗留回执在身份、audit、原生事实和其他条件严格匹配时有限补完（含必要的重新同步）；不保证已成功的命令可以无限重放，也不授权处理新的保护。重新核对全部身份及外部事实、由管理员重新批准后才考虑同一目标的合法补完；无法证明则保持隔离并专项调查。

R11 已实测四种人工解除（当前 Epoch 已释放/保守 Occupied、受控新 Epoch 遗留 Blocked/Held），以及活跃/预约 Held、普通 Clear、旧请求等拒绝；真实跨物理 Boot、断电及完整故障矩阵仍待 P2。此处是当前隔离实验操作规范，不是生产灾难恢复 SOP。

## 11. 管理文件与审计

| 路径 | 用途 |
|---|---|
| /etc/nbd-server.conf | 登记册；Add/Modify/Remove 写入 |
| /var/lib/nbd-server/resources/PORT.state | 持久发布、保护、保护身份、原因、Clear receipt |
| /var/lib/nbd-server/resources/unlock/*.audit | 人工审核历史记录；目录 root:root 0700、文件 root:root 0600；不是第二保护权威 |
| /run/nbd-server/boot | Boot 与 Runtime Epoch |
| /run/nbd-server/port-PORT/publication | 当前发布身份及 gate |
| /run/nbd-server/port-PORT/ownership | 原生归属 |
| /run/nbd-server/port-PORT/current | 当前 Managed Session 指针 |
| /run/nbd-server/port-PORT/SESSION.state | 位置式 Session 档案 |
| /run/nbd-server/port-PORT/runs/RUN.state | 原生 Run/退出/Release 事实 |
| /etc/nbd-observer.d/PORT.conf | 独立观察预期 |
| /run/nbd-observer/ | 按完整身份分隔的观察记录及 H 锁 |

登记册格式示意（**只读展示，不能手写导入**）：

    [11031]
    resource_id = <实际生成的32位ID>
    image = /srv/images.nbd/manual.XXXXXXXX/managed.qcow2
    export = LABCORE
    mode = managed

正常业务重点是同一 Resource/Boot/Epoch/Publication/Session/Run 对应的持久 protection=clear、receipt_kind=normal、receipt_session、receipt_run，以及 Session finished/normal/handoff=done 和 Run released=yes。不要只看单个字段；receipt 可能来自先前轮次。异常保留 protect_reason 及身份，不以最新一次其他资源的正常日志覆盖。人工解除后的原保护依据由 audit 保全，不能从已清空的 protect_* 字段推断原来无故障。

### 11.1 人工审核档案保留规范

审核文件按原 Resource/Boot/Epoch/Publication/Session 和审核 Epoch 绑定，保存原保护/原因、镜像路径与 dev/inode、审核 Boot/Epoch、执行 UID 与 Unix 时间、原 Run/PID/start 及原生 result/code/status/released（遗留未知字段可为 -）。它记录人工审核与程序核对的依据，不是外部文件系统安全证明、成功 receipt 或新一轮授权。

| basis | 含义 |
|---|---|
| native_released | 原生成功退出且已自动释放，人工解除仍缺的保护 |
| manual_native_release | 原生失败/保守残留，经独立原生静止审核后人工释放归属；原 raw released 不改写 |
| legacy_idle | 遗留保护在当前可信初始化中符合空闲及隔离条件 |

按 R12 保留政策全量保留，禁止原地编辑、覆盖、按年龄自动删除；无 GC timer。即使 Clear 也可能有精确补完依赖，audit 存在不等于完成解除，不以 audit 文件数统计成功 Unlock 次数。纳入权限受控的持久备份与跨 Epoch/迁移 hash 审核；仅只读统计数量、实际占用与可用空间。目录不存在可能只是从未有人工审核，不手工创建。

    sudo ls -ld /var/lib/nbd-server/resources/unlock
    sudo find /var/lib/nbd-server/resources/unlock -maxdepth 1 -type f -name '*.audit' -printf '.' | wc -c
    sudo du -sh /var/lib/nbd-server/resources/unlock
    df -h /var/lib/nbd-server/resources

只在目录存在且上述读取成功时解释统计结果（命令失败不是零记录）。若占用增长成为实际问题，另行审核离线归档、引用和可恢复性；须证明无补完依赖并获管理员批准，当前没有删除操作规范。

## 12. 停机、重启、备份与边界

计划停机应先协调所有用户停止应用、卸载、停止原生 unit，核对 Managed normal 与服务器 Clear/Idle，保存运行期证据；对合法 Clear/Idle 资源按是否需要重启后自动开放决定 Unpublish。已经 Blocked 的资源继续隔离，不能为停机而强行解除。不要通过停止 Initialize 来管理数据服务，避免在使用中 restart/export/finish 或替换文件。

普通 Initialize Service restart 已在 P1-A 验证同 Epoch、持久资源及四份 audit 保全；这不是宿主机重启，也不允许在活动连接期间任意 restart。受控容器重启已取得新 Epoch 的代表性证据：合法 Published/Clear 按 Initialize 既定规则恢复，未发布 Clear 保持关闭，遗留 Held/Blocked 不启动数据 socket，旧 Session 不恢复。新 Epoch ownership=idle 不等于旧保护解除；R11 已验证遗留 Held/Blocked 的合法 Unlock，但本次 Unlock 不自动恢复发布，见 §10.3。真实物理 Boot/断电、活跃 I/O 突断、持久 I/O 部分提交完整矩阵仍属 P2 长期研究。重启后检查 Initialize、list、实际 socket、持久保护与保存身份，再批准任何连接。

备份是外部管理业务：协调静态窗口保存登记册、持久状态（含全部 unlock/*.audit，保留属主权限及 hash）、观察配置、精确产品版本与 Journal/管理 CLI 原始回执，镜像按独立安全存储 SOP 处理。不能把旧备份覆盖当前权威状态当作解除保护。完整一致备份/恢复、旧版本迁移及回退尚无生产验收。禁止将本手册用于在线升级 v0.0.9。

## 13. 管理员日常最短流程

1. 确认镜像和存储，选端口与 Native/Managed。
2. Add，show；Managed 静态安排观察 yes/no（如启用观察目录）。
3. Publish，show，交付 IP/端口/export/mode/观察安排。
4. 使用中只读观察；用户先正常退出。
5. 核对同轮结果、Clear/Idle；需要变更时 Unpublish。
6. Modify/Remove 只在合法静态窗口；Blocked/遗留 Held 保留现场，按 §10.3 完整审核后才考虑 Unlock；Unknown 不强行解除。重新交付须另核对实际发布与准入。

进一步阅读：[R02](R02-LIVE-VALIDATION-2026-12-06.md)、[R04](R04-LIVE-VALIDATION-2026-12-06.md)、[R05](R05-LIVE-VALIDATION-2026-12-06.md) 历史实机，[R11 Unlock](R11-LIVE-VALIDATION-2026-12-07.md)、[P1-A](P1-A-LIVE-VALIDATION-2026-12-07.md)、[P1-B](P1-B-RETEST-AND-P1-CLOSE-2026-12-07.md) 当前底本回执，以及 [M2 台账](M2-QUALIFICATION-BACKLOG.md)。P2 长期研究不阻塞本操作手册收敛，但不豁免生产准入；P3 另行审批。
