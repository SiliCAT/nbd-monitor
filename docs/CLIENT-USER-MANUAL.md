# NBD v0.1.0 — 客户端用户手册

- 手册版本：v1.1（2026-12-07）
- 产品：v0.1.0 / M2 · R12 · P1 成果冻结
- 适用代码：[b72dc699430b870bc46cbc18933e64ab2e6c4360](https://github.com/SiliCAT/nbd-monitor/commit/b72dc699430b870bc46cbc18933e64ab2e6c4360)
- 配套：[服务端管理员手册](SERVER-ADMIN-MANUAL.md) · [R12 产品冻结](R12-FREEZE-AND-QUALIFICATION.md) · [P1 收口](P1-B-RETEST-AND-P1-CLOSE-2026-12-07.md)

**仅供隔离实验；尚未取得 M2 生产准入。** 当前冻结产品已完成 R11/P1 代表性 E1/E2 验收，客户端代码、Unit 和配置语法相对 M1 均未改变。本手册说明 Debian/Linux systemd 客户端的实际使用入口。示例设备 /dev/nbd0、地址 172.19.19.38、端口 11030/11031/11032、导出名必须由管理员实际分配，不得擅自连接历史保护样本。目标平台、独立客户端竞争、真实网络/断电等仍属 P2 长期研究；Windows、NBD Boot、自动挂载完整时序及其他发行版不因示例成为已验收组合。P3 干净安装、迁移和回退仍待审核。本轮安装示例按冻结代码复核，未单独实机重跑。

## 1. 用户拿到的是什么？

NBD 把服务端镜像交付为本地块设备，例如 /dev/nbd0。它可以承载 ext4、XFS、Btrfs 或分区，但并不是远程文件共享，不能默认让多个客户端同时读写同一文件系统。产品负责连接与退出事实；用户负责本地应用、文件系统及挂载纪律。

使用前向管理员取得：

| 信息 | 示例 |
|---|---|
| 服务端地址（数据/控制使用同一 host） | 172.19.19.38 |
| 数据端口 | 11031 |
| 导出名称 | LABCORE |
| mode | managed |
| 是否安排 Observer | no |
| 客户端标签（Managed） | sandbox-lab01 |
| 镜像内容及文件系统 | 已有 ext4；不允许重新格式化 |
| 使用权限及网络 | 经管理员批准的独占窗口、允许的地址范围 |

不能仅凭端口监听判断可用；也不能用 export 名或 client_id 当成身份认证。控制协议固定 TCP 11120，未经认证/加密；仅使用管理员批准的受控网络。

## 2. 选择正确的客户端能力组合

| 服务端类型 | 客户端安装 | 连接/退出入口 |
|---|---|---|
| Native | 发行版 nbd-client | systemctl start/stop nbd@nbd0.service |
| Managed Core | nbd-client + 项目 Core | 同上 |
| Managed + Observer | Core + 可选 nbd-monitor@.service | 同上；另独立控制 Observer |

用户日常操作始终是原生 nbd@DEVICE.service，Managed 的 Admission 和 Finalize 由 drop-in 自动调用，不需要另运行 nbd-monitor admit 或 finalize。

**重要：Core drop-in 安装于 nbd@.service.d，会作用于所有原生 nbd@ 实例。** 本冻结版没有按设备自动选择 Native/Managed 的用户配置功能。不要在安装全局 Core 的客户端上直接用同一模板接 Native 资源，也不要在连接期间删除 drop-in。需要同时使用两类资源时，当前冻结版仍使用独立客户端实例；逐设备部署的兼容性另行审核。Managed 资源不能只靠原生 nbd-client 绕过 Admission。

## 3. 环境准备

推荐全新 Debian trixie / systemd 实验虚机。代表性实测使用 Linux 6.12.117+deb13-amd64、/usr/sbin/nbd-client 与发行版原生 nbd@.service。需要 root 权限、内核 nbd 支持、Bash、GNU coreutils、util-linux、systemd。客户端不需要 qemu-nbd、镜像文件或 Python。

    sudo apt-get install --no-install-recommends nbd-client
    sudo modprobe nbd
    lsblk -o NAME,SIZE,FSTYPE,MOUNTPOINTS
    systemctl cat nbd@.service
    systemctl list-unit-files 'nbd*' --no-pager
    ip route get 172.19.19.38

检查原生 unit 的 ExecStart=/usr/sbin/nbd-client %i，ExecStop=/usr/sbin/nbd-client -d /dev/%i，Type=oneshot、RemainAfterExit=yes。Core 的原生事实解析针对这一实现；不要自定义替换 ExecStop 或擅自修改原生 unit。若发行版不同、模板不存在或存在其他 drop-in，先停止并请管理员审核。

选择未被挂载、未被 LVM/加密/RAID/应用或其他会话占用的设备：

    lsblk -o NAME,SIZE,FSTYPE,MOUNTPOINTS /dev/nbd0
    sudo blockdev --getsize64 /dev/nbd0
    sudo ls -ld /sys/class/block/nbd0/holders
    sudo ls -la /sys/class/block/nbd0/holders
    sudo ls -l /sys/class/block/nbd0/pid
    systemctl status nbd@nbd0.service --no-pager

全新空闲设备预期 size=0、没有 pid 文件、holders 为空、无挂载，unit inactive（从未启动可显示 inactive/dead）。pid 文件不存在时 ls 的错误是预期现象，不代表应手工创建。size=0 本身不是充分安全证据；不以手动 detach 强行抢设备。

检查 /etc/nbdtab、/etc/fstab、其他管理器及已有实例 enable/automount，避免自动连接竞争。本手册首验仅使用显式 start/stop。不要为了准备实验而停用正在工作的其他资源。

## 4. Native 客户端安装

完成第 3 节即具备原生客户端。无需从项目仓库安装 nbd-monitor.conf、nbd-monitor 脚本或两个 Core drop-in；无需 Observer。若现场已有旧版或新版项目组件，应另用干净实例，而不是直接卸载旧组件。

配置 /etc/nbdtab 后按第 7～9 节使用。不提供 Managed report 或 final 文件保证；原生退出是否获得服务端 Release 需要管理员核对。Native 发生异常时仍须保持隔离，不因为它没有 Held/Blocked 机制就重复连接。

## 5. Managed Core 安装

### 5.1 获取固定代码

    git clone https://github.com/SiliCAT/nbd-monitor.git
    cd nbd-monitor
    git checkout --detach b72dc699430b870bc46cbc18933e64ab2e6c4360
    git rev-parse HEAD
    cat VERSION

产品版本字符串仍为 0.1.0，与旧 M1 相同；以精确 Commit 和已安装文件内容（必要时 SHA256）区分底本，不以版本字符串单独判断部署一致性。下列安装清单适用于固定底本的全新实例，不是升级脚本。

在目标客户端、经过核验的 checkout 根目录，以下命令只用于干净实例。先确保所有 nbd@ 实例均无活跃连接，无任何其他项目 drop-in 或运行期状态；不覆盖用户已有 /etc/nbdtab。

    sudo bash -euo pipefail <<'INSTALL'
    files=(
      etc/nbd-monitor.conf
      usr/local/libexec/nbd-monitor
      etc/systemd/system/nbd@.service.d/monitor.conf
      etc/systemd/system/nbd@.service.d/timeout.conf
    )
    for d in /run/nbd-monitor /etc/systemd/system/nbd-monitor@.service; do
        if [[ -e $d || -L $d ]]; then echo "STOP: $d exists" >&2; exit 1; fi
    done
    for f in "${files[@]}"; do
        [[ -f client/$f && ! -L client/$f ]]
        if [[ -e /$f || -L /$f ]]; then echo "STOP: /$f exists" >&2; exit 1; fi
    done
    for f in "${files[@]}"; do
        mode=0644
        case $f in
          usr/local/libexec/nbd-monitor) mode=0755 ;;
          etc/nbd-monitor.conf) mode=0600 ;;
        esac
        install -D -o root -g root -m "$mode" -- "client/$f" "/$f"
        cmp -- "client/$f" "/$f"
    done
    INSTALL

    sudo systemctl daemon-reload
    /usr/local/libexec/nbd-monitor --version
    systemctl cat nbd@nbd0.service

