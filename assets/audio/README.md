# Hungry Streets｜游戏音乐与原创音效

v0.5.7：保留三首已确认BGM及其余17项音效；回合胜负音乐换为两段全新原创5秒器乐乐句。
本地运行仅使用本目录资产；试听源和音符生成脚本仍在 art/audio_concepts/，不打包。没有引用或采样已有歌曲或纪录片配乐。
音乐来自原创乐句/编曲：大厅为原创程序音色，备战/营业为原创音符配本机 Windows GM 单音乐器采样；采样库不随包发布。短音效与回合结果音乐均为原创程序波形合成，没有使用外部样本或引用现成旋律。

| BGM | 文件 | 时长 | 场景 |
|---|---|---:|---|
| 开门迎客（v02 大厅） | bgm/lobby.wav | 42.857 s | 大厅、厨师选择、加载、最终排名 |
| 吉他备战（v04） | bgm/preparation.wav | 37.073 s | 备战 |
| 街巷烟火（v04） | bgm/service.wav | 38.550 s | 营业；回合结算降低响度但不重启 |

三首原样字节复制，32kHz / 双声道 / PCM16 WAV；Godot 4.8 QOA 导入测试三个资源合计 3,062,768 字节（不含资源头）。
播放采用独立 GameAudio autoload，AudioStreamWAV 前向循环、0.48秒交叉淡化；总共两个音乐播放器且空闲时释放流。不碰系统音量或 Master Bus。音乐默认线性音量 0.27，结算和排名仅调低音乐。Web 初次真实点击/触摸/键盘按下开启音频；不会从场景初始化或战斗模拟主动越过 autoplay。回大厅停止上一场的一次性音效，关闭时清理全部播放。

| SFX ID | 用途 |
|---|---|
| click | 圆润木质按钮轻触 |
| buy | 成功购买的钱币接触 |
| refresh | 菜市场刷新 |
| level_up | 厨师升级 |
| serve | 现有出餐铃声（1.1s） |
| eat | 食客轻脆取食 |
| vote | 实际计人气 |
| damage | 生命值扣减 |
| victory | 冠军徽章 |
| rank | 最终名次确认 |
| merge | 菜品同名合成 |
| enhance | 菜品到 Lv6/Lv12 强化 |
| spice_equip | 稀有香料装配 |
| guest_lock | 食客实际锁定菜品 |
| sold_out | 菜品售罄 |
| spirit_hit | 精灵命中 |
| countdown | 备战最后5秒单次滴答 |
| round_win | 5.000s 原创轻快拨弦、木琴、暖铃和细铃鼓，胜利旋律明亮上扬 |
| round_loss | 5.000s 原创柔和拨弦、圆润木琴和克制铃音，下降后平缓收束 |

文件名均为 sfx/<ID>.wav；其余17个音效继续使用原资产。两段v0.5.7结算器乐均为 44100Hz / 双声道 / PCM16 WAV，精确5.000秒，非循环，首尾自然淡入/衰减；胜曲峰值 -4.01dBFS、RMS -16.33dBFS，败曲峰值 -5.68dBFS、RMS -17.93dBFS，均无削波。原创音符、音色、节奏和空间处理可由 `scripts/audio/generate_v057_round_stingers.py`（Python 3 + numpy）复现，仅替换 round_win/loss 两项。不要重跑旧v0.5.1生成器覆盖新音乐。
SFX 默认线性音量 0.65，最多7路并发，随同时活跃音效数进行平方根衰减，重要提示可替换较早的非关键声音；独立事件节流不改变玩法。SFX 只能由真实操作、实际战斗事件触发，历史场景重建不重复播。每回合真实胜负结算仍沿用既有事件，平局不播；5秒声音不延长结果UI、下一回合准备或终局排名。当真实结果声音播放时，仅GameAudio自己的BGM乘以0.36线性增益（约0.12秒压低，结束后0.40秒恢复），不调整Master或系统音量。正常阶段切换允许尾音自然完成；后续有效结果替换未播完的上一结果曲，回大厅、全局静音或关闭停止残音。

## 接口

    var audio = get_node_or_null("/root/GameAudio")
    audio.set_stage("preparation") # lobby / selection / loading / preparation / service / settlement / match_end
    audio.play_event("merge")
    audio.set_music_volume_linear(0.27)
    audio.set_volume_linear(0.65)  # SFX
    audio.set_muted(true)          # 停止当前音乐及音效
    audio.set_muted(false)         # 仅当前阶段音乐恢复
    audio.stop_all()               # 清空阶段并停止全部播放

GameAudio 保留独立 sfx_manager.gd 的 effect_started 及旧音效 API。play_event 返回值仅表示声音是否受理，不能用于判断玩法是否成功。

## 验证

Windows Godot 4.8 headless/Dummy 微型隔离工程：实际导入全部22个 WAV，AUDIO_DIRECTOR_TEST 89 PASS（实际解码、loop seek、场景跨轨/同曲无重启、静音、停止、Web闸门的模拟输入、Master Bus 未修改）；SFX_MANAGER_TEST 56 PASS（全部19种资源，节流、并发上限、播放结束释放及静音）。最后一次两测试退出0，无错误警告。日志在 userdata/qa/audio_v051_{import,director,sfx}.log。
以上是音频模块验证，不代表真实浏览器 autoplay 或人耳听感验收；后续以游戏整合验收为准。
