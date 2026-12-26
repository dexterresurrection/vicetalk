# The compiled files of the exe build are kept for the next one: a change of our few files then costs minutes, not three hours.
#   tree.ps1 -Do prepare -Src <tdesktop> -Libs <libraries> -Saved <folder with tree-*.7z.*, manifest.txt, about.txt> -Key <text>
#            after apply.py, before configure: every source gets one old date (a fresh clone is newer than any object file, MSBuild
#            goes by dates); when the saved tree is of the same compiler, paths and libraries it is unpacked and only the sources
#            that differ from its manifest get the present date. Anything unexpected — a full build, as without the saved tree.
#   tree.ps1 -Do save    … after a successful build: <Src>\out without the programs → <Saved>, in volumes under 2 GB (a release's limit)
param([string]$Do, [string]$Src, [string]$Libs, [string]$Saved, [string]$Key)
$ErrorActionPreference = 'Stop'
$old = [datetime]::SpecifyKind('2020-01-01T00:00:00', 'Utc')
$Src = (Resolve-Path $Src).Path; New-Item -ItemType Directory -Force $Saved | Out-Null; $Saved = (Resolve-Path $Saved).Path

function sources {   # «hash path» of every source: Telegram's own, the submodules', ours
  Push-Location $Src
  try {
    $files = [IO.Directory]::EnumerateFiles($Src, '*', 'AllDirectories') | ForEach-Object { $_.Substring($Src.Length + 1).Replace('\', '/') } |
      Where-Object { $_ -notmatch '^out/' -and $_ -notmatch '(^|/)\.git(/|$)' -and $_ -notmatch '(^|/)__pycache__/' }
    $list = "$Saved\list.tmp"; [IO.File]::WriteAllLines($list, [string[]]$files)
    $hashes = Get-Content $list | git hash-object --no-filters --stdin-paths
    if (@($hashes).Count -ne @($files).Count) { throw "hashes $(@($hashes).Count), files $(@($files).Count)" }
    Remove-Item $list
    $i = 0; foreach ($f in $files) { "$($hashes[$i]) $f"; $i++ }
  } finally { Pop-Location }
}
function set-old($root) {
  $n = 0
  foreach ($f in [IO.Directory]::EnumerateFiles($root, '*', 'AllDirectories')) {
    if ($f -match '\\\.git\\') { continue }
    try { [IO.File]::SetLastWriteTimeUtc($f, $old); $n++ } catch { [IO.File]::SetAttributes($f, 'Normal'); [IO.File]::SetLastWriteTimeUtc($f, $old); $n++ }
  }
  $n
}

if ($Do -eq 'prepare') {
  try {
  $t = Get-Date
  $now = @(sources)
  Write-Host "sources $($now.Count), dates set: $(set-old $Src) + libraries $(if ($Libs) { set-old $Libs }) in $([int]((Get-Date) - $t).TotalSeconds) s"
  $have = (Test-Path "$Saved\about.txt") -and (Test-Path "$Saved\manifest.txt") -and (Test-Path "$Saved\tree.7z.001")
  if (-not $have) { Write-Host 'TREE full build: nothing is saved' }
  elseif ("$(Get-Content "$Saved\about.txt" -Raw)".Trim() -ne $Key.Trim()) { Write-Host "TREE full build: the saved one is of another compiler, folder or libraries:`n$(Get-Content "$Saved\about.txt" -Raw)now:`n$Key" }
  else {
    7z x -y -bso0 -bsp0 "$Saved\tree.7z.001" "-o$Src"
    if ($LASTEXITCODE -ne 0) { Remove-Item "$Src\out" -Recurse -Force -ErrorAction SilentlyContinue; Write-Host 'TREE full build: the archive does not open' }
    else {
      $was = [Collections.Generic.HashSet[string]]::new([string[]]@(Get-Content "$Saved\manifest.txt"))
      $changed = @($now | Where-Object { -not $was.Contains($_) } | ForEach-Object { $_.Substring($_.IndexOf(' ') + 1) })
      foreach ($f in $changed) { [IO.File]::SetLastWriteTimeUtc("$Src\$($f.Replace('/', '\'))", [datetime]::UtcNow) }
      Write-Host "TREE continued: $($changed.Count) source(s) differ"; $changed | Select-Object -First 60 | ForEach-Object { Write-Host "  $_" }
    }
  }
  [IO.File]::WriteAllLines("$Src\..\manifest.next", [string[]]$now)   # for «save»: the sources as they are compiled
  } catch {
    Remove-Item "$Src\out", "$Src\..\manifest.next" -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host "TREE full build: $_"
  }
} elseif ($Do -eq 'save') {
  $t = Get-Date
  Remove-Item "$Saved\*" -Force -ErrorAction SilentlyContinue
  Move-Item "$Src\..\manifest.next" "$Saved\manifest.txt"
  [IO.File]::WriteAllText("$Saved\about.txt", $Key)
  Push-Location $Src
  try { 7z a -mx=1 -v1900m -bso0 -bsp0 '-xr!Telegram.exe' '-xr!*.pdb' '-xr!*.ilk' "$Saved\tree.7z" out; $rc = $LASTEXITCODE } finally { Pop-Location }
  if ($rc -gt 1) { throw "7z: $rc" }
  $gb = [math]::Round((Get-ChildItem "$Saved\tree.7z.*" | Measure-Object Length -Sum).Sum / 1GB, 2)
  Write-Host "TREE saved: $gb GB in $([int]((Get-Date) - $t).TotalSeconds) s"
} else { throw "prepare or save, not «$Do»" }
