# 苏兴 · 完整技术手册

> 给"什么都不懂"的读者：从它是什么、用了什么、学到怎么做，一条线走完。
> 所有内容基于项目真实代码（14,684 行 ArkTS + 1,073 行 C++），不是推测。

---

## 目录

- [第一部分 · 它是什么](#第一部分--它是什么)
- [第二部分 · 技术全景](#第二部分--技术全景)
- [第三部分 · 知识点速成](#第三部分--知识点速成)
- [第四部分 · 每个功能怎么做的](#第四部分--每个功能怎么做的)
- [第五部分 · 开发全流程](#第五部分--开发全流程)
- [第六部分 · 踩过的坑](#第六部分--踩过的坑)
- [附录 · 参数与文件速查](#附录--参数与文件速查)

---

## 第一部分 · 它是什么

一句话：**一个跑在华为鸿蒙手机上的 AI 助手，全部推理在手机本地完成，断网也能用。**

它有三个身份叠在一起：

| 身份 | 具体表现 |
|---|---|
| **聊天助手** | 打字或说话，它回答。有记忆、有人格、会主动找你说话 |
| **3D 形象** | 一个穿道袍的人站在全屏场景里走动、坐下、挥手；说话时嘴会动 |
| **工具集** | 能读剪贴板、发消息到微信/QQ、联网搜索、导入聊天记录学某人说话、接 MCP 外部工具 |

### 和普通 AI App 的区别

普通的是「你的话 → 上传服务器 → 服务器算 → 返回结果」。

苏兴是「你的话 → **手机自己算** → 结果」。模型文件（1.4 GB）就存在手机上，推理用手机的 CPU。

这意味着：**断网可用、不收你钱、数据不出手机**。
代价是：模型只能塞 1.7B（17 亿参数），比服务器的几百 B 小两个数量级，所以会笨一些。

---

## 第二部分 · 技术全景

### 用到的 20 个系统能力（全部来自代码里的 import）

```
@kit.AbilityKit            应用生命周期、Want、Context
@kit.ArkUI                 界面框架（声明式 UI）
@kit.ArkTS                 ArkTS 语言基础类型
@kit.ArkGraphics3D         3D 引擎（渲染人物与粒子）
@kit.ArkData               SQLite 数据库、键值存储
@kit.CoreFileKit           文件读写、选择器
@kit.MediaLibraryKit       相册（选头像）
@kit.CoreSpeechKit         语音合成（TTS）、语音识别（ASR）
@kit.NetworkKit            HTTP 请求、网络状态
@kit.BasicServicesKit      剪贴板、电池信息、下载
@kit.NotificationKit       通知栏
@kit.BackgroundTasksKit    代理提醒（定时唤起）
@kit.FormKit               桌面小组件
@kit.ShareKit              系统分享（发微信走这里）
@kit.PDFKit                PDF 文本提取
@kit.PerformanceAnalysisKit 日志（hilog）
@kit.AccessibilityKit      无障碍（本项目尝试过，鸿蒙禁用了三方能力）
@ohos.app.ability.UIAbility 应用入口
@ohos.window               窗口管理
@ohos.hilog                日志底层
```

### 三层架构

```
┌─────────────────────────────────────────┐
│  ArkTS 层（14,684 行）                   │
│  UI 界面 · 业务逻辑 · 数据存储 · 网络     │
├─────────────────────────────────────────┤
│  NAPI 桥接层（1,073 行 C++）             │
│  把 C++ 库包装成 ArkTS 能调的函数         │
├─────────────────────────────────────────┤
│  llama.cpp（预编译 .so，8.1 MB）          │
│  真正的神经网络推理引擎                   │
└─────────────────────────────────────────┘
```

**为什么要有中间那层**：llama.cpp 是 C++ 写的，ArkTS 调不了 C++。NAPI 是鸿蒙提供的"翻译官"，让 ArkTS 能调用 C++ 函数。

### 代码分布（按规模）

```
Index.ets              3,769 行   主界面 + 所有业务逻辑的总入口
Avatar3D.ets           2,449 行   3D 场景：骨骼、粒子、动作、口型
Memory.ets             1,145 行   SQLite 记忆 + 检索 + 会话管理
Speech.ets               800 行   语音合成与识别
TwinAccessibilityService 784 行   无障碍服务（本项目未能启用）
Persona.ets              752 行   人格：底线、偏好、情绪
ChatArchive.ets          382 行   PDF 聊天记录 → 说话风格
TwinProto.ets            354 行   「给微信X发消息」这类指令解析
CloudApi.ets             348 行   云端 API（DeepSeek）
Proactive.ets            336 行   主动搭话的闸门
Rag.ets                  326 行   BM25 检索
DocSkill.ets             320 行   文档技能（SKILL.md）
McpClient.ets            305 行   MCP 协议客户端
Theme.ets                304 行   5 套皮肤的颜色表
VectorRag.ets            206 行   向量检索 + RRF 融合
ModelKit.ets             198 行   双 3D 模型的骨骼映射表
CardBridge.ets           196 行   桌面小组件数据桥
Notify.ets               181 行   通知
Reminder.ets             180 行   代理提醒
napi_init.cpp          1,073 行   C++ 桥接
```

---

## 第三部分 · 知识点速成

不懂这些术语，后面看不懂。每个用一句话解释，配一句"在苏兴里对应什么"。

### 关于模型

**参数（Parameter）**
神经网络的"旋钮"数量。1.7B = 17 亿个旋钮。
→ 苏兴用的是 Qwen3-1.7B。

**量化（Quantization）**
把模型参数从 16 位小数压成 4 位整数，体积缩小 4 倍，精度损失很小。
→ 苏兴用 Q6_K 量化，1.7B 参数压到 1.4 GB。

**GGUF**
一种模型文件格式，专门给 llama.cpp 用。文件名里的 `q4_k_m`、`q6_k` 就是量化等级。
→ 手机上那个 `Qwen3-1.7B-Q6_K.gguf` 就是。

**Token（词元）**
模型处理文本的最小单位。中文大约 1 个 token ≈ 1.5 个字。
→ 你说 100 字的话，模型看到约 67 个 token。

**上下文窗口（Context Window / n_ctx）**
模型一次能"看到"多少 token。超出就被截断。
→ 苏兴设 3072，即约 4600 个汉字。

**Prefill（预填充）**
模型读你输入的那段时间。读得越久越慢。
→ 这就是「首字延迟 4-7 秒」的来源：prompt 有 700+ token 要先读一遍。

**Decode（解码）**
模型一个字一个字往外蹦的过程。
→ 苏兴实测 1.9 秒/字（手机 CPU 上跑 17 亿参数就是这个速度）。

**Temperature / Top-p / Top-k**
控制回答随机性的参数。temperature=0 就是每次给同样的答案（贪心）。
→ 苏兴默认贪心，保证稳定。

### 关于提示词

**Prompt（提示词）**
你给模型的全部输入。分三部分：system（人设规则）+ 历史对话 + 你这句话。

**System Prompt**
给模型的"角色设定"，每次请求都带。苏兴的是：

```
你是苏兴，称对方「先生」，永远称先生，不叫名字、不叫主人。
回复简短但要有信息量，不用模板句或口头禅…
```

**ChatML**
一种 prompt 的格式规范，用 `<|im_start|>user ... <|im_end|>` 这样的标记分隔角色。Qwen 系列用这个。

**思考链（Thinking / Reason）**
Qwen3 这类模型会先输出一段推理过程，再给答案。
→ 苏兴会把 `<think>...</think>` 剥掉，不显示也不朗读。

### 关于检索

**RAG（Retrieval-Augmented Generation，检索增强生成）**
先查资料，再把资料塞给模型让它据此回答。避免模型瞎编。
→ 苏兴的 RAG 是「从历史聊天里找相关片段」。

**BM25**
一种经典的关键词检索算法。按"词出现频率"和"词的稀有程度"打分。
优点：快、不需要训练。缺点：**只认字面**，「我常喝的那杯」搜不到「冰美式」。

**Embedding（嵌入 / 向量化）**
把一句话变成一个数字数组（比如 512 个小数），语义相近的句子，数组也相近。
→ 苏兴用 bge-small-zh 模型做这个，512 维。

**余弦相似度**
两个向量夹角的余弦值，用来判断两句话意思像不像。1 = 完全一样，0 = 无关。

**RRF（Reciprocal Rank Fusion，倒数排名融合）**
把两路检索结果合并的算法。只看排名不看分数，所以不用管两路分数单位不同。
→ 苏兴把 BM25 结果和向量结果用这个融合。

### 关于鸿蒙

**ArkTS**
鸿蒙的主力开发语言。可以理解为「TypeScript 加了一堆限制」（禁止 any、对象字面量必须有类型等）。

**ArkUI**
鸿蒙的界面框架，写法是"声明式"的——你描述界面长什么样，框架负责渲染和更新。

**Stage 模型**
鸿蒙的应用模型。一个应用由若干 Ability 组成（UIAbility 是界面，ExtensionAbility 是后台能力）。

**UIAbility**
有界面的能力，就是 App 的主入口。

**ExtensionAbility**
后台能力。苏兴用了两种：无障碍服务（未启用）、桌面小组件（FormExtensionAbility）。

**NAPI**
Native API，让 ArkTS 调用 C/C++ 的机制。

**HAP**
HarmonyOS Application Package，鸿蒙的安装包格式，本质是个 zip。

**hvigor / hvigorw**
鸿蒙的构建工具（类似 Gradle）。`hvigorw` 是命令行版本。

**hdc**
HarmonyOS Device Connector，设备调试工具（类似 adb）。装机、抓日志、截图都靠它。

**hilog**
鸿蒙的日志系统。注意：`console.log` **不会**进 hilog，必须用 hilog API。

### 关于协议

**JSON-RPC 2.0**
一种远程调用协议，格式是 `{jsonrpc:"2.0", id:1, method:"xxx", params:{}}`。

**MCP（Model Context Protocol）**
Anthropic 提出的标准协议，让 AI 应用用统一格式访问外部工具。基于 JSON-RPC。

**SearXNG**
开源自建的元搜索引擎。它本身不存网页，而是同时问 Google/百度/必应等多个引擎，把结果汇总。

---


## 第四部分 · 每个功能怎么做的

每个功能按「原理 → 苏兴怎么做 → 关键参数」写。

---

### 1. 本地推理

**原理**：大语言模型本质是个数学函数——输入 token 序列，输出下一个最可能的词。生成一句话 = 重复调用几百次。llama.cpp 是把这个过程优化到极致的 C++ 库。

**流程**
```
ArkTS 调 LlamaBridge.generateStream(prompt, onToken)
    ↓ NAPI（napi_init.cpp）
llama_model_load_from_file 加载模型
    ↓
llama_tokenize 切成 token
    ↓
llama_decode 算一轮 → llama_sampler 采样下一个词
    ↓ 循环到结束标记
每得到新词就回传给 ArkTS
```

「流式输出」= 每生成一个词就回调一次，所以你看到文字一个个蹦出来。

**参数**
```
n_ctx     = 3072    上下文窗口（token），约 4600 汉字
n_batch   = 512     批大小
n_predict = 768     最多生成多少 token
n_threads = 6       用几个 CPU 核
```

实测：0.5B 加载 285ms，1.7B 加载 675ms，解码约 1.9 秒/token。

---

### 2. 端云双模

```
☁️ 云端（DeepSeek）  ← 有 Key 且在线时优先
    ↓ 失败
📱 本地（Qwen1.7B）
    ↓ 失败
📚 词库             ← 最后兜底

三层超时：
  连接 10 秒      连不上就换档
  读取 60 秒      迟迟没数据就掐断
  SSE 空闲 30 秒  连上了但不再吐字
```

三层超时的原因：网络故障分很多种——连不上、连上不发数据、发一半卡住。一层覆盖不了。

---

### 3. 3D 形象

**原理**：GLB 模型 = 网格（几十万三角形）+ 骨骼（隐形骨架）。动骨架就带动网格变形。让模型走路 = 不断改骨骼旋转角度。

```
Component3D 铺满全屏（垫在 UI 下面）
    ↓ Scene.load('Avatar.glb')
遍历节点找骨骼：L_Thigh / L_Calf / L_Foot / Head / Waist
    ↓
每 16ms 一帧：正弦算出骨骼角度 → 写 node.rotation
```

**步态四技巧**

1. 多频叠加（去机械感）
```
腿摆 = sin(1Hz·t)·幅度
     + sin(2Hz·t)·幅度×0.15     ← 二次谐波
     + sin(0.37Hz·t)·幅度×0.08  ← 极低频漂移
```
单一正弦 = 钟摆，看着像机器人。

2. 相位差（活人感来源）
```
左大腿 0      右大腿 π
左小腿 0.25π  右小腿 1.25π   ← 膝盖比大腿慢一拍
左臂   π      右臂   0       ← 与同侧腿反向
腰     0.5π   头     0.75π   ← 逐级滞后
```

3. 膝盖单向弯：膝角 = 0.5 - 0.5×cos(...) ≥ 0，人的膝盖不会反折

4. 随机化：步频 ×0.92~1.08、步幅 ×0.94~1.09、停顿 0.8~3.5 秒随机

**转身三段式**
```
① 接近边界减速（motion 1.0 → 0.1）
② 停 1-2 秒（腿冻结，否则滑步）
③ 0.75 秒 smoothstep 转身（最短路径）
④ 加速继续走
```

**粒子光场**
```
从顶点采样 9043 个位置
每个放 2mm 八面体（引擎不支持点云，只能小三角形拼）
沿法线外浮 75~155mm（分两层，形成雾状）
颜色 0.42/0.93/1.0，加法混合
```

---

### 4. 口型同步

**难点**：模型没有下颌骨，也没有预制口型动画。

**解法**：手动往 GLB 里塞形变目标（Morph Target）。

```
离线处理：
1. 定位嘴部顶点：Y 0.826~0.856、X 0.016~0.057、Z -0.034~0.030
   共 1059 个（占 30 万顶点的 0.3%）
2. 绕铰链 (0.012, 0.866) 旋转 26°，模拟下颌张开
3. 四重平滑衰减：唇线上方几乎不动 / 向两颊衰减 / 只动面部前侧 / 下巴以下防拉脖子
4. 写入 GLB 的 primitives[0].targets

运行时：
TTS 播放 → 音节节奏 → level 0~1
    ↓ weight = min(1.0, pow(level, 0.7) × 1.3)
    ↓ Morpher.targets['mouthOpen'] = weight
```

**关键发现**：Morpher 的 targets 标注 readonly，但运行时可写且能回读（wrote=0.50 readBack=0.500）。被 readonly 骗过去这条路就走不通。

---

### 5. 语音

**TTS**
```
textToSpeech.createEngine({language:'zh-CN'})
    ↓ engine.speak(text, {requestId, extraParams})
    ↓ SpeakListener 回调 onStart / onComplete / onError
```

**ASR（离线）**
```
speechRecognizer.createEngine({language:'zh-CN', online: 1})
    ↓ startListening({sessionId, audioInfo:{audioType:'pcm', sampleRate:16000}})
    ↓ AudioCapturer 录麦克风，on('readData') 喂给引擎
    ↓ onResult 回调拿到文字
```

**打断（barge-in）**
```
按住 🎤 的瞬间：
  1. tts.stop()      先停朗读
  2. asr.start()     再开麦
```
顺序不能反，否则麦克风录到 TTS 自己的声音。

---

### 6. 记忆

```sql
sessions (id, title, persona_name, persona_style, avatar_path, created_ts, updated_ts)
messages (id, role, text, ts, mode, session_id)
message_vectors (msg_id, session_id, vec BLOB, dim, ts)
```

**每轮 prompt 的组成**
```
[system] 人格 183 字 + 技能说明 + 人设风格
[历史]   最近 10 轮（20 条消息）
[检索]   5 条相关历史片段
[user]   你这句话
```
总预算 2400 字符，超了先砍检索片段、再砍最旧轮次。

**会话隔离**：每条消息带 session_id。否则「A 会话说的口味」会跑进 B 会话。

---

### 7. 检索

```
你的问题「我常喝的那杯是什么」
    ├── 路 1：BM25 关键词
    │     中文二元组 + 英文按词 → tf×idf×长度归一化
    │     结果 → 字面对不上，分数低
    │
    └── 路 2：向量语义
          问题 → bge-small-zh → 512 维向量
          和库里每条算余弦 → 「我最喜欢喝冰美式」分数高
    │
    ↓ RRF 融合（只看排名）
最终 5 条注入 prompt
```

**为什么两路都要**：BM25 对专有名词准（冰美式、重庆），向量对同义改写准（常喝的那杯）。单用任何一种都有明显漏检。

**RRF 公式**：score = 1/(60 + BM25排名) + 1/(60 + 向量排名)
只看排名意味着不用管两路分数单位不同。

---

### 8. 人格（三层）

```
第 1 层 · 底线人格（硬编码，永不变）
  你是苏兴，称对方「先生」…
  回复简短但要有信息量，不用模板句…
  不确定的事直说不知道，不编造…
  + 4 个示范回复

第 2 层 · 偏好（自动提取）
  「我讨厌画饼」→ kind=dislike, topic=画饼, weight=0.5
  注入时：先生不喜欢：画饼

第 3 层 · 情绪（三维，会衰减）
  valence 愉悦 / arousal 能量 / intimacy 亲近
  每轮微调，长期不动回落到中性
```

**预算控制**：system prompt 硬上限 200 字。超了先丢情绪、再丢偏好，底线人格永不丢。

**踩过的坑**
```
最初写「结论要有证据，没验证就说"没验证"」
结果 1.7B 当口头禅，每句都回「先生，没验证。」
→ 规则不能只写"要做什么"，还得写"什么时候不要做"
```

---

### 9. 主动搭话

**闸门（全部满足才触发）**
```
静默 ≥ 10 分钟
距上次搭话 > 60 秒
本小时 < 2 次
不在 23:00-7:00
不在生成中
不与最近 3 句重复
```
每 30 秒检查一次（只在前台跑）。

**后台为什么不行**
```
App 退后台 → 鸿蒙挂起 JS 定时器 → 检查逻辑不会跑
改用系统代理提醒（reminderAgentManager）
实测：三方应用代理提醒配额为 0，返回 1700002
     ANS 日志只写「number of reminders exceeds the limit」，没提权限
结论：App 关了还能主动说话，鸿蒙上三方应用做不到
```

**内容生成**：优先本地模型（人格 + 情绪 + 最近话题），3 秒超时降级到按时段模板。

---

### 10. 技能系统（三种扩展方式）

| 类型 | 是什么 | 谁执行 | 加一个要 |
|---|---|---|---|
| 代码技能 | ArkTS 文件，实现 Skill 接口 | 宿主代码 | 写代码 + 注册 + 重新编译 |
| 文档技能 | SKILL.md（YAML + 正文） | **模型照文档做** | 放个文件夹，不用编译 |
| MCP 工具 | 外部服务器提供的工具 | 外部服务器 | 配个 URL |

**执行顺序**
```
1. 结构化指令    「给微信张三发消息：明天见」
2. 联网检索      「搜一下 xxx」/ 实时词 + 疑问句
3. 文档技能      「翻译 xxx」→ 命中 translate
4. 代码技能      「看看剪贴板」→ 命中 clipboard
5. 正常聊天      以上都不中 → 云端/本地/词库
```

**文档技能格式**
```markdown
---
name: 翻译
description: |
  把文本翻译成目标语言。Use to 翻译、translate、中译英。
---

# 翻译
1. 判断目标语言：没说就按中文↔英文互译
2. 只输出译文，不要解释
```

**踩过的坑**：1.7B 读了文档也不执行。
```
system 里放「现在请立刻执行【翻译】技能」→ 复述你的话
user 里放「按翻译的要求处理：今天天气不错」→ 还是复述
结论：模型能力边界，不是 prompt 问题
     → 改成技能任务强制走云端
```

---

### 11. 联网搜索（SearXNG）

SearXNG = 开源的元搜索引擎。自己没网页，而是同时问 Google/百度/必应把结果汇总。

**请求**
```
GET {实例地址}/search?q=关键词&format=json&language=zh-CN&time_range=week
```

**三个必须注意的点**
```
1. 实例默认只输出 HTML，必须改 settings.yml：
     search:
       formats: [html, json]
2. time_range 不加会返回几年前的页面（默认按相关性排序）
3. 聚合引擎越多越慢，精简到 2-3 个响应快的
```

**触发策略（两条件同时满足）**
```
显式：「搜一下 xxx」「上网查 xxx」
隐式：含实时词（金价/天气/新闻/价格…）且是疑问句（多少/吗/呢…）
```

**为什么不全部自动判断**：1.7B 分不清「今天天气」是陈述还是要查天气，误触发会白花流量还把检索结果搅进无关对话。

---

### 12. 聊天记录导入（学某人说话）

```
选 PDF
  ↓ PdfPage.getTextContent() 提取全文（不需要 OCR）
  ↓ 解析：找「名字：内容」前缀
      labeled（有名字）/ timestamp（有时间戳）/ bare（无标记按交替猜）
  ↓ 取非你本人的那一方作为模仿对象
  ↓ 统计风格
  ↓ 拼成 ≤220 字描述存进会话
```

**统计什么**
```
平均句长      8 个字 → 句子很短
高频词        2~4 字滑窗，出现 ≥2 次
口头禅        整句重复 ≥2 次
语气词        啊/吧/呢/哈/嘛/呗
标点习惯      句号频率、感叹号、省略号
emoji         出现频率
```

**为什么是摘要不是原文**：1.7B 吃不下几百条对话，塞进去只会复读。200 字摘要才是它能消化的量级。

**局限**：只能提取表层特征。模仿不了用词品味、思维方式、幽默感。

---

### 13. 发消息（对话即指令）

```
「给微信张三发消息：明天见」
    ↓ 正则匹配 8 种句式
{app: 微信, bundle: com.tencent.wechat, contact: 张三, message: 明天见}
    ↓
系统分享面板（ShareKit）
```

**为什么不能直接发给指定的人**
```
ShareControllerOptions 里没有 bundleName/abilityName 字段
无法指定目标 App，只能弹面板让用户点
平台限制，不是实现偷懒
```

**踩过的坑**：QQ邮箱 被解析成 app=QQ, contact=邮箱张三。因为关键词表里 QQ 排在邮箱前面。修法：QQ邮箱作为独立条目排在 QQ 之前。

---

### 14. 桌面小组件

```
FormExtensionAbility（独立进程）
  onAddForm    → 注册 formId，返回首帧数据
  onUpdateForm → formProvider.updateForm 刷新
  onRemoveForm → 注销

数据流：
  UIAbility 写沙箱文件 → FormExtensionAbility 读文件 → formBindingData → 卡片
```

**为什么用文件不用 preferences**：FormExtensionAbility 和 UIAbility 不在同一进程，preferences 按进程缓存，跨进程会读到旧值。

---

### 15. 5 套皮肤

```
一套皮肤 = 30 个颜色槽位的完整定义（背景/文字/气泡/按钮/边框…）
```

切换只改 this.theme，所有界面通过 pal() 取色，自动重渲染。3D 层不参与切换，浅色主题下由页面盖一层半透明纱。

**踩过的坑**
```
private theme: string = THEME_DARK;   ← 不是 @State，改了不重渲染
this.theme = theme === THEME_LIGHT ? THEME_LIGHT : THEME_DARK;
                        ↑ 只认 LIGHT，新皮肤全被吞成 DARK
两个 bug 叠一起，表现就是"点了没反应"
```

---

## 第五部分 · 开发全流程

从一台干净的电脑到手机上跑起来，完整步骤。

### 步骤 1 · 装环境

```
DevEco Studio（华为官方 IDE，基于 IntelliJ）
  内置：Node.js、hvigor 构建工具、SDK、模拟器、签名工具
  下载：developer.huawei.com → 开发 → DevEco Studio
```

装在 `E:\AILDE\apps\DevEco Studio`（路径随意，但后面环境变量要对上）。

### 步骤 2 · 新建工程

```
File → New → Create Project
  模板：Empty Ability
  语言：ArkTS
  Compile SDK：API 26（对应 HarmonyOS 7.0）
  Device Type：Phone
```

### 步骤 3 · 配签名（必须做，否则装不上）

```
File → Project Structure → Signing Configs
  ☑ Automatically generate signature
  登录华为账号 → 自动申请调试证书
```

生成三样东西，放在 `C:\Users\<你>\.ohos\config\`：
```
*.p12      密钥库（私钥）
*.cer      应用证书
*.p7b      Profile（授权文件，声明这个 App 能装到哪些设备）
```

**为什么不手动签**：华为 ROM 会校验 pkcs7 签名，自制的 OpenHarmony 证书会被拒（错误码 9568257）。用 WPS 自动签名最省事。

### 步骤 4 · 写代码

工程结构
```
CyberTwin/
├── AppScope/              应用级配置（包名、图标、版本）
├── entry/                 主模块
│   ├── src/main/
│   │   ├── ets/           ArkTS 代码
│   │   │   ├── pages/     界面页面
│   │   │   ├── common/    业务逻辑
│   │   │   ├── skills/    技能
│   │   │   └── entryability/  应用入口
│   │   ├── cpp/           C++ 代码（NAPI）
│   │   ├── resources/     资源（图片、字符串、rawfile）
│   │   └── module.json5   模块配置（权限、Ability）
│   └── libs/              预编译 .so 库
├── build-profile.json5    构建与签名配置
└── oh-package.json5       依赖声明
```

### 步骤 5 · 编译

命令行（推荐，能自动化）
```bash
export DEVECO_SDK_HOME="E:/AILDE/apps/DevEco Studio/sdk"
export NODE_HOME="E:/AILDE/apps/DevEco Studio/tools/node"
export PATH="$NODE_HOME:$PATH"

cd CyberTwin
"E:/AILDE/apps/DevEco Studio/tools/hvigor/bin/hvigorw" \
  --mode module -p product=default assembleHap --no-daemon
```

产物：`entry/build/default/outputs/default/entry-default-signed.hap`

**常见编译错误**
```
NODE_HOME is not set              环境变量没配
00303116 storePassword length<32  签名配置里填的是明文密码，要用 DevEco 加密后的串
aar/so 依赖不合法的依赖            oh-package.json5 里 file: 路径写法错
arkts-no-untyped-obj-literals     对象字面量必须对应显式声明的接口/类
Cannot use keyword 'await'        把 await 写进了非 async 函数
```

### 步骤 6 · 装机

```bash
export MSYS2_ARG_CONV_EXCL='*'
HDC="/e/AILDE/apps/DevEco Studio/sdk/default/openharmony/toolchains/hdc.exe"

# 先确认设备在线
"$HDC" list targets

# 装
"$HDC" install -r path/to/entry-default-signed.hap

# 启动
"$HDC" shell aa start -a EntryAbility -b com.oviora.cybertwin
```

**坑**：`hdc install` 失败时退出码仍然是 0，必须看 stdout 里有没有 `msg:error`。

### 步骤 7 · 调试

**看日志**
```bash
"$HDC" shell hilog -r                      # 先清空
"$HDC" shell aa start -a EntryAbility -b xxx
"$HDC" shell hilog -x | grep CyberTwin     # 过滤自己的 tag
```

代码里打日志
```ts
import { hilog } from '@kit.PerformanceAnalysisKit';
hilog.info(0xC0DE, 'CyberTwin', 'something happened x=%{public}d', x);
```
注意：**console.log 不会进 hilog**，这是新手最容易踩的。

**截图**
```bash
"$HDC" shell uitest screenCap -p /data/local/tmp/s.jpeg
"$HDC" file recv /data/local/tmp/s.jpeg local.png
```
息屏时会失败（Failed to get display pixelMap），先 `power-shell wakeup`。

**看界面结构**
```bash
"$HDC" shell uitest dumpLayout -p /data/local/tmp/d.json
"$HDC" file recv /data/local/tmp/d.json d.json
```
JSON 里每个节点有 type/text/bounds，能拿到坐标做自动化点击。

**模拟操作**
```bash
"$HDC" shell uitest uiInput click 500 800          # 点击坐标
"$HDC" shell uitest uiInput inputText 500 800 "你好"  # 输入文字
"$HDC" shell uitest uiInput keyEvent Back           # 按返回
```

### 步骤 8 · 上架（可选）

```
1. 华为 AppGallery Connect（AGC）注册开发者（个人免费，需实名）
2. 创建应用，填包名（必须和 module.json5 一致）
3. 上传 hap（需要发布证书，不是调试证书）
4. 填资料、隐私政策、截图，提交审核
```

---

## 第六部分 · 踩过的坑

按"坑 → 真相 → 教训"写。这些是真机实测出来的，不是推测。

### 坑 1 · node.rotation 是活引用

```
现象：3D 人物抽搐、劈叉、躯干折成 90 度
真相：node.rotation 返回的不是副本，是引用。
     存下来当"基准姿态"，每帧写回时会连带改掉基准 → 旋转累加
     1.2° × 30fps ≈ 4 秒折 90°
教训：存基准姿态必须深拷贝 {x,y,z,w}
```

### 坑 2 · 骨骼没人复位 → 每帧累加 3300°/s

```
现象：挥手时手臂拧成一团布，而且挥完还保持着
真相：R_Forearm 只登记进 posers 没登记进 bones，没人从基准复位，
     每帧在上一帧结果上再叠 -60°±15°
教训：任何"每帧叠加上一帧"的驱动，只要有一处漏了复位就会指数跑飞
```

### 坑 3 · 材质 alpha < 1 → 脸上出现青色斑块

```
现象：人物脸颊额头有不规则青色碎块，像裂纹
真相：不是几何裂痕。alpha=0.82 让 30 万顶点的双层表面
     （头发内侧、后脑、衣领）互相透出
教训：透明度不是免费的。遇到"模型有脏东西"先查材质
```

### 坑 4 · Morpher.targets 标注 readonly，但实际可写

```
现象：文档说 readonly，以为运行时改不了形变权重，准备换模型
真相：readonly 只锁属性引用，Record 的键值可写且能回读
     wrote=0.50 readBack=0.500
教训：类型标注不等于运行时行为。关键能力要用一行代码实测
```

### 坑 5 · console.log 不进 hilog

```
现象：代码里打了一堆 console.log，hilog 里一条都没有
真相：鸿蒙的 console 输出走另一条通道
教训：一律用 hilog.info(domain, tag, msg)
```

### 坑 6 · s.includes('方法名') 判断方法是否存在

```
现象：代码没插进去，编译报"方法不存在"
真相：这个字符串在**调用处**也出现，includes 为 true，误判"已存在"跳过了插入
     （连续犯了 5 次）
教训：判断方法存在必须匹配完整签名，如 'private xxx(): void'
```

### 坑 7 · replace 的锚点在别处也出现

```
现象：preferences 读取代码被插进了按钮的 onClick 里，编译报 pref 未定义
真相：锚点 'this.keyInput = this.cloudKey' 在 build() 里也有一处
教训：插入代码要用带足够上下文的锚点，或者干脆按行号用 sed
```

### 坑 8 · 主题切换点了没反应（两个 bug 叠加）

```
现象：点新皮肤没变化
真相：① private theme 不是 @State，改了不重渲染
     ② this.theme = theme === THEME_LIGHT ? THEME_LIGHT : THEME_DARK
        只认 LIGHT，新皮肤全被吞成 DARK
教训：一个功能完全不生效时，往往不止一个 bug
```

### 坑 9 · 代理提醒错误码误导

```
现象：publishReminder 返回 1700002「提醒数量超限」
真相：实际是通知权限没开。ANS 系统日志里有一行 notification not allowed，
     但应用层的错误码只提"数量超限"，查了半天配额
教训：平台错误码不可信时，去看系统层日志（hilog 里搜 ANS_）
```

### 坑 10 · 三方应用代理提醒配额为 0

```
现象：权限已授予、当前提醒数 0 条，仍报超限
真相：这个 ROM 对三方应用的代理提醒配额就是 0
教训：不是所有系统能力都对三方开放。查清配额再设计功能
```

### 坑 11 · 华为禁用了三方无障碍

```
现象：无障碍开关打不开，设置页不列出已安装的服务
真相：HOS 7.0 移除了三方无障碍入口；
     ACCESSIBILITY_EXTENSION_ABILITY 在 AGC 的 ACL 权限列表里搜不到
教训：涉及系统级权限的功能，先确认能不能申请到，再写代码
```

### 坑 12 · 1.7B 不执行技能指令

```
现象：说「翻译今天天气不错」，三轮都回「先生，今天天气不错。」
真相：不是 prompt 措辞问题。system 注入、user 注入、祈使句都试过
教训：小模型的指令遵循能力有硬边界。该走云端就走云端
```

### 坑 13 · 数据库加列的错误被当成正常路径

```
现象：日志里每次启动都有 SQLite: Generic error
真相：ALTER TABLE 加已存在的列会抛异常，代码 catch 掉了
教训：幂等操作要 catch，但日志要写清楚"这是预期的"，
     否则真出问题时会被淹没在噪音里
```

### 坑 14 · 日志刷屏把有用信息冲掉

```
现象：查语音识别、主动搭话、分享结果，hilog 全是空的
真相：viseme 日志每 200ms 一条（静音时也打），5 条/秒，把缓冲区冲满了
教训：日志要按需打。静音时不打，只在状态变化时打
```

---

## 附录 · 参数与文件速查

### 关键常量

```
推理      n_ctx 3072 / n_batch 512 / n_predict 768 / n_threads 6
记忆      HISTORY_ROUNDS 10 / LOCAL_PROMPT_CHARS 2400 / CLOUD_PROMPT_CHARS 6000
检索      RAG_TOPK 5 / RAG_MIN_SCORE 2.0 / RAG_CANDIDATES 1500
人格      PERSONA_MAX_CHARS 200
主动搭话  静默 10 分钟 / 每小时 2 次 / 23:00-7:00 静默 / LLM 超时 3 秒
3D        60fps（16ms）/ 粒子 9043 个 / 呼吸周期 3.6 秒 / YAW 0.25
搜索      超时 9 秒 / 取 5 条 / time_range=week
```

### 常用命令速查

```bash
# 编译
cd CyberTwin && hvigorw --mode module -p product=default assembleHap --no-daemon

# 装机
hdc install -r entry/build/default/outputs/default/entry-default-signed.hap

# 启动
hdc shell aa start -a EntryAbility -b com.oviora.cybertwin

# 清日志
hdc shell hilog -r

# 看日志（只看自己的）
hdc shell hilog -x | grep CyberTwin

# 截图
hdc shell uitest screenCap -p /data/local/tmp/s.jpeg && hdc file recv /data/local/tmp/s.jpeg s.png

# 界面结构
hdc shell uitest dumpLayout -p /data/local/tmp/d.json && hdc file recv /data/local/tmp/d.json d.json

# 点击 / 输入
hdc shell uitest uiInput click 500 800
hdc shell uitest uiInput inputText 500 800 "你好"

# 检查安装是否真的成功（退出码不可信）
hdc install -r xxx.hap 2>&1 | grep -q "install bundle successfully" && echo OK
```

### 官方文档入口

```
鸿蒙开发者文档     developer.huawei.com/consumer/cn/doc/
ArkTS 语法         → 应用开发 → ArkTS
ArkUI 组件         → 应用开发 → ArkUI
系统能力 API       → API 参考
ArkGraphics3D      → 图形 → ArkGraphics 3D
Core Speech Kit    → AI → Core Speech Kit
llama.cpp          github.com/ggml-org/llama.cpp
SearXNG            docs.searxng.org
MCP 协议           modelcontextprotocol.io
```

---

*本手册基于项目真实代码与真机日志编写。凡标「实测」的，都是真机上验证过的；没有验证的会写明。*
