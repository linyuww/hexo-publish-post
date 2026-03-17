# Hexo Publish Post Skill

[English](./README.md) | 简体中文

这个仓库按标准 skill 仓库目录组织了 `hexo-publish-post` 这个 Codex skill。

它用于把本地 Markdown 文档发布到 Hexo 博客，并自动完成以下步骤：

- 定位源 Markdown 文档和 Hexo 根目录
- 提取文章标题
- 按“手动指定 > 源 front matter > 内容推断”识别分类
- 使用 `hexo new` 创建文章
- 把 Markdown 正文写入新文章
- 保留 Hexo front matter 和归档所需的 `date`
- 执行 `hexo clean`、`hexo generate`，并按需执行 `hexo deploy`

## 仓库目录

```text
hexo-publish-post/
├── README.md
├── README.zh-CN.md
└── hexo-publish-post/
    ├── SKILL.md
    ├── agents/
    │   └── openai.yaml
    └── scripts/
        └── publish_hexo_post.ps1
```

真正的 skill 内容位于 [`hexo-publish-post/`](./hexo-publish-post) 子目录下，这样可以兼容标准 skill 安装器的 `--path hexo-publish-post` 用法。

## 安装

可以通过 Codex 的 skill-installer 从这个仓库安装：

```bash
python ~/.codex/skills/.system/skill-installer/scripts/install-skill-from-github.py \
  --repo linyuww/hexo-publish-post \
  --path hexo-publish-post
```

如果你在 Windows 上使用其他安装位置，把脚本路径改成你本机的实际路径即可。

## 使用

示例提示词：

```text
Use $hexo-publish-post to publish my latest Markdown note to my Hexo blog.
```

也可以直接执行仓库内的 PowerShell 脚本：

```powershell
powershell -ExecutionPolicy Bypass -File .\hexo-publish-post\scripts\publish_hexo_post.ps1 `
  -MarkdownPath "D:\Desktop\example.md" `
  -BlogRoot "D:\Desktop\my-blog" `
  -Deploy
```

## 依赖

- Windows PowerShell
- Node.js 和 `npx`
- 可正常工作的 Hexo 博客
- 如果要部署到 GitHub，还需要 Git 和 SSH 可用

## 说明

- 分类识别优先级为：手动指定分类、源文档 front matter 分类、内容推断。
- 归档不需要额外处理，Hexo 会根据 front matter 中的 `date` 自动生成归档页。
- 为了保持 skill 子目录结构干净，README 放在仓库根目录，而不是 skill 子目录内部。
