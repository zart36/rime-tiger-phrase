# 资源来源与许可

## 本项目的许可

本项目的配置、代码、文档、语言模型与统计索引中的原创部分采用 [CC BY 4.0](LICENSE)。再发布时请署名「Rime 虎码字词句」，保留许可链接，并注明所作修改。第三方材料适用各自的许可和条款。

## 胖虎方案与虎码词典

「胖虎」输入方案由 Hertz Hwang 编写。原仓库为 [hertz-hwang/Rime-tiger_code](https://github.com/hertz-hwang/Rime-tiger_code)（历史地址）。

本方案沿用原版的配置、虎码词典、字符表和 Lua 组件，重新整理了字词编码与候选顺序，调整了连打、分段选词和辅助输入功能。相关资源及由虎码词典生成的编码索引沿用原署名和 [CC BY 4.0 许可](LICENSE)。

## 辅助输入资源

| 资源 | 来源与许可 |
| --- | --- |
| 拼音反查 | 词典来自 [amzxyz/RIME-LMDG](https://github.com/amzxyz/RIME-LMDG)，源文件标注 [CC BY 4.0](LICENSE)。 |
| 英文、快捷符号与颜文字 | 随胖虎方案提供，词典标注 [CC BY 4.0](LICENSE)。 |
| 简繁转换 | 胖虎方案收录的 [OpenCC](https://github.com/BYVoid/OpenCC) 字词映射，原始数据采用 [Apache 2.0](LICENSES/Apache-2.0.txt)。 |
| emoji 联想与查询 | 在胖虎关联词表的基础上整理中文触发词。表情序列、分类、名称和关键词参考 [Unicode Emoji 16.0](https://www.unicode.org/Public/emoji/16.0/emoji-test.txt) 与 CLDR 46.1 的[中文标注](https://github.com/unicode-org/cldr/tree/release-46-1/common/annotations)和[派生标注](https://github.com/unicode-org/cldr/blob/release-46-1/common/annotationsDerived/zh.xml)。[Unicode 许可](https://www.unicode.org/license.txt) · [随包副本](LICENSES/Unicode-3.0.txt) |

## 语言模型与语料

本项目结合虎码词典、中文语料和输入反馈，独立训练了本地语言模型。随包提供的 `tiger-round6.gram` 用于组句，字词频率、短语、分段和预测词表用于候选排序及输入辅助。`lua/tiger/joins.bin` 保存词语强度，`clauses_1.bin` 和 `clauses_2.bin` 保存句首、句尾与句内搭配统计。

以下语料用于训练或提取统计信息，包内不含原始语料集。原文、标注与数据整理项目的许可范围可能不同。

### 对话与日常表达

| 来源 | 作者、用途与许可 |
| --- | --- |
| [CrossWOZ](https://github.com/thu-coai/CrossWOZ) | 清华大学中文任务型对话语料。项目附 [Apache 2.0](LICENSES/Apache-2.0.txt)，[ConvLab-2](https://github.com/thu-coai/ConvLab-2) 的数据说明另列 [CC BY 4.0](LICENSE)。 |
| [KdConv](https://github.com/thu-coai/KdConv/tree/653db76432de09a004ba708a68f8bbd5500e6bec) | 清华大学 CoAI 团队的中文多领域对话语料。[Apache 2.0](LICENSES/Apache-2.0.txt) |
| [LCCC-base](https://github.com/thu-coai/CDial-GPT) | 清华大学 CoAI 团队发布的中文对话语料，用于短句排序、搭配统计、分段选词和预测。[数据说明](https://huggingface.co/datasets/thu-coai/lccc/blob/main/lccc.py)标注 MIT。[CDial-GPT 项目许可](LICENSES/CDial-GPT-MIT.txt) |
| [Tatoeba 普通话例句](https://tatoeba.org/en/downloads) | 贡献者及原句链接见[随包署名清单](LICENSES/Tatoeba-independent-attribution.tsv)。例句采用 [CC BY 2.0 FR](https://creativecommons.org/licenses/by/2.0/fr/)，部分为 CC0。 |
| [MASSIVE 1.1](https://github.com/alexa/massive) | Amazon 及 SLURP 贡献者提供的语料，使用其中日程、邮件等场景的简体中文请求。[署名说明](LICENSES/MASSIVE-NOTICE.md) · [CC BY 4.0](LICENSE) |
| [MozTW 语句集](https://github.com/moztw/cc0-sentences/tree/b473f2a3ee52920dce26d86cc02117479e257c18) | MozTW 与原语句贡献者提供的社区和国语会话文本，转为简体使用。[CC0](LICENSES/MozTW-CC0.md) |

### 通用中文与专业文本

| 来源 | 作者、用途与许可 |
| --- | --- |
| [UD Chinese GSDSimp r2.17](https://github.com/UniversalDependencies/UD_Chinese-GSDSimp/tree/r2.17) | Peng Qi、Koichi Yasuoka 等贡献者整理的简体中文树库。标注采用 CC BY-SA 4.0，原文权利见[项目说明](https://universaldependencies.org/treebanks/zh_gsdsimp/index.html)。 |
| [News Commentary v18.1](https://www2.statmt.org/wmt24/mtdata/) | WMT 提供的中文新闻评论，用于语言统计。文章权利归原作者及出版方。 |
| [中文维基百科](https://huggingface.co/datasets/0xDing/wikipedia-cn-20230720-filtered/tree/4cef256a3f426ae1d3f6930c8cd59a32d785d99d) | 中文维基百科贡献者的条目，使用 2023-07-20 文本快照的公开整理版。[CC BY-SA 3.0](LICENSES/CC-BY-SA-3.0.txt) |
| [中文问答语料](https://github.com/brightmart/nlp_chinese_corpus) | Bright Xu 整理的 webtext2019zh 和 baike2018qa，使用[训练集副本](https://huggingface.co/datasets/ZhouLV/Chinese-Train-Datasets/tree/466fb5264d711e8516606eaffe60eb2ca5d37155)统计字词搭配。[整理项目的 MIT 许可](LICENSES/NLP-Chinese-Corpus-MIT.txt)，问答原文权利归各自权利人。 |
| [智源行业语料](https://huggingface.co/datasets/BAAI/IndustryCorpus) | 北京智源人工智能研究院发布的[新闻](https://huggingface.co/datasets/BAAI/IndustryCorpus_news)、[文学](https://huggingface.co/datasets/BAAI/IndustryCorpus_literature)和[法律](https://huggingface.co/datasets/BAAI/IndustryCorpus_law)数据集，用于中文搭配统计。数据集标注 [Apache 2.0](LICENSES/Apache-2.0.txt)。 |

### 技术文档与本地化

| 来源 | 作者、用途与许可 |
| --- | --- |
| [Python 3.13 中文文档](https://github.com/python/python-docs-zh-cn/tree/6af4d9980285f7c779e808103234bb2ad1d9a013) | Python Software Foundation 及简体中文翻译贡献者的教程、参考手册和部分标准库文档。[PSF License Version 2 与文档许可](https://docs.python.org/zh-cn/3.13/license.html) |
| [TiDB 中文文档](https://github.com/pingcap/docs-cn/tree/2bfa3ad9ff5464ee8a70d93d7137e0105d878631) | PingCAP 及文档贡献者的技术说明。[CC BY-SA 3.0](LICENSES/CC-BY-SA-3.0.txt) |
| [Kubernetes 中文文档](https://github.com/kubernetes/website/tree/be58364903ad78d60314019b81759f05c33b4af5/content/zh-cn/docs) | Kubernetes 文档贡献者的操作说明和概念文档。[CC BY 4.0](LICENSE) |
| [《Rust 程序设计语言》中文版](https://github.com/rust-lang-cn/book-cn/tree/cde74c448e301ce8ac7960a0d3dc879efd83635d) | Rust 项目及中文翻译贡献者的书稿。[MIT](LICENSES/Rust-book-MIT.txt) · [Apache 2.0](LICENSES/Apache-2.0.txt) |
| [Thunderbird 中文本地化](https://github.com/thunderbird/thunderbird-l10n/tree/d29b496bc3c413b225ab46cc5e3354a2e0945410/zh-CN) | Mozilla、Thunderbird 和简体中文本地化贡献者的日历、邮件界面译文。[MPL 2.0](LICENSES/Thunderbird-MPL-2.0.txt) |