预期 nbd-monitor 0.1.0，原生模板保留发行版定义，并增加：

    ExecStartPre=/usr/local/libexec/nbd-monitor admit %i
    ExecStartPost=-/usr/local/libexec/nbd-monitor observe-start %i
    ExecStopPost=/usr/local/libexec/nbd-monitor finalize %i
    TimeoutStartSec=30s
    TimeoutStopSec=180s

observe-start 仅保存 Core 的在线事实标记，不是 Observer 进程。即使没有安装独立 Observer，该 hook 也存在。不要手工执行这些内部入口，它们需要对应 systemd Invocation。

### 5.2 客户端全局配置

    sudoedit /etc/nbd-monitor.conf

示例完整内容：

    [global]
    client_id = sandbox-lab01
    control_port = 11120

client_id 使用 1–128 个英文字母、数字、下划线、点或连字符，不用空格；应由管理员分配有辨识度的名称，但不是认证凭据。control_port 固定 11120，不支持自定义。解析器只接受 [global] 和上述键，禁止重复键；整行注释可用 # 或 ;，不写行尾注释。地址、export、data port 不写在这个文件里。配置更改在连接前完成；活跃轮次内不修改。

## 6. 可选 Observer 的安装

仅在管理员安排 observe=yes 时建议采用；若不安排观察则仅安装 Core。保持原生连接当前身份，不在活跃轮次中替换 Core 代码。目标文件未存在时，在同一固定 checkout 根目录执行：

    test -f client/etc/systemd/system/nbd-monitor@.service
    sudo test ! -e /etc/systemd/system/nbd-monitor@.service
    sudo test ! -L /etc/systemd/system/nbd-monitor@.service

