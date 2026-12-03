# agent-mcp-setup

给 Raft 里跑在 **Antigravity（反重力）** 上的 Agent 一键装两个 MCP 服务，让它们能操作主桌面和浏览器（Antigravity 的终端沙箱本身拿不到主桌面）。

| 服务 | 地址 | 能做什么 |
|---|---|---|
| Windows-MCP | `http://127.0.0.1:8765/mcp`（被占用自动顺延 8766…） | 截屏、点击、输入、快捷键、窗口/进程 |
| Playwright MCP | `http://127.0.0.1:8931/mcp` | 用 Edge 打开网页、点击、填表、截图 |

只监听本机，外部连不进来；两个都注册为“登录 Windows 时自动启动”的计划任务，后台运行不弹黑窗口。

## 安装（普通 PowerShell，不用管理员）

```powershell
irm https://raw.githubusercontent.com/cdh66666/agent-mcp-setup/main/install-mcp.ps1 | iex
```

脚本会：装 uv / Node（缺的话）→ 装 Windows-MCP 和 Playwright MCP → 建计划任务并启动 → 把两个地址合并写进 `~/.gemini/config/mcp_config.json`（原文件自动备份）→ 自检，两行都显示 `OK` 就成功。最后在 Raft 里重启本机的 Antigravity Agent。

## 卸载

```powershell
windows-mcp uninstall
Unregister-ScheduledTask playwright-mcp-server -Confirm:$false
```
