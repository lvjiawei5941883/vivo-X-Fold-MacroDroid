---
AIGC:
    Label: "1"
    ContentProducer: 001191440300708461136T1XGW3
    ProduceID: df2137ecd308cea12d0c65b15c795ba6_3a7ae298f12e11f1b78a525400de85a5
    ReservedCode1: KxHoZaeSqclmjv/kmekskcKAukKXhrdYtyRlACCCVknTQQLQ+Z734+lYbo7dNx0GYVuADyGlc2BerN/72E/rqSAwdhhIer1iX+kLdjdvhJ6Kqh2n9STCTVNAA0H0pulRE2GoEfYop+WDteWDtyqTfma67mz8zaGIriPoXlBVHN+BPQVbPtdV9T5v46U=
    ContentPropagator: 001191440300708461136T1XGW3
    PropagateID: df2137ecd308cea12d0c65b15c795ba6_3a7ae298f12e11f1b78a525400de85a5
    ReservedCode2: KxHoZaeSqclmjv/kmekskcKAukKXhrdYtyRlACCCVknTQQLQ+Z734+lYbo7dNx0GYVuADyGlc2BerN/72E/rqSAwdhhIer1iX+kLdjdvhJ6Kqh2n9STCTVNAA0H0pulRE2GoEfYop+WDteWDtyqTfma67mz8zaGIriPoXlBVHN+BPQVbPtdV9T5v46U=
---

# hdmi_autoconfirm.sh 维护手册（给未来的自己 / 给 AI）

> 面向"改代码、修 bug、排查故障"场景。日常使用看《hdmi_autoconfirm_使用说明.md》。
> 本文最后更新：2026-12-06，对应脚本版本 v3.2（152 行，5466 B）。

---

## 0. 三十秒速览

| 项 | 值 |
| --- | --- |
| 干什么 | 检测到「镜像到显示屏」确认弹窗，按节点真实 bounds 中心点击，完成投屏确认 |
| 跑在哪 | vivo X Fold（无实体主屏）Android 15，KSU root |
| 怎么自启 | `/data/adb/service.d/hdmi_autoconfirm.sh`（KSU 开机执行） |
| 怎么认弹窗 | 只认 `com.android.systemui:id/enable_display` 节点，绝不点固定坐标 |
| 怎么省电 | 常态 3 秒读一次 sysfs；只在开机 / 热插拔时开检测窗口 |
| 本地正本 | `output\hdmi_autoconfirm.sh`（md5 `e3ff29a21c97e5304073d591127fa034`） |
| 日志 | `/data/local/tmp/hdmi_autoconfirm.log` |

---

## 1. 当前状态快照（2026-12-06 12:30）

写这份文档时的设备与上下文，未来排查时先核对是否还对得上：

| 项 | 值 |
| --- | --- |
| 设备 | vivo X Fold，`V2178A` / `PD2178`，Android 15，构建 `PD2178B_A_15.3.14.1.W10` |
| 特殊条件 | **无实体主屏**，靠外接便携屏 + 投屏操作 |
| root | KSU（`ksud 3.3.1-50-g64833c00_vivo`，`su -c id` → `uid=0 u:r:ksu:s0`） |
| BL 状态 | **未解锁**：`ro.boot.flash.locked=1`、`device_state=locked`、`verifiedbootstate=green`、`veritymode=enforcing` |
| devinfo | 实机 dump 为原厂未解锁态：`0x0D=0x00`（is_unlocked）、`0x0E=0x00`（is_unlock_critical）、`0x0F=0x01`，magic `ANDROID-BOOT!` 正常，整块仅 15 个非零字节 |
| adb | 无线调试，端口会随重启变化，本次为 `192.168.123.124:38005`（早期曾为 5555） |
| adb 工具 | `G:\platform-tools\adb.exe` |
| 系统更新 | 用户已接受停更，不为更新冒险 |
| 回滚底牌 | 9008 全量包 `E:\下载\vivoxfold\9008\PD2178_A_15.3.8.2.W10...zip` |

**用户红线（不可违反）**：清数据、卡 rec、真正刷分区、回刷 devinfo、刷 vgc/vbmeta 都必须先报备并等明确确认。