以上均成功才执行：

    sudo install -o root -g root -m 0644 \
        client/etc/systemd/system/nbd-monitor@.service \
        /etc/systemd/system/nbd-monitor@.service
    sudo systemctl daemon-reload
    systemctl cat nbd-monitor@nbd0.service

Observer 使用 Type=simple，通过原生 Context/online/stopping/closing 标记判断何时发心跳。首次实验推荐先成功连接，再显式启动 Observer：

    sudo systemctl start nbd-monitor@nbd0.service
    systemctl status nbd-monitor@nbd0.service --no-pager

若需以后每次原生启动时自动拉起 Observer，可在安全空闲时：

    sudo systemctl enable nbd-monitor@nbd0.service

其 WantedBy=nbd@%i.service 为弱依赖，无 PartOf/Requires/BindsTo，也不要求 Core 等待 Observer。enable 不会单独立即启动；首次自动启停组合及宿主完整关机矩阵仍需专项审核。Observer 可在没有 active 轮次时运行等待，不能仅凭 unit active 判断当前 NBD 已连接或观察 healthy。

## 7. 配置连接：/etc/nbdtab

确认设备安全空闲，备份已有文件并编辑。保留其他设备条目，不覆盖整个文件。

    sudo cp -a -- /etc/nbdtab "$(sudo mktemp /etc/nbdtab.manual.XXXXXXXX)"
    sudoedit /etc/nbdtab

只保留同一设备的一条有效映射。以下三行是三种**替代示例**，不是同时写入：

    # Native（在独立 Native 客户端）
    nbd0 172.19.19.38 LABNATIVE port=11030

    # Managed Core
    nbd0 172.19.19.38 LABCORE port=11031

    # Managed + Observer
    nbd0 172.19.19.38 LABOBS port=11032

请根据实际分配仅选一行。地址与 export 之间用空白分隔；设备写 nbd0，不写 /dev/nbd0；端口写 port=11031，不是 control_port。Managed 解析器接受三或四列，默认数据端口 10809，建议显式指定。第四列为逗号分隔的选项，允许 port=、timeout=、bs=、no_optgo（后三者语义由原生 nbd-client 决定，不擅自调整）。不支持其他选项、重复 port 或重复设备。当前 host 字符限制为字母数字、下划线、点和连字符（IPv4/主机名，非 IPv6 字面量）；export 1–128 同类字符，区分大小写。

    sudo cat /etc/nbdtab

Core 每次 Admission 与 report 重新读取配置，退出使用原有 Context。连接期间禁止改映射或 client_id；更换资源必须先结束旧轮、核对结果和设备空闲，再修改。编辑 /etc/nbdtab 一般不需要 daemon-reload；安装/修改 systemd unit 才需要。

