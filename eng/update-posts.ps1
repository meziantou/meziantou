<#
.SYNOPSIS
Updates the list of recent blog posts in the README (.github/workflows/update-posts.yml).

.DESCRIPTION
Downloads the RSS feed and replaces the lines between <!--START_SECTION:name--> and <!--END_SECTION:name--> with a
Markdown list of the most recent posts, in the order of the feed. The rest of the file is unchanged.

Fails without modifying the file when the feed cannot be downloaded or has no valid posts, or when the section is missing.
#>
param(
    [string]$FeedUrl = 'https://www.meziantou.net/feed.rss',

    [string]$Path = (Join-Path $PSScriptRoot '..' 'README.md'),

    # The name of the section of the README to replace
    [string]$Section = 'feed',

    [ValidateRange(1, 100)]
    [int]$MaxPosts = 10
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

# Loaded from the raw bytes, so that the XML parser detects the encoding: the response does not declare a charset
$response = Invoke-WebRequest -Uri $FeedUrl -MaximumRetryCount 3 -RetryIntervalSec 10 -TimeoutSec 60
$response.RawContentStream.Position = 0
$feed = [System.Xml.XmlDocument]::new()
$feed.Load($response.RawContentStream)

$lines = foreach ($item in $feed.SelectNodes('/rss/channel/item') | Select-Object -First $MaxPosts) {
    $title = "$($item.SelectSingleNode('title')?.InnerText)".Trim() -replace '\s+', ' '
    $link = "$($item.SelectSingleNode('link')?.InnerText)".Trim()
    if (-not $title) {
        throw "A post of the feed has no title (link: '$link')"
    }

    $uri = $null
    if (-not [Uri]::TryCreate($link, [UriKind]::Absolute, [ref]$uri) -or $uri.Scheme -notin 'http', 'https') {
        throw "The post '$title' has an invalid link: '$link'"
    }

    # Escape the characters that Markdown would interpret in the text or in the destination of the link
    $title = $title -replace '[\\`*_~\[\]<>&]', '\$0'
    $url = $uri.AbsoluteUri.Replace('(', '%28').Replace(')', '%29')
    "* [$title]($url)"
}

if (-not $lines) {
    throw "The feed '$FeedUrl' has no posts"
}

$Path = Convert-Path -LiteralPath $Path
$content = [System.IO.File]::ReadAllText($Path)

$startMarker = "<!--START_SECTION:$Section-->"
$endMarker = "<!--END_SECTION:$Section-->"
$start = $content.IndexOf($startMarker, [StringComparison]::Ordinal)
$end = $start -lt 0 ? -1 : $content.IndexOf($endMarker, $start, [StringComparison]::Ordinal)
if ($end -lt 0) {
    throw "The section '$Section' was not found in '$Path'"
}

$newContent = $content.Substring(0, $start + $startMarker.Length) + "`n" + ($lines -join "`n") + "`n" + $content.Substring($end)
if ($newContent -ceq $content) {
    Write-Host "'$Path' is already up to date"
    return
}

[System.IO.File]::WriteAllText($Path, $newContent)
Write-Host "Updated '$Path' with $(@($lines).Count) posts"
