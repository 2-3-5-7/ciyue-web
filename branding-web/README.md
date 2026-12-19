# DictBund 原图

这个文件夹是 ciyue-web 自己加的（和 `docs-web/` 一样单独放，不碰上游的文件夹，合并上游时不容易冲突）。两张原图都是 Zack 描述要求、用 ChatGPT 生成图片得到的，原样保存，没改过。

| 文件 | 用在哪 |
| --- | --- |
| `icon-final.png` | App 图标（简化版），原样不翻转。由它生成：安卓自适应图标（前景、白色背景、主题色单色版）、旧式和圆形启动图标、安卓启动画面、Windows 的 `app_icon.ico`（16 到 256）、`assets/icon.png`（Linux 窗口图标、托盘图标）。 |
| `about-detailed.png` | 精致版，只放在关于页顶上（`assets/about.webp`，抠掉白底、缩到 640 宽）。 |

## 重新生成图标

需要 Python 3 和 Pillow。在仓库根目录：

```bash
python3 -I branding-web/scripts/make_subject.py branding-web/icon-final.png /tmp/subject.png noflip
python3 -I branding-web/scripts/gen_icons.py . /tmp/subject.png
```

第一步把白底抠掉、裁到书堆的边；第二步写出所有尺寸。安卓前景把书堆放在 66dp 的安全圆里，背景是白色。macOS 的图标没有重新生成（本仓库不打 macOS 包）。

关于页那张：

```bash
python3 -I branding-web/scripts/make_subject.py branding-web/about-detailed.png /tmp/about.png noflip
python3 -c "from PIL import Image; im=Image.open('/tmp/about.png'); s=640/max(im.size); im.resize((round(im.size[0]*s), round(im.size[1]*s)), Image.LANCZOS).save('assets/about.webp', quality=90, method=6)"
```