## 8. 开始使用

### 8.1 可选的连接前只读查询（Managed）

    sudo /usr/local/libexec/nbd-monitor report nbd0

示例：

    port=11031 status=available reason=-

该查询使用 /etc/nbdtab 指定的服务器和端口，经 11120 获取只读状态。unavailable 可能是正常 occupied/reserved/active，也可能是 blocked/not_published/unknown。report 成功退出不等于 available；不发生 Admission，不检查所有数据通道情况，也不承诺下一瞬间可连接。Native 不需要此工具。

### 8.2 连接

    sudo systemctl start nbd@nbd0.service
    systemctl status nbd@nbd0.service --no-pager -l
    lsblk -o NAME,SIZE,FSTYPE,LABEL,UUID,MOUNTPOINTS /dev/nbd0
    sudo blockdev --getsize64 /dev/nbd0
    sudo cat /sys/class/block/nbd0/pid

预期 active(exited)、设备非 0B（示例 128 MiB），原生 pid 存在。Managed 先 Admission，服务端 Held 提交后才由发行版 nbd-client 发起连接。失败时停止并查第 12 节，不绕开 ExecStartPre、不反复 start/restart。只有同轮实际设备和服务状态支持成功，才可进行文件系统操作。

### 8.3 挂载和使用已有文件系统

先用 lsblk/blkid 确认镜像内容。若镜像已有分区，挂载管理员指定的 /dev/nbd0pN；若整个设备已有文件系统，可按实际类型挂载：

    sudo blkid /dev/nbd0
    sudo mkdir -p /mnt/nbd-lab
    findmnt --mountpoint /mnt/nbd-lab
    # 确认挂载点未占用、设备及文件系统正确后：
    sudo mount /dev/nbd0 /mnt/nbd-lab
    findmnt --mountpoint /mnt/nbd-lab
    df -h /mnt/nbd-lab

对已有数据绝对不要运行 mkfs。若设备没有可识别文件系统，先与管理员确认是新空白实验镜像；不在不确定是否有数据的设备上格式化。只有管理员明确批准的独立空白镜像才可使用以下可选步骤（会破坏目标设备原有数据）：

    # 仅已确认的新建、空白、专用、无挂载实验镜像
    sudo mkfs.ext4 /dev/nbd0
    sudo mount /dev/nbd0 /mnt/nbd-lab

真实 ext4 格式化、写读、卸载及重连已在 R04 Native 验收。Managed 已验收实际原始块 I/O；其他文件系统与自动挂载场景不因示例而成为已验收组合。已有数据只读挂载也必须符合文件系统自身语义；不能用只读用户操作规避服务器独占。不要直接 dd 到已有数据的块设备。

## 9. 正确退出：最重要的用户操作

顺序必须是停止使用文件系统 → 卸载/关闭上层 → 原生 stop → 核对本轮结果。应用程序退出不等于设备退出；仅 umount 不会解除 NBD。Observer 无需先停止，不代替原生 stop。

1. 停止使用该卷的应用/容器、同步业务数据，退出所有位于挂载目录的 shell。
2. 正常卸载所有该设备及其分区的挂载；若有 dm-crypt、LVM 等上层，按其受控流程释放。不能使用 umount -l/-f 掩盖占用。
3. 检查 lsblk、holders，确认无其他引用；若卸载失败，先解决占用，不停止 NBD。

示例（单一普通挂载）：

    cd /
    sudo umount /mnt/nbd-lab
    lsblk -o NAME,SIZE,FSTYPE,MOUNTPOINTS /dev/nbd0
    sudo ls -la /sys/class/block/nbd0/holders

在 Managed 中，停止前记录本轮身份和连接状态：

    systemctl show nbd@nbd0.service -p InvocationID -p ActiveState
    sudo cat /run/nbd-monitor/nbd0/context

context 的第二行是 Native Invocation、第三行为 Session、第五行为数据端口。保存这两个身份用于停止后的核对。

    sudo systemctl stop nbd@nbd0.service
    echo "STOP_RC=$?"
    systemctl status nbd@nbd0.service --no-pager -l
    lsblk -o NAME,SIZE,FSTYPE,MOUNTPOINTS /dev/nbd0
    sudo blockdev --getsize64 /dev/nbd0

