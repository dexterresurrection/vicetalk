# Memory and disks during the build, one line in 20 s (build-logs/mem.csv): the committed memory against its limit, the largest process.
param([string]$Out)
'time;commit_gb;limit_gb;free_ram_gb;c_free_gb;d_free_gb;largest;largest_gb' | Out-File $Out -Encoding ascii
while ($true) {
  try {
    $o = Get-CimInstance Win32_OperatingSystem
    $p = Get-Process | Sort-Object PrivateMemorySize64 -Descending | Select-Object -First 1
    $d = Get-PSDrive D -ErrorAction SilentlyContinue
    '{0};{1:n1};{2:n1};{3:n1};{4:n0};{5:n0};{6};{7:n1}' -f (Get-Date -Format 'HH:mm:ss'), (($o.TotalVirtualMemorySize - $o.FreeVirtualMemory) / 1MB), ($o.TotalVirtualMemorySize / 1MB),
      ($o.FreePhysicalMemory / 1MB), ((Get-PSDrive C).Free / 1GB), ($(if ($d) { $d.Free } else { 0 }) / 1GB), $p.ProcessName, ($p.PrivateMemorySize64 / 1GB) | Out-File $Out -Append -Encoding ascii
  } catch {}
  Start-Sleep 20
}
