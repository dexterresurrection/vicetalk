# The build of the exe after configure: build_exe.ps1 -Tree <cmake build dir> -Log <build.log> -Mem <mem.csv>
# 1. No debug database. Telegram links its release with /DEBUG: a PDB of gigabytes that nobody takes out of the runner (only the exe is
#    packed). On a private repository's runner (2 cores, 8 GB) this last step was at the edge of the memory: 0.1.7 linked, 0.1.8
#    with the same tools and page file ended with LNK1102 «out of memory» after 4.5 hours (run 51174627516). _LINK_ is added by the
#    linker to the end of its command line. The code of the exe stays as it was: Telegram's explicit /OPT:REF folds identical functions
#    with /DEBUG and without it (measured by talk-win-smoke.yml, so no /OPT here).
# 2. Out of memory is no reason to lose the compiled files: the leftovers are stopped and the build goes on from where it was.
param([string]$Tree, [string]$Log, [string]$Mem, [int]$Tries = 3)
$ErrorActionPreference = 'Continue'
$env:_LINK_ = '/DEBUG:NONE'
$mp = if ($env:CL_MP) { $env:CL_MP } else { '2' }
$watch = Start-Process pwsh -ArgumentList '-NoProfile', '-File', "`"$PSScriptRoot\memlog.ps1`"", '-Out', "`"$Mem`"" -PassThru -WindowStyle Hidden
'' | Out-File $Log -Encoding utf8
$rc = 1
for ($i = 1; $i -le $Tries; $i++) {
  $from = @(Get-Content $Log).Count
  "== build, attempt $i of $Tries, $(Get-Date -Format 'HH:mm:ss')" | Tee-Object -FilePath $Log -Append | Write-Host
  cmake --build $Tree --config Release -- /v:m /m:1 /nr:false "/p:CL_MPCount=$mp" 2>&1 | ForEach-Object { "$_" } | Out-File $Log -Append -Encoding utf8
  $rc = $LASTEXITCODE
  "== attempt ${i}: exit code $rc, $(Get-Date -Format 'HH:mm:ss')" | Tee-Object -FilePath $Log -Append | Write-Host
  if ($rc -eq 0) { break }
  $errs = @(Get-Content $Log | Select-Object -Skip $from | Select-String -Pattern 'error [A-Z]+[0-9]+' | ForEach-Object { "$_" })
  $errs | Select-Object -Last 5 | Write-Host
  $memory = @($errs | Where-Object { $_ -match 'LNK1102|C1060|C3859|C1076|out of memory|paging file' })
  if ($memory.Count -eq 0) { Write-Host 'not a lack of memory: no second attempt'; break }
  Get-Process cl, link, mspdbsrv, vctip, MSBuild, Tracker -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  Start-Sleep 20
}
Stop-Process -Id $watch.Id -Force -ErrorAction SilentlyContinue
$m = @(Get-Content $Mem -ErrorAction SilentlyContinue | Select-Object -Skip 1 | ForEach-Object { $x = $_ -split ';'; [pscustomobject]@{ commit = [double]($x[1] -replace ',', ''); line = $_ } })
if ($m.Count) { Write-Host "memory, the highest: $(($m | Sort-Object commit -Descending | Select-Object -First 1).line)  (time;commit;limit;free RAM;C;D;largest process;GB)" }
exit $rc