正常物理断开预期 size=0、pid 消失、原生 unit inactive。Native 再请管理员核对服务端 ownership=idle 与对应 Run 的 released=yes；不应寻找不存在的 Managed final。

### 9.1 Managed 必须额外核对 Final

    sudo nl -ba /run/nbd-monitor/nbd0/final
    sudo journalctl -b -u nbd@nbd0.service --no-pager -n 80

final 为严格七行：

| 行 | 字段 | 正常示例 |
|---:|---|---|
| 1 | Native Invocation | 当前轮原生 unit InvocationID |
| 2 | Session | 当前轮 Session ID |
| 3 | Server Run | 对应服务端 Run ID |
| 4 | Result | normal |
| 5 | Reason | - |
| 6 | Native | success |
| 7 | Device | disconnected |

必须确认第一、二行与**本轮停止前记录**一致。旧 final 可能保留到新轮结束；即使文件中写 normal，也不能当作当前轮的结果。第三行应为有效的 32 位 Run ID；如果 failed 可能仍是 -（未知），不能自行补写。

正常轮次：Result=normal、Reason=-、Native=success、Device=disconnected，且原生事实一致。管理员侧应核对同 Session/Run 的 durable Clear receipt、handoff=done、Idle；如双方证据矛盾，停止重用。异常轮次即使 Native=success、Device=disconnected、STOP_RC=0，也可能 Result=failed，例如 server_exit_unconfirmed 或 close_timeout。**设备断开不等于业务安全退出。**

若缺失 final、身份不符、result=failed、unit 失败或设备仍非 0B，不得以 restart 或直接 nbd-client -d 修复，不得重连。记录时间和证据，请管理员检查。客户端无法单凭本地失败判定服务器是否已正常提交；服务器可能已 Clear 而最后回复丢失，也可能仍 Held/Blocked。不要自行重放 Confirm 或要求服务器把失败改写为正常。管理员合法 Unlock 可解除持久保护，但不会改写原 failed 结果或本地历史 final；历史失败仍是故障证据。若服务器已可信正常 Clear，也不需要为了客户端失败再 Unlock。后续是否允许重新使用由管理员审核，按 §11 执行。

### 9.2 退出需要多久？

服务端 Closing/Ready 窗口 120s；客户端 Finalize 150s；原生 stop 外层 180s。不同起点，不是固定等待时长，不能强行在 120s 后杀进程。正常实测往往数秒结束；通信故障可能消耗预算。Active 没有租约式生存时限；30s Admission 仅约束尚未开始的预约。不要在等待时关闭网络、拔电或启动其他连接。

## 10. Observer 的日常操作

在已有 Managed 连接且管理员安排观察的情况下：

    sudo systemctl start nbd-monitor@nbd0.service
    systemctl status nbd-monitor@nbd0.service --no-pager
    sudo journalctl -b -u nbd-monitor@nbd0.service --no-pager -n 50

正常会出现 heartbeat_bound（本轮可信 Run 绑定），正常心跳不逐条日志输出。管理员侧 show 可显示 healthy。客户端服务 active 只表示进程存活，不保证服务器已经记录心跳。客户端 report 只显示可用性，不显示 observation。即使单次 Heartbeat 得到 active 回复，服务端非阻塞观察采样仍可能未写入；不要求用户手工补发心跳。

人工停止观察：

    sudo systemctl stop nbd-monitor@nbd0.service
    systemctl status nbd@nbd0.service --no-pager
    lsblk -o NAME,SIZE,MOUNTPOINTS /dev/nbd0

原生连接应该独立继续；观察预期仍为 yes，服务端可能记录 Gap。恢复时再次 start Observer，管理员检查 Recovery。长时间 Gap 不会自动终止 Core 或解除保护，合法心跳可在原 Session/Run 恢复；P1 已取得代表性实机证据（不是所有网络故障均可如此恢复）。不要因 Gap 自行 restart 原生 nbd@ 服务。不能通过停止观察取消服务器安排；需要改变安排由管理员在合法静态窗口执行。