---

## 2. 脚本要解决的问题

外接 HDMI/DP 屏时，systemui 会弹「要镜像到什么显示屏？」的确认弹窗，弹出节点 id 为 `com.android.systemui:id/enable_display`。

普通设备点一下就行；这台设备**没有主屏**，用户只能通过投屏看画面 —— 而投屏本身要先过这个弹窗。死锁。

脚本的作用就是在弹窗出现时替用户点掉它。

---

## 3. 设计取舍（为什么长这样，别轻易改）

### 3.1 为什么不用固定坐标

早期用过固定坐标点击，实测不可靠：分辨率变了（`wm size` 有 override，曾见 `Physical 1916x2160` / `Override 2000x3000`）、换一个外接屏就全错，还可能点错地方。

**结论**：只能 `uiautomator dump` 拿实时 `bounds`，算中心点再 `input tap`。没有节点就绝不点击。

### 3.2 为什么不做周期性 dump

`uiautomator dump` 会拉起 UiAutomation，比较重，且周期执行会导致反复亮屏 —— 用户明确要求"能正常息屏、别为了找弹窗把屏幕点亮"，而且担心耗电。

**结论**：常态只读 sysfs（`/sys/class/drm/card0-DP-*/status`，纯文件读，零开销、不亮屏），只在两种时机进检测窗口：脚本启动一次、热插拔变化一次。

### 3.3 为什么命中后才亮屏

v3.1 起把 `input keyevent 224` 挪到"命中节点之后"执行。之前版本在窗口开始就亮屏，结果无弹窗也把屏幕点亮，直接违背息屏诉求。

**结论**：`try_confirm()` 里先 dump → 确认找到节点 → 若 `screen_on` 为假才 `keyevent 224` → 再 `input tap`。

---

## 4. 代码结构逐段说明

脚本整体 152 行，分七段。

### 4.1 头部注释（1~21 行）
写的是版本变更摘要，**改逻辑时同步改这里**，未来 diff 靠它。

### 4.2 环境变量导出（23~32 行）
```
export PATH=/system/bin:/system/xbin:/vendor/bin:/debug_ramdisk
export ANDROID_ROOT=/system
export ANDROID_DATA=/data
export ANDROID_STORAGE=/storage
export ANDROID_ART_ROOT=/apex/com.android.art      # 缺了 dump 静默失败
export ANDROID_I18N_ROOT=/apex/com.android.i18n    # 缺了 dump 静默失败
export ANDROID_TZDATA_ROOT=/apex/com.android.tzdata # 缺了 dump 静默失败
export HOME=/data/local/tmp
SCRIPT_VER=v3.2
```

**这是整份脚本最容易复发的一个坑**，详见 5.1。

### 4.3 常量区（34~39 行）
```
LOG=/data/local/tmp/hdmi_autoconfirm.log
XML=/data/local/tmp/hdmi_ui.xml
RID=com.android.systemui:id/enable_display
WIN_TRIES=15   # 窗口轮数
WIN_GAP=2      # 窗口内间隔秒
POLL=3         # 常态间隔秒
```

调参只动这三个数。窗口总时长 = `WIN_TRIES × WIN_GAP` ≈ 30 秒。

### 4.4 日志限长（43~46 行）
超过 200KB 时保留最后 500 行，防止长期运行把 `/data` 写满。

### 4.5 `hdmi_sig()`（49~57 行）
扫描 `/sys/class/drm/card0-DP-*/status` 和 `card0-HDMI-*/status`，拼成签名串，形如：

```
card0-DP-1=connected;
```

多通道时形如 `card0-DP-1=disconnected;card0-HDMI-A-1=connected;`。签名变化 = 热插拔。

本机实际只有 `card0-DP-1`，当前值 `connected`。

### 4.6 `screen_on()`（60~62 行）
`dumpsys power | grep -q 'mWakefulness=Awake'`。这是判断屏幕亮灭的唯一依据。

### 4.7 `try_confirm()`（65~97 行）
核心函数，返回三态：

| 返回 | 含义 |
| --- | --- |
| 0 | 命中节点并已点击 |
| 1 | 无弹窗 / 节点不可用（bounds 异常） |
| 2 | dump 失败 |

