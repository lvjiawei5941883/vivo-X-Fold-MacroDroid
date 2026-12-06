---
AIGC:
    Label: "1"
    ContentProducer: 001191440300708461136T1XGW3
    ProduceID: df2137ecd308cea12d0c65b15c795ba6_61389c5df12c11f1b78a525400de85a5
    ReservedCode1: a7knhen/xPRhGEC3F2fWkGMgRKbZb18cwvabsLX0UGXksM4rxPL7brhxDkHroMPr+0tPdeKEq6j09xn5hhdkXBTTWAD1dun49v1SuU7aikPmH8iZKqLT05z7zVcKRLAm8GBQRmozePd0ZfXdFMNu1KNIfzalNHfSC4kVqmHLscD0GDPOcsof7dx3S7w=
    ContentPropagator: 001191440300708461136T1XGW3
    PropagateID: df2137ecd308cea12d0c65b15c795ba6_61389c5df12c11f1b78a525400de85a5
    ReservedCode2: a7knhen/xPRhGEC3F2fWkGMgRKbZb18cwvabsLX0UGXksM4rxPL7brhxDkHroMPr+0tPdeKEq6j09xn5hhdkXBTTWAD1dun49v1SuU7aikPmH8iZKqLT05z7zVcKRLAm8GBQRmozePd0ZfXdFMNu1KNIfzalNHfSC4kVqmHLscD0GDPOcsof7dx3S7w=
---

# hdmi_autoconfirm.sh v3.2 使用说明

外接屏「镜像到显示屏」确认弹窗自动点击脚本（Android / vivo X Fold 这类无实体主屏设备适用）。

---

## 一、它解决什么问题

插上 HDMI/DP 便携屏时，系统会弹一个「要镜像到什么显示屏？」的确认弹窗。无实体屏的设备（内屏拆掉、只靠投屏操作）点不到它，卡住不动。

本脚本检测到弹窗节点 `com.android.systemui:id/enable_display` 后，动态读取该节点的 bounds 中心坐标并点击，完成确认。

**省电设计**：常态下每 3 秒只读一次 sysfs（不亮屏、不 dump），仅在两个时机进入检测窗口：

1. 脚本启动（开机）后一次；
2. 检测到 HDMI/DP 热插拔状态变化时。

**安全设计**：没命中弹窗节点绝不点击；屏幕本来是灭的且连续 3 轮没看到弹窗，直接放弃本次窗口（不会为了找不到弹窗而反复亮屏）。

---

## 二、v3.2 相对 v3.1 的改动

| 项 | v3.1 | v3.2 |
| --- | --- | --- |
| 通道状态匹配 | `*connected*`（裸通配） | `*"=connected;"*`（引号包住分号） |
| 拔线时行为 | `disconnected` 里含 `connected` 子串 → 误判为插入 → 白开一个 30 秒检测窗口 | 正确识别为断开 → 不开窗口 |
| 插线 / 开机行为 | 正常 | 正常（不变） |

分号必须用引号包住，否则 Android 的 mksh 会把 `;` 当命令分隔符报语法错误。

匹配逻辑已在设备上实测：

```
[card0-DP-1=connected;]                            -> 开检测窗口
[card0-DP-1=disconnected;]                         -> 跳过
[card0-DP-1=disconnected;card0-HDMI-A-1=connected;]-> 开检测窗口
[card0-DP-1=disconnected;card0-HDMI-A-1=disconnected;] -> 跳过
[]                                                 -> 跳过
```

本版**没有**加入「连续 dump 失败后主动点亮屏幕」的兜底逻辑（按你的要求跳过）。因此息屏状态下拔插，仍依赖系统插回时自动亮屏；若系统没自动亮屏且 dump 连续失败 3 轮，本次窗口会放弃，需点亮屏幕后再拔插一次。

---

## 三、安装（一次性）

前提：已 root（KSU / Magisk），手机已开 USB 调试，`adb devices` 能看到设备。

```bash
# 1) 推送到临时目录
adb push hdmi_autoconfirm.sh /data/local/tmp/hdmi_autoconfirm.sh

# 2) 语法自检（必须输出 SYNTAX_OK，否则不要往下走）
adb shell "su -c 'sh -n /data/local/tmp/hdmi_autoconfirm.sh && echo SYNTAX_OK'"

# 3) 安装到开机脚本目录并给权限
adb shell "su -c 'cp /data/local/tmp/hdmi_autoconfirm.sh /data/adb/service.d/hdmi_autoconfirm.sh'"
adb shell "su -c 'chmod 755 /data/adb/service.d/hdmi_autoconfirm.sh'"
adb shell "su -c 'chown root:root /data/adb/service.d/hdmi_autoconfirm.sh'"

# 4) 确认落盘
adb shell "su -c 'ls -l /data/adb/service.d/hdmi_autoconfirm.sh; md5sum /data/adb/service.d/hdmi_autoconfirm.sh'"
```

