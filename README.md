# 单词听写 WordDictation

一个 iOS 单词听写应用：选定词库范围 → App 朗读单词 → 用户手写或键盘输入 → 自动判断正误。

## 功能特性

- **分级内置词库**：小学 / 初中 / 高中 / CET-4 / CET-6，开箱即用
- **自定义词库导入**：支持 CSV 文件导入自己的词表
- **两种输入方式**：
  - **手写识别**：PencilKit 画板 + Vision OCR，手写单词自动识别后判断
  - **键盘输入**：TextField 直接输入拼写
- **灵活的听写范围**：全部 / 指定起止序号 / 随机抽取 N 个
- **多种朗读模式**：仅单词 / 单词+中文释义 / 单词+英文例句
- **发音可调**：美式 / 英式，语速可调
- **听写历史**：记录每次成绩，支持错题重练
- **完全离线**：无网络请求、无账号、无追踪，符合 App Store 隐私要求

## 技术栈

| 能力 | 框架 |
|------|------|
| UI | SwiftUI（iOS 16+） |
| 语音朗读 | AVFoundation / AVSpeechSynthesizer |
| 手写画板 | PencilKit |
| 手写识别 | Vision / VNRecognizeTextRequest |
| 数据持久化 | Codable + JSON（Documents 目录） |

## 项目结构

```
WordDictation/
├── WordDictation/
│   ├── App/
│   │   ├── WordDictationApp.swift      # @main 入口
│   │   └── ContentView.swift           # TabView 根视图
│   ├── Models/
│   │   ├── Word.swift                  # 单词模型
│   │   ├── WordBook.swift              # 词库模型
│   │   └── QuizSession.swift           # 听写会话 + 单题记录
│   ├── Data/
│   │   ├── WordLibraryStore.swift      # 词库管理（内置 + 自定义）
│   │   ├── CSVImporter.swift           # CSV 解析器
│   │   ├── primary_words.json          # 小学词库（30 词）
│   │   ├── middle_words.json           # 初中词库（40 词）
│   │   ├── high_words.json             # 高中词库（50 词）
│   │   ├── cet4_words.json             # CET-4 词库（60 词）
│   │   └── cet6_words.json             # CET-6 词库（50 词）
│   ├── Services/
│   │   ├── SpeechService.swift         # 语音朗读封装
│   │   ├── HandwritingRecognizer.swift # Vision 手写识别
│   │   ├── AnswerChecker.swift         # 答案判断（含编辑距离容错）
│   │   └── HistoryStore.swift          # 历史成绩持久化
│   ├── Views/
│   │   ├── HomeView.swift              # 主菜单
│   │   ├── WordBookSelectionView.swift # 词库/范围/模式选择
│   │   ├── DictationView.swift         # 听写主界面（核心）
│   │   ├── HandwritingCanvasView.swift # PencilKit 画板包装
│   │   ├── ResultView.swift            # 结果统计 + 错题列表
│   │   ├── HistoryView.swift           # 历史成绩列表
│   │   ├── ImportView.swift            # CSV 导入
│   │   └── SettingsView.swift          # 发音/语速/词库管理
│   └── Resources/
│       ├── Info.plist                  # 应用配置
│       └── Assets.xcassets/            # App 图标（需自备）
├── PrivacyPolicy.md                    # 上架用隐私政策
└── README.md                           # 本文件
```

## Xcode 项目搭建步骤

本项目只提供源码，不包含 `.xcodeproj`。按以下步骤在 Xcode 中创建工程并导入源码：

### 1. 新建项目

1. 打开 Xcode → File → New → Project
2. 选 **iOS** → **App** → Next
3. 填写：
   - **Product Name**：`WordDictation`
   - **Interface**：`SwiftUI`
   - **Language**：`Swift`
   - **Storage**：`None`（本应用用 Codable JSON，不需要 Core Data）
   - **Include Tests**：按需勾选
4. 保存到任意目录

### 2. 替换源码

1. 在 Xcode 项目导航器中，删除自动生成的 `WordDictationApp.swift`、`ContentView.swift`、`Assets.xcassets`（保留 Assets 但清空内容也行）
2. 把本项目的 `WordDictation/` 目录下所有 `.swift` 文件和 `Data/*.json` 文件**拖入** Xcode 对应的 Group
   - 勾选 **Copy items if needed**
   - 勾选 **Create groups**
   - 确保所有文件都加入 target
