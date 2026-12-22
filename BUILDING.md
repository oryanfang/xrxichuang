# 构建

需要 `~/theos-roothide`（Makefile 里强制指定，不用环境变量里的 `$THEOS`）和 `gmake`。

```bash
gmake package                    # 调试版 deb（写调试日志）
gmake package FINALPACKAGE=1     # 正式版
gmake package install            # 装到手机：先在 local.mk 写 THEOS_DEVICE_IP = <手机地址>
gmake test                       # Mac 上跑单元测试（同 sh tests/run.sh）
python3 tools/check_lang.py      # 改界面文字后查漏翻（需要 fonttools）
```

目录：

- `Tweak/`：SpringBoard 里的部分（各 `.x` 是 hook，`XRXScheduler` 统一判断什么时候该画）
- `Effects/`：雨、雪、雾、水珠、图标光影的画法，桌面和 App 预览共用
- `Shared/`：纯计算（日月位置、影子、天况、偏好、语言），`tests/` 在 Mac 上测它们
- `App/`：西窗 App（设置、选城市、预览）
- `tools/`：在 Mac 上渲染界面和图标、生成素材的脚本