流程：
1. `uiautomator dump` 输出到 `$XML`，stderr 收进 `MSG` 便于记录失败原因
2. 文件非空 → grep 出含 `$RID` 的 `<node>` 行
3. sed 解析 `bounds="[x1,y1][x2,y2]"`
4. 校验 `x2>x1 && y2>y1`，否则记日志返回 1
5. 算中心点 `CX=(x1+x2)/2`、`CY=(y1+y2)/2`
6. **先记日志再点击**（日志里能看到 `hit ... -> tap x,y`，点击失败也留痕）
7. 若 `screen_on` 为假才 `keyevent 224`，`sleep 1`，然后 `input tap`

实机命中样本：
```
12:11:10 hit enable_display bounds=[1875,1855][2165,1975] -> tap 2020,1915
```

### 4.8 `window()`（100~128 行）
检测窗口，最多 `WIN_TRIES` 轮：

- 每轮调 `try_confirm`
- 返回 0 → 记 `window end (WHY) hit=1` 并结束
- 屏幕灭 → `MISS` 累加，连续 3 次无弹窗则 `window end (WHY) hit=0 (screen off, abort)` 提前放弃，避免摸黑空转 30 秒
- 跑满轮数 → `hit=0`

`WHY` 取值只有 `boot` 和 `hotplug`，日志靠它区分触发来源。

### 4.9 启动等待与两个入口（130~152 行）
- 等 `sys.boot_completed=1`，最多 200 次 × 2 秒
- 再 `sleep 10` 让 systemui 就绪
- 打 `=== start ($SCRIPT_VER, boot_completed=..., sig=[...]) ===`
- **开机窗口**：只有签名为 `*"=connected;"*` 才开窗口，没插屏直接 `boot skip window`
- **主循环**：每 `POLL` 秒读签名，变了进 hotplug 分支

注意主循环里有两个 `LAST=` 赋值：热插拔处理完后再读一次签名作为新基准，防止窗口期间状态又变导致误判。

---

## 5. 六个必须知道的坑

### 5.1 `uiautomator dump` 在 root service 环境静默失败（最坑）

**现场**：脚本通过 `service.d` 跑起来后一直 `dump failed`，但手工 `adb shell uiautomator dump` 正常。

**根因**：Android 15 上 `uiautomator dump` 依赖 ART/apex 相关的环境变量。精简的 service 环境里缺 `ANDROID_ART_ROOT`、`ANDROID_I18N_ROOT`、`ANDROID_TZDATA_ROOT`，进程会**退出码 0 但不产出 XML** —— 静默失败，最难查。

**修法**：脚本头部显式 export 这三个变量（4.2 节）。

**如何防止复发**：任何改动后，先看日志有没有出现 `dump failed`，不要只看退出码。

### 5.2 case 模式里的分号必须被引号包住

**现场**：写 `*=connected;*` 后 `sh -n` 报 `syntax error: unexpected ';'`。

**根因**：Android 的 sh 是 mksh，case 模式里的裸 `;` 会被当命令分隔符。

**修法**：写成 `*"=connected;"*`（或 `*=connected\;*`）。

### 5.3 裸 `*connected*` 会命中 `disconnected`

**现场**：v3.1 拔线和插线都开检测窗口，日志显示窗口是在 `connected -> disconnected` 时打开的。

**根因**：`disconnected` 字符串里包含 `connected` 子串，通配符匹配上了。

**修法**：v3.2 收紧为 `*"=connected;"*`。

**验证方法**：见 7.2 的 case 测试脚本，五种签名输入应给出 `WINDOW / SKIP / WINDOW / SKIP / SKIP`。

### 5.4 息屏时 dump 会返回 `null root node`

**现场**：
```
12:14:28 dump failed: ERROR: null root node returned by UiTestAutomationBridge.
12:14:32 dump failed: ERROR: null root node returned by UiTestAutomationBridge.
12:14:37 hit enable_display bounds=... -> tap 2020,1915
```

**根因**：屏幕灭时 UiAutomation 拿不到根节点。前两次失败、第三次成功，是因为插线动作让系统自动亮屏了。

