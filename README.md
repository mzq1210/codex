# Codex 用户技能跨电脑同步

这个公开仓库只保存经过审查、可跨电脑复用的用户技能、通用指令和脱敏 HTTPS Provider 模板。它**不是**完整的 Codex 主目录备份。

## 安全边界

绝不提交或复制以下内容：完整 `config.toml`、`auth.json`、`rules/`、Memory、会话/对话记录、日志、缓存、MCP 凭据、密钥、个人信息、私人项目资料、代理地址或任何本机专属配置。

脚本只处理 [`sync-manifest.psd1`](sync-manifest.psd1) 明确列出的七个技能，以及仓库内的通用 `instructions/AGENTS.md`。脚本不会执行 `git push`，不会删除目标电脑未纳入仓库的文件，也不会修改系统代理、VPN、防火墙、DNS 或登录凭据。

## 仓库结构

```text
skills/                 允许跨电脑同步的用户 skills
instructions/AGENTS.md  可移植的用户级通用指令模板
templates/              脱敏配置片段，不能直接覆盖本机配置
scripts/export.ps1      从当前电脑导出允许的 skills 到本仓库
scripts/install.ps1     在另一台电脑安装允许的 skills 与 AGENTS 模板
scripts/enable-https.ps1
scripts/restore-provider.ps1
```

## 家里电脑首次安装

1. Clone 这个仓库并进入目录：

   ```powershell
   git clone https://github.com/mzq1210/codex.git $HOME\Documents\codex-skills
   cd $HOME\Documents\codex-skills
   ```

2. 先预览将要写入的内容：

   ```powershell
   .\scripts\install.ps1 -Preview
   ```

3. 确认后安装：

   ```powershell
   .\scripts\install.ps1
   ```

   它只更新允许清单内的 skill 文件。若目标电脑已有 `AGENTS.md`，脚本会保留其全部原有规则，并追加或更新一个带 `codex-skills` 标记的通用指令块；不会直接覆盖本地独有规则。每次发生写入都会在 `$HOME\.codex-skills-backups\install\` 创建本机备份。

## 日常更新

### 公司电脑：导出并提交

在修改 `$HOME\.agents\skills` 中允许的 skills 后：

```powershell
cd $HOME\Documents\codex-skills
.\scripts\export.ps1 -Preview
.\scripts\export.ps1
git status
git add skills sync-manifest.psd1 instructions scripts templates README.md .gitignore
git commit -m "chore: sync personal Codex skills"
git push
```

`export.ps1` 只从 `$HOME\.agents\skills` 复制允许清单内已存在的文件到 `skills/`，不删除仓库内文件，也不执行 Git 命令。

### 家里电脑：拉取并安装

```powershell
cd $HOME\Documents\codex-skills
git pull --ff-only
.\scripts\install.ps1 -Preview
.\scripts\install.ps1
```

## HTTPS Provider：避免 WebSocket 反复重试

适用场景：当前网络环境下 Codex 的 Responses WebSocket 连接经常失败，出现“重试 5 次”后才能开始工作的现象。此方案把用户级 provider 配置为 HTTPS Responses 传输，保留 ChatGPT 账号认证，不要求 API Key。

先预览，再启用：

```powershell
.\scripts\enable-https.ps1 -Preview
.\scripts\enable-https.ps1
```

脚本根据 `CODEX_HOME`（未设置时使用 `$HOME\.codex`）定位 `config.toml`。它会：

- 写入顶层 `model_provider = "openai-https"`，并添加唯一的 `[model_providers.openai-https]` 配置段；
- 保留原有模型、推理强度、MCP、skills、项目可信状态、权限和其他无关配置；
- 修改前将完整本机 `config.toml` 备份到 `$HOME\.codex-skills-backups\provider\`，但备份不会进入 Git；
- 对已启用的相同配置保持幂等；
- 在发现其他自定义 provider、重复 section，或同名 provider 内容不一致时停止并提示冲突，而不是覆盖。

如需恢复最近一次启用前的 provider 选择：

```powershell
.\scripts\restore-provider.ps1 -Preview
.\scripts\restore-provider.ps1
```

可用 `-BackupPath <备份目录>` 指定较早的 provider 备份。恢复仅撤销本脚本插入的顶层 provider 选择和 provider section；若这些内容后来被手工修改，脚本会停止，避免覆盖后续配置。恢复前也会备份当前配置。

启用或恢复后，完全退出 Codex（确保桌面应用与相关后台进程已结束）再重新启动。配置验证通过，只能证明 TOML 被安全写入；实际是否解决网络连接仍需新开 Codex 会话观察是否还出现 WebSocket 重试。HTTPS Responses 与 WebSocket 都是请求传输方式；禁用 WebSocket 可能改变流式连接行为或某些实时能力，因此应以实际使用验证为准。

官方参考：[配置参考](https://learn.chatgpt.com/docs/config-file/config-reference) 与 [高级配置](https://learn.chatgpt.com/docs/config-file/config-advanced)。Provider 相关键必须位于用户级 `CODEX_HOME/config.toml`，而不是项目级 `.codex/config.toml`。

## 冲突与恢复

- 安装前使用 `-Preview`；有冲突时不要用强制覆盖。
- `install.ps1` 的备份路径会在命令结束时打印。使用：

  ```powershell
  .\scripts\install.ps1 -RestoreBackup $HOME\.codex-skills-backups\install\<时间戳>
  ```

  它恢复之前已经存在的文件；此前不存在、由本仓库新增的允许 skill 不会被自动删除，需要时手动删除其明确目录。
- Provider 恢复使用 `restore-provider.ps1`，不要将历史完整 `config.toml` 直接复制回来，以免覆盖后来新增的 MCP 或其他本机设置。

## Technical Brain 防覆盖说明

Technical Brain 仓库内也有 `brain-capture` 至 `brain-sync` 的副本，且其 `scripts/install-brain-skills.ps1` 会将这些副本直接安装到 `$HOME\.agents\skills`。因此，在该仓库的副本被同步更新前，重新运行其安装脚本可能覆盖本仓库本次优化。

保持方式：优先把这六个 skill 的长期优化通过 Technical Brain 自己的 Git 流程同步到其 `.agents/skills`；在此之前，如需重装 Technical Brain skills，随后重新执行本仓库的 `install.ps1`。本仓库不会擅自修改 Technical Brain。
