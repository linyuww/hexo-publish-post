param(
    [string]$MarkdownPath,
    [string]$BlogRoot,
    [string]$ScanRoot = "D:\Desktop",
    [string[]]$Categories,
    [switch]$Deploy,
    [switch]$DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8

function Read-Utf8File {
    param([Parameter(Mandatory = $true)][string]$Path)
    $encoding = New-Object System.Text.UTF8Encoding($false)
    return [System.IO.File]::ReadAllText($Path, $encoding)
}

function Write-Utf8File {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Content
    )
    $encoding = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $Content, $encoding)
}

function Normalize-StringList {
    param([AllowNull()][string[]]$Values)

    $seen = @{}
    $result = [System.Collections.Generic.List[string]]::new()
    foreach ($value in ($Values | Where-Object { $_ -ne $null })) {
        $trimmed = $value.Trim()
        if (-not $trimmed) {
            continue
        }
        if (-not $seen.ContainsKey($trimmed)) {
            $seen[$trimmed] = $true
            [void]$result.Add($trimmed)
        }
    }
    return @($result.ToArray())
}

function Get-FrontMatterScalarValue {
    param(
        [Parameter(Mandatory = $true)][string[]]$Lines,
        [Parameter(Mandatory = $true)][string]$Key
    )

    $escapedKey = [regex]::Escape($Key)
    foreach ($line in $Lines) {
        if ($line -match "^\s*$escapedKey`:\s*(.+?)\s*$") {
            return $Matches[1].Trim().Trim("'`"")
        }
    }
    return $null
}

function Get-FrontMatterListValue {
    param(
        [Parameter(Mandatory = $true)][string[]]$Lines,
        [Parameter(Mandatory = $true)][string]$Key
    )

    $escapedKey = [regex]::Escape($Key)
    for ($i = 0; $i -lt $Lines.Count; $i++) {
        if ($Lines[$i] -match "^\s*$escapedKey`:\s*(.*?)\s*$") {
            $inlineValue = $Matches[1].Trim()
            if ($inlineValue) {
                return Normalize-StringList -Values @($inlineValue.Trim("'`""))
            }

            $values = [System.Collections.Generic.List[string]]::new()
            for ($j = $i + 1; $j -lt $Lines.Count; $j++) {
                if ($Lines[$j] -match '^\s*-\s*(.+?)\s*$') {
                    [void]$values.Add($Matches[1].Trim().Trim("'`""))
                    continue
                }
                if ([string]::IsNullOrWhiteSpace($Lines[$j])) {
                    continue
                }
                break
            }
            return Normalize-StringList -Values $values.ToArray()
        }
    }

    return @()
}

function Get-DefaultCategory {
    param([Parameter(Mandatory = $true)][string]$BlogRoot)

    $configPath = Join-Path $BlogRoot "_config.yml"
    if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) {
        return "uncategorized"
    }

    try {
        $configContent = Read-Utf8File -Path $configPath
        if ($configContent -match '(?m)^\s*default_category:\s*(.+?)\s*$') {
            $value = $Matches[1].Trim().Trim("'`"")
            if ($value) {
                return $value
            }
        }
    } catch {
    }

    return "uncategorized"
}

function Test-HexoRoot {
    param([Parameter(Mandatory = $true)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
        return $false
    }

    $configPath = Join-Path $Path "_config.yml"
    $packagePath = Join-Path $Path "package.json"
    if (-not (Test-Path -LiteralPath $configPath -PathType Leaf) -or -not (Test-Path -LiteralPath $packagePath -PathType Leaf)) {
        return $false
    }

    try {
        $packageContent = Read-Utf8File -Path $packagePath
        return $packageContent -match '"hexo"'
    } catch {
        return $false
    }
}

function Resolve-HexoRoot {
    param(
        [string]$ExplicitPath,
        [Parameter(Mandatory = $true)][string]$RootToScan
    )

    if ($ExplicitPath) {
        $resolved = (Resolve-Path -LiteralPath $ExplicitPath).Path
        if (-not (Test-HexoRoot -Path $resolved)) {
            throw "Provided BlogRoot is not a valid Hexo root: $resolved"
        }
        return $resolved
    }

    $preferred = "D:\Desktop\my-blog"
    if (Test-HexoRoot -Path $preferred) {
        return $preferred
    }

    $configFiles = Get-ChildItem -Path $RootToScan -Recurse -Force -Filter "_config.yml" -File -ErrorAction SilentlyContinue
    $candidates = @()
    foreach ($file in $configFiles) {
        $candidate = $file.DirectoryName
        if (Test-HexoRoot -Path $candidate) {
            $candidates += $candidate
        }
    }

    $unique = $candidates | Sort-Object -Unique
    if ($unique.Count -eq 0) {
        throw "No Hexo root found under $RootToScan"
    }
    if ($unique.Count -gt 1) {
        throw "Multiple Hexo roots found: $($unique -join ', '). Provide -BlogRoot explicitly."
    }
    return $unique[0]
}

function Resolve-MarkdownPath {
    param(
        [string]$ExplicitPath,
        [Parameter(Mandatory = $true)][string]$RootToScan
    )

    if ($ExplicitPath) {
        return (Resolve-Path -LiteralPath $ExplicitPath).Path
    }

    $excludeMarkers = @(
        "\node_modules\",
        "\.git\",
        "\.deploy_git\",
        "\public\",
        "\.venv\",
        "\.tmpcodex\",
        "\source\_posts\"
    )

    $candidates = Get-ChildItem -Path $RootToScan -Recurse -Filter "*.md" -File -ErrorAction SilentlyContinue |
        Where-Object {
            $fullName = $_.FullName
            foreach ($marker in $excludeMarkers) {
                if ($fullName -like "*$marker*") {
                    return $false
                }
            }
            return $true
        } |
        Sort-Object LastWriteTime -Descending

    $selected = $candidates | Select-Object -First 1
    if (-not $selected) {
        throw "No Markdown file found under $RootToScan"
    }
    return $selected.FullName
}

function Parse-SourceMarkdown {
    param([Parameter(Mandatory = $true)][string]$Path)

    $content = Read-Utf8File -Path $Path
    $working = $content
    $title = $null
    $sourceCategories = @()
    $titleFromFrontMatter = $false

    if ($working -match '(?s)\A---\r?\n(.*?)\r?\n---\r?\n?') {
        $frontMatterBlock = $Matches[0]
        $frontMatterContent = $Matches[1]
        $frontMatterLines = $frontMatterContent -split "\r?\n"
        $title = Get-FrontMatterScalarValue -Lines $frontMatterLines -Key "title"
        $titleFromFrontMatter = -not [string]::IsNullOrWhiteSpace($title)
        $sourceCategories = Get-FrontMatterListValue -Lines $frontMatterLines -Key "categories"
        $working = $working.Substring($frontMatterBlock.Length)
    }

    $lines = [System.Collections.Generic.List[string]]::new()
    foreach ($line in ($working -split "\r?\n")) {
        [void]$lines.Add($line)
    }

    $firstMeaningful = -1
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if (-not [string]::IsNullOrWhiteSpace($lines[$i])) {
            $firstMeaningful = $i
            break
        }
    }

    if ($firstMeaningful -ge 0 -and $lines[$firstMeaningful] -match '^\s*#\s+(.+?)\s*$') {
        $headingTitle = $Matches[1].Trim()
        if (-not $title) {
            $title = $headingTitle
        }
        if ((-not $titleFromFrontMatter) -or ($headingTitle -eq $title)) {
            $lines.RemoveAt($firstMeaningful)
            while ($firstMeaningful -lt $lines.Count -and [string]::IsNullOrWhiteSpace($lines[$firstMeaningful])) {
                $lines.RemoveAt($firstMeaningful)
            }
        }
    }

    if (-not $title) {
        $title = [System.IO.Path]::GetFileNameWithoutExtension($Path)
    }

    $body = [string]::Join("`r`n", $lines)
    return @{
        Title = $title
        Body = $body.TrimStart("`r", "`n")
        Categories = @(Normalize-StringList -Values $sourceCategories)
    }
}

function Get-ContentCategoryScores {
    param(
        [Parameter(Mandatory = $true)][string]$Title,
        [Parameter(Mandatory = $true)][string]$Body
    )

    $bodyPreview = $Body
    if ($bodyPreview.Length -gt 8000) {
        $bodyPreview = $bodyPreview.Substring(0, 8000)
    }

    $titleText = $Title.ToLowerInvariant()
    $bodyText = $bodyPreview.ToLowerInvariant()

    $rules = @(
        @{
            Name = "面试"
            Patterns = @("面试", "八股", "笔试", "校招", "实习", "offer", "腾讯", "字节", "金山", "阿里", "美团")
        },
        @{
            Name = "工具与环境"
            Patterns = @("docker", "wsl", "vscode", "ssh", "git", "github", "nginx", "ngnix", "mysql", "openvpn", "代理", "安装", "配置", "环境", "zsh", "conda", "python环境", "虚拟环境")
        },
        @{
            Name = "操作系统"
            Patterns = @("操作系统", "os", "xv6", "fork", "exec", "内核", "进程", "线程", "并发", "死锁", "调度", "系统调用", "shell", "虚拟地址")
        },
        @{
            Name = "算法与数据结构"
            Patterns = @("算法", "数据结构", "dfs", "bfs", "回溯", "双指针", "链表", "树", "图", "并查集", "动态规划", "贪心", "二分", "排序", "递归", "哈希", "n 数之和", "红黑树", "堆", "剪枝")
        },
        @{
            Name = "C++"
            Patterns = @("c++", "cpp", "stl", "vector", "map", "unordered", "lambda", "模板", "智能指针", "引用", "指针", "虚函数", "继承", "重载", "operator<", "setprecision", "cin", "cout")
        }
    )

    $scores = @{}
    foreach ($rule in $rules) {
        $score = 0
        foreach ($pattern in $rule.Patterns) {
            $escaped = [regex]::Escape($pattern.ToLowerInvariant())
            $score += ([regex]::Matches($titleText, $escaped)).Count * 3
            $score += ([regex]::Matches($bodyText, $escaped)).Count
        }
        $scores[$rule.Name] = $score
    }

    if ($bodyText -match 'vector|unordered_map|unordered_set|cin|cout|lambda') {
        $scores["C++"] += 2
    }
    if ($bodyText -match 'dfs|bfs|回溯|双指针|动态规划|贪心|剪枝|n 数之和') {
        $scores["算法与数据结构"] += 2
    }

    return $scores
}

function Infer-Categories {
    param(
        [Parameter(Mandatory = $true)][string]$Title,
        [Parameter(Mandatory = $true)][string]$Body,
        [Parameter(Mandatory = $true)][string]$FallbackCategory
    )

    $scores = Get-ContentCategoryScores -Title $Title -Body $Body
    $ranked = @(
        $scores.GetEnumerator() |
            Sort-Object -Property @(
                @{ Expression = "Value"; Descending = $true },
                @{ Expression = "Name"; Descending = $false }
            )
    )
    if (-not $ranked -or $ranked[0].Value -le 0) {
        return @(Normalize-StringList -Values @($FallbackCategory))
    }

    $selected = [System.Collections.Generic.List[string]]::new()
    [void]$selected.Add($ranked[0].Name)

    if ($ranked.Count -gt 1) {
        $secondThreshold = [Math]::Max(3, [Math]::Floor($ranked[0].Value * 0.75))
        if ($ranked[1].Value -ge $secondThreshold) {
            [void]$selected.Add($ranked[1].Name)
        }
    }

    return @(Normalize-StringList -Values $selected.ToArray())
}

function Resolve-Categories {
    param(
        [AllowNull()][string[]]$ExplicitCategories,
        [AllowNull()][string[]]$SourceCategories,
        [Parameter(Mandatory = $true)][string]$Title,
        [Parameter(Mandatory = $true)][string]$Body,
        [Parameter(Mandatory = $true)][string]$FallbackCategory
    )

    $explicit = @(Normalize-StringList -Values $ExplicitCategories)
    if ($explicit.Count -gt 0) {
        return @{
            Categories = $explicit
            Source = "explicit"
        }
    }

    $source = @(Normalize-StringList -Values $SourceCategories)
    if ($source.Count -gt 0) {
        return @{
            Categories = $source
            Source = "source-front-matter"
        }
    }

    $inferred = @(Infer-Categories -Title $Title -Body $Body -FallbackCategory $FallbackCategory)
    if ($inferred.Count -gt 0) {
        return @{
            Categories = $inferred
            Source = if ($inferred.Count -eq 1 -and $inferred[0] -eq $FallbackCategory) { "default" } else { "inferred" }
        }
    }

    return @{
        Categories = @($FallbackCategory)
        Source = "default"
    }
}

function Get-PostPathFromHexoOutput {
    param(
        [Parameter(Mandatory = $true)][string]$Output,
        [Parameter(Mandatory = $true)][string]$BlogRoot,
        [Parameter(Mandatory = $true)][string]$Title
    )

    $match = [regex]::Match($Output, 'Created:\s*(.+)')
    if ($match.Success) {
        return $match.Groups[1].Value.Trim()
    }

    $fallback = Join-Path $BlogRoot ("source\_posts\" + $Title + ".md")
    if (Test-Path -LiteralPath $fallback -PathType Leaf) {
        return $fallback
    }

    throw "Unable to determine created Hexo post path."
}

function Merge-HexoPost {
    param(
        [Parameter(Mandatory = $true)][string]$PostPath,
        [Parameter(Mandatory = $true)][string]$Body,
        [Parameter(Mandatory = $true)][string[]]$Categories
    )

    $postContent = Read-Utf8File -Path $PostPath
    $frontMatterMatch = [regex]::Match($postContent, '(?s)\A---\r?\n(.*?)\r?\n---\r?\n?')
    if (-not $frontMatterMatch.Success) {
        throw "Generated post does not contain Hexo front matter: $PostPath"
    }

    $frontMatterLines = [System.Collections.Generic.List[string]]::new()
    foreach ($line in ($frontMatterMatch.Groups[1].Value -split "\r?\n")) {
        [void]$frontMatterLines.Add($line)
    }

    for ($i = 0; $i -lt $frontMatterLines.Count; $i++) {
        if ($frontMatterLines[$i] -match '^\s*categories:\s*(.*?)\s*$') {
            $frontMatterLines.RemoveAt($i)
            while ($i -lt $frontMatterLines.Count -and $frontMatterLines[$i] -match '^\s*-\s*(.+?)\s*$') {
                $frontMatterLines.RemoveAt($i)
            }
            break
        }
    }

    $insertIndex = $frontMatterLines.Count
    for ($i = 0; $i -lt $frontMatterLines.Count; $i++) {
        if ($frontMatterLines[$i] -match '^\s*tags:\s*(.*?)\s*$') {
            $insertIndex = $i + 1
            while ($insertIndex -lt $frontMatterLines.Count -and $frontMatterLines[$insertIndex] -match '^\s*-\s*(.+?)\s*$') {
                $insertIndex++
            }
            break
        }
    }

    $categoryLines = [System.Collections.Generic.List[string]]::new()
    [void]$categoryLines.Add("categories:")
    foreach ($category in (Normalize-StringList -Values $Categories)) {
        [void]$categoryLines.Add("  - $category")
    }

    for ($i = $categoryLines.Count - 1; $i -ge 0; $i--) {
        $frontMatterLines.Insert($insertIndex, $categoryLines[$i])
    }

    $frontMatter = "---`r`n" + ([string]::Join("`r`n", $frontMatterLines)) + "`r`n---"
    $merged = $frontMatter
    if (-not [string]::IsNullOrWhiteSpace($Body)) {
        $merged += "`r`n`r`n" + $Body.TrimStart("`r", "`n")
    } else {
        $merged += "`r`n"
    }

    Write-Utf8File -Path $PostPath -Content $merged
}

$resolvedBlogRoot = Resolve-HexoRoot -ExplicitPath $BlogRoot -RootToScan $ScanRoot
$resolvedMarkdownPath = Resolve-MarkdownPath -ExplicitPath $MarkdownPath -RootToScan $ScanRoot
$parsedSource = Parse-SourceMarkdown -Path $resolvedMarkdownPath
$defaultCategory = Get-DefaultCategory -BlogRoot $resolvedBlogRoot
$resolvedCategories = Resolve-Categories -ExplicitCategories $Categories -SourceCategories $parsedSource.Categories -Title $parsedSource.Title -Body $parsedSource.Body -FallbackCategory $defaultCategory

Write-Host "MarkdownPath: $resolvedMarkdownPath"
Write-Host "BlogRoot: $resolvedBlogRoot"
Write-Host "Title: $($parsedSource.Title)"
Write-Host "Categories: $($resolvedCategories.Categories -join ', ')"
Write-Host "CategorySource: $($resolvedCategories.Source)"
Write-Host "Archive: enabled by Hexo date-based archives"
Write-Host "Deploy: $Deploy"

if ($DryRun) {
    Write-Host "Dry run complete. No files were modified."
    exit 0
}

Push-Location $resolvedBlogRoot
try {
    $createOutput = (& npx hexo new post $parsedSource.Title 2>&1 | Out-String)
    if ($LASTEXITCODE -ne 0) {
        throw "hexo new failed:`n$createOutput"
    }

    $postPath = Get-PostPathFromHexoOutput -Output $createOutput -BlogRoot $resolvedBlogRoot -Title $parsedSource.Title
    Merge-HexoPost -PostPath $postPath -Body $parsedSource.Body -Categories $resolvedCategories.Categories
    Write-Host "PostPath: $postPath"

    $cleanOutput = (& npx hexo clean 2>&1 | Out-String)
    if ($LASTEXITCODE -ne 0) {
        throw "hexo clean failed:`n$cleanOutput"
    }

    $generateOutput = (& npx hexo generate 2>&1 | Out-String)
    if ($LASTEXITCODE -ne 0) {
        throw "hexo generate failed:`n$generateOutput"
    }

    if ($Deploy) {
        $deployOutput = (& npx hexo deploy 2>&1 | Out-String)
        if ($LASTEXITCODE -ne 0) {
            throw "hexo deploy failed:`n$deployOutput"
        }
        Write-Host $deployOutput.Trim()
    } else {
        Write-Host "Generate completed. Deploy skipped."
    }
} finally {
    Pop-Location
}