原生 stop 后 Observer 可以继续存活等待下一轮，不发送已停止轮次的心跳。若不再需要运行，可独立 stop；不想下一次自动拉起时再 disable：

    sudo systemctl stop nbd-monitor@nbd0.service
    sudo systemctl disable nbd-monitor@nbd0.service

disable 不解除连接，也不改服务端观察预期。R04/R05 与 P1 已取得观察缺失、停止、恢复及旧轮观察不污染新轮的代表性实机证据；并非所有 Observer 崩溃/网络故障均已验收。

## 11. 再次连接、改资源与计划关机

### 再次连接

再次连接有两条合法路径：

- 正常结束：本轮退出证据可信、设备安全空闲，管理员确认资源可用。
- 异常结束或结果未知：保留证据、保持隔离；管理员核对双端事实、实际镜像和必要的数据完整性，若存在符合条件的保护则由管理员执行合法 Unlock，必要时另行 Publish；若无需解除则按实际可信状态处理。只有管理员明确批准重新使用、实际资源可用且设备安全空闲后，才可重新连接。

两条路径均使用原来的 systemctl start nbd@nbd0.service；Managed 可先 report，但 report available 不替代管理员对异常轮次的批准。Managed 会生成新的 Native Invocation 与 Session，Server Run 随新的实际导出生成，不恢复旧会话。旧 final/binding 不能当作新轮结果，不需要也不得人工删除 /run/nbd-monitor。对于 Native 异常，仍由管理员审核真实 Release 与外部安全条件，不适用 Managed Unlock。

### 切换目标

先完成第 9 节，核对旧轮；若旧轮异常或未知，先按本节重新使用的审核要求处理，不能通过更换映射规避未解决的旧保护。在安全空闲状态编辑 /etc/nbdtab，按管理员分配修改 host、port、export，重新 report/start。同一客户端安装 Core 后不能直接改为 Native 映射。切换 Native 与 Managed 应选择各自独立客户端实例。没有正式在线升级/回退流程。

### 计划关机或重启客户端

先正常退出应用、卸载并显式 stop nbd@DEVICE，核对 final 与设备，然后关机。不要假设通用 shutdown 的所有顺序和通信窗口已经完全验收。对 NFS root、iSCSI、容器存储、autofs、fstab 等有特殊依赖的环境，须由管理员单独设计挂载依赖；不要为了自动连接盲目 enable 原生 unit、修改全局 network-online 或增加强制断开动作。

## 12. 故障诊断

| 现象 | 可能的含义/处理 |
|---|---|
| device_not_confirmed_free | 本地设备状态不满足准入，核对 pid/size/holders/挂载；不强行 detach |
| invalid_config / invalid_nbdtab | 检查 client_id、固定 11120、设备唯一条目及允许选项 |
| admission_denied=not_published | 管理员未发布、模式不匹配、保护或运行发布不完整 |
| admission_denied=export_mismatch | 数据端口或导出名不一致 |
| admission_denied=unavailable / session_used | 资源已有归属、保护、旧 Session；请管理员审核 |
| admission_timeout / control_timeout / control_error | 检查数据路由及控制连通，等待业务正常收口，不盲目重复 |
| NBD Negotiation 失败 | 检查服务端发布、端口、export 与实际预约是否有效 |
| server_exit_unconfirmed | 服务端原生事实未确认，客户端 detach 成功仍属业务失败 |
| close_timeout | Close/Confirm 未在有效期限内完成；可能 Blocked |
| run_mismatch / invalid_session | 身份证据冲突，保留现场，不能自行重放 |
| heartbeat_degraded / Gap | 观察异常；核对 Observer、控制网络和服务端记录，不直接停止 Core |

不通过直接探测数据端口的裸 TCP connect 判断健康：socket activation 可能触发一次实际导出尝试。优先 report 和管理员侧只读 show、ss、Journal。控制端口连通也不是资源授权证明。

现场采集（不修改配置、状态）：

    DEV=nbd0
    date -Is
    hostname
    ip route get 172.19.19.38
    sudo cat /etc/nbdtab
    systemctl cat "nbd@$DEV.service"
    systemctl status "nbd@$DEV.service" --no-pager -l
    systemctl show "nbd@$DEV.service" \
      -p InvocationID -p ActiveState -p SubState -p Result -p ExecStop -p ExecStopPost
    lsblk -o NAME,SIZE,FSTYPE,MOUNTPOINTS "/dev/$DEV"
    sudo journalctl -b -u "nbd@$DEV.service" --no-pager -n 100
    sudo journalctl -b -u "nbd-monitor@$DEV.service" --no-pager -n 100