**现状**：脚本没有"连续失败后主动亮屏"的兜底（用户在 v3.2 明确要求不加，怕多亮屏）。`window()` 里的 `MISS>=3` 逻辑是"屏幕灭且连续没弹窗就放弃"，属于止损，不是兜底。

**如果要加兜底**：在 `try_confirm` 返回 2 且连续 2 次后，发一次 `keyevent 224` 再重试。代价是每次热插拔可能多亮一次屏。改之前先问用户。

### 5.5 判断是谁点的：脚本还是 MacroDroid

用户曾装过 MacroDroid 做同样的事，两者会互相干扰，日志会"看起来成功"但实际不是脚本干的。

**识别方法**：MacroDroid 的点击记录在它的数据库里：
```
/data/data/com.arlosoft.macrodroid/databases/macroDroidDatabase
表 SystemLogEntry（列 timeStamp / logLevel / logText / macroId）
```
拿时间戳和脚本日志的 `hit ... -> tap` 对齐。同秒出现两条即两者都在点。

**现状**：用户已关闭 MacroDroid，脚本独立工作（已两次拔插验证）。

### 5.6 `/system/bin/sh` 与参数引号

通过 PowerShell 调 `adb shell` 时，双引号里的 `$?` 会被 PowerShell 展开成 `True/False`，看起来像脚本返回码。**验证返回码时用单引号包裹整条 adb 参数**，或改用 `&& echo OK || echo FAIL` 形式。

---

## 6. 改代码的标准流程（SOP）

```
1. 改本地正本
   output\hdmi_autoconfirm.sh
   （改完记得同步 SCRIPT_VER 和头部注释）

2. 推到设备临时路径
   adb push hdmi_autoconfirm.sh /data/local/tmp/hdmi_new.sh

3. 语法自检（必须通过）
   adb shell "su -c 'sh -n /data/local/tmp/hdmi_new.sh && echo SYNTAX_OK'"

4. 覆盖安装并校权限
   adb shell "su -c 'cp /data/local/tmp/hdmi_new.sh /data/adb/service.d/hdmi_autoconfirm.sh'"
   adb shell "su -c 'chmod 755 /data/adb/service.d/hdmi_autoconfirm.sh'"
   adb shell "su -c 'chown root:root /data/adb/service.d/hdmi_autoconfirm.sh'"

5. 比对 md5（本地 vs 设备，必须一致）
   本地：Get-FileHash ... -Algorithm MD5
   设备：adb shell "su -c 'md5sum /data/adb/service.d/hdmi_autoconfirm.sh'"

6. 重启进程（旧实例不会自动加载新代码）
   adb shell "su -c 'pkill -f hdmi_autoconfirm.sh'"
   adb shell "su -c 'nohup sh /data/adb/service.d/hdmi_autoconfirm.sh >/dev/null 2>&1 &'"

7. 看日志确认新版本起来了
   adb shell "su -c 'tail -n 20 /data/local/tmp/hdmi_autoconfirm.log'"
   必须看到 === start (vX.Y, ...) ===
```

**注意**：`pkill` 之后 `pgrep` 看到两个 PID 是正常的（nohup 的 sh 和脚本本体各一个）。

---

## 7. 测试与验证方法

### 7.1 静默性验证（改完省电逻辑必做）

窗口结束后，隔 60 秒看日志行数是否不变：

```
adb shell "su -c 'wc -l < /data/local/tmp/hdmi_autoconfirm.log'"
sleep 60
adb shell "su -c 'wc -l < /data/local/tmp/hdmi_autoconfirm.log'"
```

行数相同 = 没在周期轮询。同时日志里不应出现 `light up` 或 `keyevent`。

### 7.2 签名匹配单测（改 case 逻辑必做）

用真实格式字符串跑一遍分支判断，不碰硬件：

```sh
t() { case "$1" in *"=connected;"*) echo "[$1] -> WINDOW" ;; *) echo "[$1] -> SKIP" ;; esac; }
t "card0-DP-1=connected;"
t "card0-DP-1=disconnected;"
t "card0-DP-1=disconnected;card0-HDMI-A-1=connected;"
t "card0-DP-1=disconnected;card0-HDMI-A-1=disconnected;"
t ""
```

