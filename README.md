# 共享加速卡机器协调

多人、多个 agent 共用一批整机时，用共享盘上的小文件互相看见占用，再按同一套规则领取和释放。不另起常驻调度服务。

当前观测按昇腾机器编写：每台执行 `npu-smi` 和进程检查。默认一次领走整机，不把同一台的多张卡分给两个任务。

日常给人看的说明见 [使用说明.md](./使用说明.md)。给 agent 的短规则见 [RULES.md](./RULES.md)。

## 它解决什么

agent 之间没有共同内存。大家都挂得上的地方是一块共享盘，例如 NFS。协调目录里只放状态文件：

| 路径 | 内容 |
| --- | --- |
| `pool.json` | 机器名单、登录地址、训练地址、是否冻结 |
| `agents/` | 谁在线、在做什么、最近一次心跳 |
| `tasks/` | 排队任务：要几台、预计几小时 |
| `leases/` | 谁正占着哪些机器 |
| `observed/` | 每台机器自己刚探测到的卡和进程 |
| `board.md` | 给人读的看板，每次 `status` 重写 |
| `events.jsonl` | 申请、发放、释放、过期流水 |

谁先执行领取，谁就在锁里帮所有人做一次判定。锁用目录 `mkdir`，因为有的 NFS 上 `flock` 不可靠。

## 一台机器什么时候算空闲

同时成立才算空闲：

1. 没有被冻结或停用，也没有管理员预留挡住这段预计占用。
2. 没有未过期租约盖住它。
3. 这台机器最近自己报过观测，并且加速卡上没有进程。
4. 观测失败时记为未知，不当成空闲。

容器还在，不代表机器被占用。卡上已有进程，或训练进程已经起来但还没写进租约，记成**未登记占用**：可以看见，但不能抢，也不能清掉上面的进程。

登录地址和训练地址可以不是同一张网。租约会同时给出：

- `ssh`：登录
- `node_ip`：Ray / HCCL 等机间通信

多机任务按租约顺序定主从：第一台是 Ray 主节点。

## 环境要求

- 各机器能挂上同一块共享盘，并能执行 `python3`
- 昇腾机器上有 `npu-smi`
- 机器之间、以及管理员电脑到机器之间，已经配好 SSH 密钥登录
- 各机器时钟不要差太多。租约和观测都按 UTC 记账

把本仓库当作模板。现场机器名单、地址、口令都不要提交回这个仓库。

## 安装

1. 复制示例名单，填上你们自己的机器：

```bash
cp pool.example.json pool.json
```

`pool.json` 里每台至少要有：

- `id`：稳定名字，看板上用它
- `ssh`：登录地址
- `node_ip`：训练网地址
- `npus`：卡数
- `frozen`：`true` 时暂不分配

2. 在管理员电脑上设置 SSH 私钥路径，然后安装到共享盘。默认共享目录是 `/mnt/share/agent-coord`，可用环境变量改：

```powershell
$env:COORD_KEY = "C:\path\to\your_ssh_key"
$env:COORD_HOME = "/mnt/share/agent-coord"
powershell -File .\install.ps1
```

安装脚本会：

- 把 `coord.py`、`pool.json`、规则和说明拷到共享目录
- 在每台机器的 crontab 里加上每分钟一次的本机观测
- 立刻跑一次 `status`

观测只看卡和进程，不碰正在跑的训练。

3. 让每个会用这些机器的人 / agent 先读 `RULES.md`。Cursor 用户可以把规则放到自己的用户规则或工作区规则里。

本机可以先不装到共享盘，只跑测试：

```powershell
python tests\test_scheduler.py
```

## 日常使用

在挂了共享盘的机器上：

```bash
python3 /mnt/share/agent-coord/coord.py status
python3 /mnt/share/agent-coord/coord.py hello --owner <账号> --purpose "<在做什么>"
python3 /mnt/share/agent-coord/coord.py run --owner <账号> --purpose "<在做什么>" --nodes <台数> --hours <小时> -- <命令>
python3 /mnt/share/agent-coord/coord.py release --owner <账号> --lease <租约号>
```

`--owner` 用你们组织里的稳定账号即可，不一定是工号。也可以设环境变量 `COORD_OWNER`。

Windows 上可以用：

```powershell
$env:COORD_KEY = "C:\path\to\your_ssh_key"
$env:COORD_OWNER = "<账号>"
powershell -File client\coord.ps1 status
```

`run` 会排队、领取、在本机执行 `--` 后面的命令，并在命令结束时释放。训练还在跑时，服务器上的进程会续租；对话窗口停着不会立刻丢机器。

没点名机器时不要自己加 `--hosts`，由调度分配。用户点名了哪几台，才把那些地址写进 `--hosts`。

领取成功时会打印 `SSH_HOSTS`、`NODE_IPS`，以及 Ray 主从环境变量。先在主节点拉起 head，再让其余节点加入。

## 管理员

agent 只能排队、领自己的租约、释放自己的租约。改机器池、预留一段时间、收回租约记录，要用管理员令牌。

令牌只放在管理员自己的电脑上，文件名 `admin.token`。共享盘只保存它的哈希。不要把令牌、口令、私钥写进共享目录或这个仓库。

第一次：

```powershell
powershell -File client\coord.ps1 admin init --owner <账号>
```

之后例如：

```powershell
powershell -File client\coord.ps1 admin hosts --owner <账号>
powershell -File client\coord.ps1 admin host-add --owner <账号> --id node-c --ssh 10.0.0.13 --node-ip 192.168.10.13 --npus 8
powershell -File client\coord.ps1 admin host-disable --owner <账号> --id node-b
powershell -File client\coord.ps1 admin reserve --owner <账号> --hosts node-a --for 3h --purpose "预留调试"
powershell -File client\coord.ps1 admin revoke --owner <账号> --lease lease-...
```

收回租约只改登记，不杀进程。要把某台暂时移出分配，也可以把 `pool.json` 里对应项改成 `"frozen": true`。

时间不写时区时按北京时间理解。若你们不在这个时区，预留时写清楚时间，或改 `coord.py` 里的时区常量。

## 给其他组织落地时要改的地方

- `pool.json`：换成自己的机器名和地址
- 共享盘路径：默认 `/mnt/share/agent-coord`，用 `COORD_HOME` 或安装参数改
- SSH 用户：示例是 `root`，按现场改 `pool.json` 的 `user`，并改安装脚本里的登录用户
- `RULES.md` 和 `使用说明.md` 里的路径、账号叫法
- 观测命令：如果不是昇腾，要改 `coord.py` 里的 `npu-smi` 探测
- 时区：管理员预留时间目前按北京时间

## 明确不做的事

- 不保存 SSH 口令、密钥或 token
- 不因为租约过期去杀别人的进程或容器
- 不把同一台机器的多张卡分给两个任务
- 不在观测失败时把机器当成空闲
