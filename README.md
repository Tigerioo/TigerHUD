# TigerHUD

> 国服《魔兽世界：无限》（*World of Warcraft: Forever*，Interface `16001` / Patch `1.60.1`）**零冲突、双形态六区动态战斗 HUD 与 WoWSims 27 专精内置循环插件**。

---

## 核心特色

1. **真正零冲突，全流派 UI 共存**
   - 彻底剔除动作条、小地图、聊天框、小队/团本、姓名板换肤——不触碰暴雪原生动作条/头像/角色页，与 **ElvUI、NDui、Cell、Plater、Bartender4、Dominos、Details、DBM、暴雪原生编辑模式** 100% 零冲突共存。
   - 内置 `ConflictGuard` 零冲突守卫：检测到 ElvUI / NDui / SUF 等单位框体插件时，首登自动切入 **极简纯监控（露露/WA 风格）** 并自动锁死原生头像隐藏桥接。

2. **双形态一键切换（`/thud mini` ↔ `/thud full`）**
   - **极简纯监控形态（露露 / Luxthos WA 职业 HUD 风格）**：隐藏冗余血条/施法条，将 1–6 区 + 紧凑资源条 + 双轨线性平砍条 + 连击段条/图腾条收拢为 `376px`（可调 `320–440px`）等高对齐的居中战斗块，支持鼠标穿透、整体缩放与脱战自动渐隐。
   - **完整铜金血球形态**：面向暴雪原生/轻插件玩家，提供 286px 玩家与目标铜金血条、110px 中心资源球、圆球环形平砍条、施法条与 ToT。

3. **27 专精官方 WoWSims 1.60.1 内置战斗循环**
   - 全 9 职业 27 专精循环规则逐一对齐官方 `wowsims/forever@97ea16a7`，开箱即用免导 WeakAuras 字符串。
   - 严格 6 信号防 CD 误亮机制 + 基于敌对姓名板的**自动多目标识别（`自` / `单` / `群2`）** + 极低 CPU 占用（纯事件驱动规则编译）。

4. **全动作条与宏快捷键反射**
   - 原生只读支持暴雪原生动作条、**ElvUI、Bartender4、Dominos、NDui**，并自动解包 `#showtooltip` / `/startattack` 宏绑定技能的快捷键文字。

5. **配置串分享与 `TigerUI` 一键迁移**
   - 支持带校验和的 `THUD1:...` 配置串导出与导入；`TigerUI` 老用户可一键只读导入已配置的 6 区槽位（不修改 `TigerUI` 数据）。

---

## 安装与常用命令

将仓库内的 `TigerHUD/` 文件夹复制或软链到：
`World of Warcraft/_forever_/Interface/AddOns/TigerHUD`

| 命令 | 说明 |
| :--- | :--- |
| `/thud` 或 `/tigerhud` | 打开 / 关闭 3 页精简配置中心（也可从 `Esc → 选项 → 插件 → TigerHUD` 进入） |
| `/thud mini` | 切换至「极简纯监控（露露/WA 风格）」形态 |
| `/thud full` | 切换至「完整铜金血球」形态 |
| `/thud layout` | 进入 / 退出网格对齐位置拖拽模式 |
| `/thud rot [auto\|st\|aoe\|debug]` | 切换循环多目标策略或输出 WoWSims 实时诊断 |
| `/thud swing test` | 脱战演示攻击计时条动画 |
| `/thud import` | 从 `TigerUI` 一键只读导入当前角色六区槽位 |
| `/thud diag` | 输出零冲突与模块健康自检报告 |

## 离线自动化测试

```bash
luajit tools/verify_addon.lua
```