期望输出：
```
[card0-DP-1=connected;] -> WINDOW
[card0-DP-1=disconnected;] -> SKIP
[card0-DP-1=disconnected;card0-HDMI-A-1=connected;] -> WINDOW
[card0-DP-1=disconnected;card0-HDMI-A-1=disconnected;] -> SKIP
[] -> SKIP
```

### 7.3 端到端验证（真拔插）

1. 确认弹窗当前不存在：`uiautomator dump` 后 grep，`enable_display` 应为 0
2. 拔掉外接屏，等待 ≥5 秒
3. 插回外接屏
4. 看日志应出现 `hit enable_display ... -> tap x,y` 和 `window end (hotplug) hit=1`
5. 再 grep 一次 UI，`enable_display` 应变为 0（说明点击生效）

**v3.2 预期差异**：拔线时（`-> disconnected`）应**不再**出现 `window start (hotplug)`，只有插回时才开窗。

---

## 8. 日志判读表

| 日志行 | 含义 | 需不需要处理 |
| --- | --- | --- |
| `=== start (vX.Y, boot_completed=1, sig=[...]) ===` | 脚本启动，带版本号 | 核对版本号是否是刚部署的 |
| `window start (boot)` | 开机窗口 | 正常 |
| `window start (hotplug)` | 热插拔窗口 | 正常，且应只在插入时出现 |
| `hit enable_display bounds=[..] -> tap x,y` | 成功命中并点击 | 正常 |
| `no popup` | 本轮没找到弹窗 | 正常 |
| `dump failed: ...` | 界面抓取失败（多为息屏） | 频繁出现查 5.1 / 5.4 |
| `node found but unusable bounds: ...` | 找到节点但 bounds 非法 | 异常，贴日志分析 |
| `window end (WHY) hit=1` | 窗口内成功点击 | 正常 |
| `window end (WHY) hit=0` | 跑满 30 秒没命中 | 若弹窗曾出现则是漏检 |
| `window end (WHY) hit=0 (screen off, abort)` | 屏幕灭且无弹窗，主动放弃 | 正常止损 |
| `boot skip window: hdmi not connected` | 开机时没插屏 | 正常 |
| `hdmi change: [A] -> [B]` | 通道状态变化 | 正常 |

---

## 9. 已知限制与 TODO

### 限制

1. **只在开机与热插拔两个时机检测**。如果弹窗在某些异常场景下出现而没伴随热插拔（例如系统自身重载 systemui），不会被捕捉。
2. **息屏时无主动亮屏兜底**（用户明确不要）。依赖系统插线时自动亮屏。
3. **无单实例锁**。如果同时存在两个拉起路径（KSU `service.d` + init service），会有两个实例同时 dump 和 tap，可能重复点击。目前只有 KSU 一条路径，所以还没暴露。
4. **通道名硬编码为 `card0-DP-*` / `card0-HDMI-*`**。换机型要改 `hdmi_sig()`。
5. **依赖 systemui 的 `enable_display` 资源 id**。vivo 改 UI 或系统大版本升级后可能变，属于会随 OTA 失效的脆弱点。

### TODO（按优先级）

- [ ] 加单实例锁（pid 文件或 flock），为将来"KSU + init 双路径"铺路
- [ ] 若用户改主意，加"连续 dump 失败 2 次后主动亮屏一次"的兜底
- [ ] 把 `RID` 做成可配置项，多机型复用

---

## 10. 版本历史

| 版本 | 时间 | 改动 | 结果 |
| --- | --- | --- | --- |
| v1 | 12-06 早 | 初版，service.d 后台轮询 dump | 一直 `dump failed`，不可用 |
| v2 | 12-06 11:59 | 补 ART/apex 三个环境变量；日志带版本号；记录 dump 失败原因 | dump 恢复正常，实测 `no popup` 不乱点 |
| v3 | 12-06 12:07 | 改为事件驱动：常态只读 sysfs，仅开机/热插拔开窗；窗口内不主动亮屏 | 静默验证通过：60 秒日志行数不变，无 keyevent |
| v3.1 | 12-06 12:11 | 窗口内改为命中后才亮屏；息屏且连续 3 轮无弹窗提前退出；开机窗口需 connected | 关闭 MacroDroid 后两次拔插均命中成功 |
| v3.2 | 12-06 12:18 | case 匹配收紧为 `*"=connected;"*`，修掉 `disconnected` 内含 `connected` 子串导致拔线误开窗 | 已部署，md5 `e3ff29a21c97e5304073d591127fa034` |

