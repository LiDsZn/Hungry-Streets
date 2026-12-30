# v0.5.14 运行与构建

## 环境
- Godot 4.8（标准版，Compatibility 渲染器）。
- Web 导出需安装与引擎匹配的官方导出模板；本地 HTTP 服务需 Python 3。

## 原生
在 Godot Project Manager 导入根目录的 project.godot，按 F5 运行整个项目。Windows 也可运行 Play.cmd；可通过 GODOT_EXE 环境变量指定 Godot 的完整路径。

## Web
在 Godot 编辑器安装导出模板，选择 Project > Export > Web，将输出文件设为 dist/web-v0.5.14/output/index.html。也可使用命令行：

    godot --headless --editor --path . --import --quit
    godot --headless --path . --export-release Web dist/web-v0.5.14/output/index.html

首次导出前创建输出目录。之后执行：

    python tools/web/serve_web.py --directory dist/web-v0.5.14/output --port 8765

浏览器打开 http://127.0.0.1:8765/index.html。不要直接以 file:// 打开导出的 HTML。静态网站托管时发布 output 目录所有文件，WASM 使用 application/wasm 类型。

## 源码结构
- scripts/gameplay：对局状态、卡牌目录、经济、AI、营业模拟；
- scripts/ui：大厅、百科、备战与对阵界面；
- scripts/battle：食客、精灵、营业表现；
- scripts/audio：音效与场景音乐控制；
- scenes：Godot 入口场景；
- assets：运行所需图片、动画、音频及字体；
- tests/qa：当前版本针对性规则、经济及自然对局测试。

游戏的当前规则见 [Bible](bible/00_Index_Bible.md)，可直接从源代码运行，不依赖旧项目或历史版本。