3. 把 `Info.plist` 内容合并到 target 的 Info 设置中（Xcode 13+ 默认不生成 Info.plist 文件，需在 Build Settings → Info.plist Path 指定，或直接把上述 key 在 target Info 面板里逐条添加）

### 3. 添加词库资源

5 个 `*_words.json` 必须加入 **Copy Bundle Resources**（Build Phases → Copy Bundle Resources），否则运行时词库加载为空。

### 4. 配置 Bundle Identifier

在 Signing & Capabilities 中设置 Bundle Identifier（如 `com.yourname.worddictation`），配置开发者账号签名。

### 5. 运行

选真机或模拟器（iOS 16+），Cmd+R 运行。

## 词库 JSON 格式

内置词库用 JSON 数组，每个对象字段：

```json
{
  "spelling": "apple",
  "phonetic": "/ˈæp.əl/",
  "partOfSpeech": "n.",
  "meaning": "苹果",
  "example": "I eat an apple every day.",
  "level": "primary"
}
```

- `spelling`、`meaning` 必填
- 其余字段可省略（会用默认值）
- `level` 对应 `WordBook.Level`：`primary` / `middle` / `high` / `cet4` / `cet6` / `custom`

## CSV 导入格式

支持两种格式（字段顺序固定）：

**完整格式**（5 列）：
```csv
spelling,meaning,phonetic,pos,example
apple,苹果,/ˈæp.əl/,n.,I eat an apple every day.
```

**最小格式**（2 列）：
```csv
spelling,meaning
apple,苹果
banana,香蕉
```

- 分隔符：逗号 `,` 或分号 `;` 均可
- 表头行（含 `spelling` 或 `word` 关键字）自动跳过
- 重复单词自动去重（按拼写小写）
- 支持 UTF-8 和 GBK 编码
- 字段两端的双引号自动去除

## 上架 App Store 清单

### 必备材料

- [ ] **App 图标**：1024×1024 AppIcon，以及各尺寸（Xcode 14+ 单尺寸即可自动生成）
- [ ] **截图**：至少 6.7 寸（iPhone 15 Pro Max）和 6.5 寸两套；如支持 iPad 还需 iPad 截图
- [ ] **应用描述**：中英文
- [ ] **关键词**：单词听写、听写、英语学习、手写识别
- [ ] **隐私政策 URL**：把 `PrivacyPolicy.md` 发布到任意可访问的网页（GitHub Pages 即可）
- [ ] **支持 URL**：开发者联系方式页面

### App Store Connect 配置

- **类别**：`Education`（教育）
- **子类别**：可选
- **年龄分级**：无不良内容，全年龄段
- **儿童类别**：可选勾选。本应用无网络、无追踪、无广告，符合儿童类别要求；勾选后审核更严格但可获得儿童专区曝光
- **隐私问卷**（App Privacy）：
  - Data Types Collected：**None**（不收集任何数据）
  - 即便使用了 AVSpeech、Vision，这些是系统 API，不视为应用收集数据

### 审核注意

1. **手写识别准确率**：审核员可能不熟悉手写英文，建议在审核备注中说明"识别使用 iOS 系统 Vision 框架，识别准确率取决于手写清晰度"
2. **离线声明**：在审核备注中明确"本应用完全离线运行，无网络请求"，加速隐私审核
3. **演示账号**：不需要（无账号系统）
4. **恢复购买**：不需要（无内购）

## 测试建议

### 单元测试重点

- `AnswerChecker`：精确匹配、大小写、空格、标点、编辑距离容错
- `CSVImporter`：UTF-8/GBK、表头跳过、去重、字段缺失容错
- `WordBook.slice / random`：边界值

### UI 测试重点

- 键盘输入流程：朗读 → 输入 → 提交 → 对错反馈 → 下一题
- 手写流程：书写 → 识别 → 确认 → 提交
- 错题重练：结果页 → 重练 → 新会话
- CSV 导入：选文件 → 预览 → 保存 → 首页列表可见

## 扩展方向（后续迭代）

- [ ] 词库在线更新（需引入网络，会改变隐私定位）
- [ ] 错题本（跨会话聚合错题）
- [ ] 学习计划（每日 N 词、艾宾浩斯复习）
- [ ] 多用户/家庭共享
- [ ] 听写语音导出（mp3）
- [ ] iPad 横屏优化布局
- [ ] 完整词库接入（ECDICT 等开源词库批量转换）

## 许可证

本项目源码可自由使用、修改、分发。词库内容为常见基础词汇，可商用。

---

**开发者提示**：首次运行如果词库为空，检查 `*_words.json` 是否正确加入 Copy Bundle Resources。