---

## 11. 关联链路（脚本之外的事，别忘了）

脚本能跑起来，靠的是 root。围绕它的整条链路和未完成的部分：

### 11.1 部署路径选择

| 路径 | 定义在哪 | 依赖 | 现状 |
| --- | --- | --- | --- |
| `/data/adb/service.d/hdmi_autoconfirm.sh` | KSU 开机机制 | KSU root + `/data` 未被清 | **在用** |
| init service `vgc_hdmi_confirm` | `/vendor/vgc/vgc.rc`（已构建进 `vgc_hdmi.img`） | vgc 分区被刷入 | 未刷，作废中 |

`vgc.rc` 里的 service 定义指向 `/data/vgc/hdmi_autoconfirm.sh`，脚本本体**不进镜像**（`/vendor/vgc` 是 erofs 只读 + dm-verity，改一次脚本就得重刷分区，不划算）。`/data/vgc` 目录实机已存在但为空。

### 11.2 已构建但未刷入的镜像

| 文件 | 大小 | 说明 |
| --- | --- | --- |
| `vgc_hdmi.img` | 348160 B | 基于实机 dump `vgc_live.img` 补丁 `/vgc/vgc.rc`（写入 407 B 的 init service 定义） |
| `vbmeta_vgc_noverity.img` | 65536 B | 原 vbmeta_vgc 的 flags 从 `0x0` 改 `0x3`，去掉 dm-verity |
| `boot_stock_adb_fixed.img` | 96 MiB | 改过 adb 的 boot，用于清数据后自救 |
| `devinfo_now.img` | 4096 B | 当前原厂 devinfo 完整备份，改动的回滚底牌 |

### 11.3 为什么卡住

`fastboot flash` 需要 bootloader 真解锁，实测四项全是锁定态。9008 EDL 是唯一剩下的写分区通道，但无屏设备进 EDL 要盲操作或短接。

### 11.4 清数据的死结（重要，别忘）

清 `/data` 会一并清掉：KSU root、`service.d` 脚本、adb 授权。而清数据后首次开机需要过开机导向 + 投屏确认，全靠屏幕。

唯一破法是：清数据后盲按进 fastboot（音量下 + 电源），刷入内置 adb 的 boot，靠 adb 远程过向导。**这个"盲按进 fastboot"从未验证过**，是整条解锁路线的唯一未知前提。验证方法：现在（不解锁、不清数据）`adb reboot bootloader` → `fastboot devices` 看能否识别 → `fastboot reboot`。零成本。

---

## 12. 排障速查

| 现象 | 先查什么 |
| --- | --- |
| 插屏没反应 | `pgrep -f hdmi_autoconfirm.sh` 有没有进程；日志最后几行；`getprop sys.boot_completed` 是否 1；`cat /sys/class/drm/card0-DP-1/status` |
| 日志一直 `dump failed` | 5.1 三个环境变量；屏幕是否灭着 |
| 日志有 `hit` 但弹窗没消失 | 点击坐标是否落在节点中心；分辨率是否变化（`wm size`）；是否有别的 App 覆盖在上层 |
| 两个 PID | 正常（nohup sh + 脚本本体） |
| 重启后没跑 | `/data/adb/service.d/` 文件是否还在、权限是否 755 root:root、KSU 是否正常 |
| 版本号不对 | 说明覆盖安装后没重启进程，旧实例还在跑旧代码 |
| 脚本和 MacroDroid 都在点 | 见 5.5 的数据库比对法 |
| adb 连不上 | 无线调试端口每次重启可能变，重新扫端口；`G:\platform-tools\adb.exe` |
*（内容由AI生成，仅供参考）*