Managed 另采集：

    sudo ls -la "/run/nbd-monitor/$DEV"
    sudo cat "/run/nbd-monitor/$DEV/context"
    sudo cat "/run/nbd-monitor/$DEV/stopped"
    sudo cat "/run/nbd-monitor/$DEV/final"
    sudo /usr/local/libexec/nbd-monitor report "$DEV"

文件缺失也是证据，不要补造。report 失败可记录 stderr/退出码，仍不得自动重连。向管理员提交时间、数据端口、Native Invocation、Session、Run、原生 device 状态、final 与对应 Journal，区分当前轮和历史轮。异常或结果未知时停止上层使用，保持不重连（包括自动连接/挂载），配合管理员核对旧客户端已断开及外部写入者；不要自行执行服务端管理命令。管理员明确批准后按 §11 建立新轮，并继续保存原失败证据。

## 13. 客户端文件与命令索引

| 文件/目录 | 用途 |
|---|---|
| /etc/nbdtab | 原生设备映射（用户配置） |
| /etc/nbd-monitor.conf | Managed 全局 client_id 与控制端口（用户配置） |
| /usr/local/libexec/nbd-monitor | Core / Observer / report 实现 |
| /etc/systemd/system/nbd@.service.d/monitor.conf | Core 钩子 |
| /etc/systemd/system/nbd@.service.d/timeout.conf | 原生启动/停止外层期限 |
| /etc/systemd/system/nbd-monitor@.service | 可选 Observer |
| /run/nbd-monitor/DEVICE/context | 当前 Native Invocation、Session 与连接上下文 |
| /run/nbd-monitor/DEVICE/online、stopping、closing | 本轮标记 |
| /run/nbd-monitor/DEVICE/stopped | 原生退出事实 |
| /run/nbd-monitor/DEVICE/final | 最近写入的业务终态 |
| /run/nbd-monitor/DEVICE/binding.NATIVE_INVOCATION | 可选可信 Run 快照 |

这些运行期文件不可手工修改、删除或伪造；/run 在重启后可能消失，重要证据须提前保留到外部审计位置。不是通过文件存在与否就能确定当前轮的状态。用户日常只使用：

    /usr/local/libexec/nbd-monitor --version
    /usr/local/libexec/nbd-monitor --help
    sudo /usr/local/libexec/nbd-monitor report nbd0

其余 run/admit/observe-start/finalize 是 systemd 内部入口。不存在客户端 unlock、自动修复保护或手工 confirm 的日常用户命令。

## 14. 一页日常操作

前提：已正确部署客户端、管理员已 Publish、/etc/nbdtab 正确且设备空闲。Managed 先 report（若 unavailable 则先审核）：

    sudo /usr/local/libexec/nbd-monitor report nbd0
    sudo systemctl start nbd@nbd0.service
    lsblk -f /dev/nbd0

确认设备内容后正常挂载和使用；如安排 Observer，独立 start nbd-monitor@nbd0.service。退出前先停止使用、正常卸载并检查上层引用：

    sudo umount /mnt/nbd-lab
    lsblk -o NAME,SIZE,MOUNTPOINTS /dev/nbd0

Managed 保存本轮身份，然后：

    sudo systemctl stop nbd@nbd0.service
    lsblk /dev/nbd0
    sudo nl -ba /run/nbd-monitor/nbd0/final

Native 跳过 report 和 final，另核对服务端 Release；无文件系统挂载的场景跳过 umount，但仍需关闭全部使用者。正常退出须有同轮真实正常结果；异常立即保留证据、停止重连，待管理员审核并明确批准后按 §11 重新准入。任何时候不得以 Observer healthy、systemctl stop 返回 0、0B、重启或手工修改档案替代业务裁定。

生产使用与升级仍须取得适用 E3 和正式批准；管理员职责、合法静态窗口和持久保护见 [服务端管理员手册](SERVER-ADMIN-MANUAL.md)。