`/data/adb/service.d/` 下的脚本由 KSU 在开机时自动执行，无需额外注册。

---

## 四、安装后立即生效（不重启）

改完文件后，脚本要重新拉起才会跑新逻辑：

```bash
# 杀掉旧实例
adb shell "su -c 'pkill -f hdmi_autoconfirm.sh'"

# 后台拉起
adb shell "su -c 'nohup sh /data/adb/service.d/hdmi_autoconfirm.sh >/dev/null 2>&1 &'"

# 确认进程还在（有 PID 输出即可）
adb shell "su -c 'pgrep -f hdmi_autoconfirm.sh'"
```

若 adb 不顺手，也可以直接重启手机让 KSU 拉起。

---

## 五、日常查看与维护

```bash
# 看最近日志
adb shell "su -c 'tail -n 30 /data/local/tmp/hdmi_autoconfirm.log'"

# 清空日志
adb shell "su -c 'rm -f /data/local/tmp/hdmi_autoconfirm.log'"
```

日志会超过 200KB 时自动保留最后 500 行，不会无限增长。

**关键日志行含义**

| 日志 | 含义 |
| --- | --- |
| `=== start (v3.2, boot_completed=1, sig=[...]) ===` | 脚本启动，记录了当前通道签名 |
| `window start (boot)` / `window start (hotplug)` | 进入检测窗口（开机 / 热插拔） |
| `hit enable_display bounds=[...] -> tap x,y` | 找到弹窗并按实际坐标点击（成功） |
| `no popup` | 一轮没找到弹窗（正常，继续下一轮） |
| `dump failed: ...` | 界面抓取失败，常见于息屏或界面正在切换 |
| `window end (...) hit=1` | 本次窗口成功点击一次 |
| `window end (...) hit=0 (screen off, abort)` | 屏幕灭且连续未命中，主动放弃 |
| `boot skip window: hdmi not connected` | 开机时没插屏，直接不折腾 |
| `hdmi change: [旧] -> [新]` | 检测到通道状态变化 |

**临时停用**：`adb shell "su -c 'pkill -f hdmi_autoconfirm.sh'"`（重启后会再被拉起）

**彻底卸载**：`adb shell "su -c 'pkill -f hdmi_autoconfirm.sh; rm -f /data/adb/service.d/hdmi_autoconfirm.sh'"`

---

## 六、可调参数

脚本头部变量：

| 变量 | 默认 | 说明 |
| --- | --- | --- |
| `WIN_TRIES` | 15 | 检测窗口轮数，15×2s≈30 秒 |
| `WIN_GAP` | 2 | 窗口内每轮间隔（秒） |
| `POLL` | 3 | 常态轮询间隔（秒），只读 sysfs |

修改后同样走「推文件 → chmod → 重启脚本」流程。

若设备上 DP/HDMI 通道名不是 `card0-DP-*` / `card0-HDMI-*`，改 `hdmi_sig()` 里的路径通配。用下面命令确认实际通道名：

```bash
adb shell "su -c 'ls /sys/class/drm/'"
```

---

## 七、常见问题排查

1. **日志里一直是 `dump failed`**
   检查脚本头部的 `ANDROID_ART_ROOT` / `ANDROID_I18N_ROOT` / `ANDROID_TZDATA_ROOT` 三个环境变量是否存在（`ls /apex/` 确认）。缺这三个，`uiautomator dump` 会 exit 0 但不出 XML，表现为静默失败。

2. **命中节点但点击没生效**
   多半是屏幕灭着。本版只在命中后才 `input keyevent 224` 再点击，若系统仍拒绝，先点亮屏再拔插一次。

3. **插上屏脚本没反应**
   确认进程在跑（`pgrep`），确认 `getprop sys.boot_completed` 为 1，确认 `hdmi_sig()` 能读到状态（`cat /sys/class/drm/card0-DP-1/status`）。

4. **adb 连不上**
   无线调试端口每次重启可能变化，用 `adb pairs` / `adb connect <ip>:<新端口>` 重新连。
*（内容由AI生成，仅供参考）*
