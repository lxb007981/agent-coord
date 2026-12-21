# 多agent协同管理机器

## 共享机器使用说明

一套程序、共享盘上的几张表、各人的 agent：谁占着哪台都写在表里，agent 按表领取。短规则见同目录 RULES.md。

可用机器资源和登录方式，默认哪台空闲就用哪台。建议每台都备好环境，减少排队时长。如果要用特定机器，直接跟 agent 说即可。

给 agent 留一句：* 用到这些机器时先读 <管理目录>/agent-coord/RULES.md 并遵守，工号是 <工号>。* 任务用自然语言说即可。

看占用时，跑下面这条指令（最好在每台机器上都跑一遍，否则其他机器的状态如果过期，可能会显示为未知）：

`python3 <管理目录>/agent-coord/coord.py status`

要把某台暂时移出分配，改 `<管理目录>/agent-coord/pool.json` 里的 `"frozen": true`。

## 使用

下载本仓库，在共享盘上建 `<管理目录>/agent-coord/`，把文件放进去。不要用别人已经在用的目录。之后在挂了这块盘的机器上，用 `<管理目录>/agent-coord/coord.py`。

管理员要加减机器时，让 agent 按项目里的 skill 处理。

## 领机器

在挂了共享盘的机器上：

```bash
python3 <管理目录>/agent-coord/coord.py hello --owner <工号> --purpose "<在做什么>"
python3 <管理目录>/agent-coord/coord.py run --owner <工号> --purpose "<在做什么>" --nodes <台数> --hours <小时> -- <命令>
python3 <管理目录>/agent-coord/coord.py release --owner <工号> --lease <租约号>
```

没拿到租约不要启动训练。不要改 `coord.py`、`RULES.md`、`pool.json`，不要把口令写进这个目录。
