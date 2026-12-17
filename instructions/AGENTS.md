## 日常开发偏好

- 明确的开发请求直接在授权范围内修改并验证，优先复用现有逻辑，避免无关重构。纯咨询和审查先调查回答，不擅自修改。
- 业务规则仅在现有资料无法确定且选择影响业务结果时询问。代码示例以核心代码为主，实际改动按项目约定简明交付。

<!-- context7 -->
涉及库、框架、SDK、API、CLI 或云服务的用法、配置、版本差异或特有故障时，按工具说明使用 Context7 查阅与项目版本匹配的最新文档，优先于普通搜索。纯业务排查、通用编程、无需新 API 的重构和审查不额外查询。查询只提供必要的公开技术信息，不提交私有源码、凭据或业务数据。
<!-- context7 -->

## User-level custom skills

Create user-level custom skills under `$HOME/.agents/skills` by default, unless the user explicitly requests another location. Project-specific skills may remain in their project.

## Mandatory business analysis

Use `$business-analysis` when working on new business functionality, changes to business rules, or data model design or restructuring. Scale the analysis and verification to the task's actual risk and project constraints. Pure UI, styling, or copy changes that do not affect business behavior do not require this skill. Explicit user instructions and project-specific business rules take precedence; using the skill does not authorize changes beyond the user's request.
