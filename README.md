# Hexo Publish Post Skill

English | [简体中文](./README.zh-CN.md)

This repository packages the `hexo-publish-post` Codex skill in a standard skill-repo layout.

The skill publishes a local Markdown document to a Hexo blog by:

- locating the source Markdown file and Hexo root
- deriving the post title
- resolving categories from explicit input, source front matter, or content inference
- creating the Hexo post with `hexo new`
- copying the Markdown body into the generated post
- preserving Hexo front matter and archive-friendly `date`
- running `hexo clean`, `hexo generate`, and optionally `hexo deploy`

## Repository Layout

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

The skill itself lives under [`hexo-publish-post/`](./hexo-publish-post).

## Install

With the Codex skill installer, install the skill from this repo path:

```bash
python ~/.codex/skills/.system/skill-installer/scripts/install-skill-from-github.py \
  --repo linyuww/hexo-publish-post \
  --path hexo-publish-post
```

If you use Windows and the installer lives in a different location, adjust the script path accordingly.

## Use

Example prompt:

```text
Use $hexo-publish-post to publish my latest Markdown note to my Hexo blog.
```

The bundled PowerShell script can also be run directly:

```powershell
powershell -ExecutionPolicy Bypass -File .\hexo-publish-post\scripts\publish_hexo_post.ps1 `
  -MarkdownPath "D:\Desktop\example.md" `
  -BlogRoot "D:\Desktop\my-blog" `
  -Deploy
```

## Requirements

- Windows PowerShell
- Node.js and `npx`
- A working Hexo blog
- Git and SSH access if deployment pushes to GitHub

## Notes

- Category resolution order is: explicit categories, source front matter categories, then content inference.
- Archive inclusion is handled by Hexo automatically through the generated `date` field.
- The skill directory intentionally avoids extra documentation files; repository-level README files are kept at the repo root.
