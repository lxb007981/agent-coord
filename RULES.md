# 共享机器

这些机器是多人共用的。先看占用，领到租约再开始，用完释放。

看板列出每台机器和状态。未知不要当成空闲。已冻结、未登记占用的机器不要用，也不要停上面的进程或容器。不要改 `pool.json`、`coord.py` 和这份规则。对这套协调有改进建议，写到同目录 `suggestions.md` 末尾，不要改已有内容。不要把口令、密钥、token 写进这个目录，登录用当前环境里已经配好的方式。

`hello` 用来登记，不领机器。排队就挂着 `run`，不要自己去睡；默认最多等 1 小时，不够就把 `--timeout` （秒）加大。只提交、没有接着领的任务不占机器。`--nodes` 是要几台整机，`--hours` 是预计占用；没人指定时按任务估算。用户点名了哪几台才加 `--hosts`，写 `node_ip` 或 `ssh`，多台用逗号隔开，顺序就是主从顺序。没点名就不要自己加 `--hosts`，机器由调度分配。预计时间给调度和看板用，到点不会停命令。`--` 后面放一条会跑到训练结束的命令，它在执行 `coord.py` 的这台机器上运行，结束才释放。已经领到租约、想交还时用 `release`。

领到的机器以租约顺序为准，写在 `SSH_HOSTS` 和 `NODE_IPS` 里，两者一一对应。第一台是 Ray 主节点：`RAY_HEAD` 是它的 `node_ip`，`RAY_HEAD_SSH` 是登录地址。其余是从节点，在 `RAY_WORKERS` 和 `RAY_WORKER_SSH` 里，顺序同样对应。这些值会打印出来，`run` 启动的命令也能从同名环境变量读到。先登录主节点启动 head，Ray 地址用 `RAY_HEAD`；再登录各从节点加入这个地址。不要另选主节点。`node_ip` 给 Ray / HCCL，`ssh` 只用来登录。

在挂了 `/mnt/share` 的机器上执行：

```bash
python3 /mnt/share/agent-coord/coord.py status
python3 /mnt/share/agent-coord/coord.py hello --owner <账号> --purpose "<在做什么>"
python3 /mnt/share/agent-coord/coord.py run --owner <账号> --purpose "<在做什么>" --nodes <台数> --hours <小时> -- <命令>
python3 /mnt/share/agent-coord/coord.py release --owner <账号> --lease <租约号>
```
