# Times an app opening, then shows its memory and processor use while idle and after its window is closed.
param([string]$Exe, [string]$Label)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
$auto = [System.Windows.Automation.AutomationElement]
$c = New-Object System.Windows.Automation.PropertyCondition($auto::NameProperty, 'TQ Flyouts')
function Await { for ($n = 0; $n -lt 1200; $n++) { $w = $auto::RootElement.FindFirst('Children', $c); if ($w) { return $w }; Start-Sleep -Milliseconds 25 }; throw "$Label did not open" }
function Mb($p) { $p.Refresh(); [math]::Round($p.PrivateMemorySize64 / 1MB) }

$times = foreach ($i in 1..5) {
    $s = [Diagnostics.Stopwatch]::StartNew()
    $p = Start-Process $Exe /settings -PassThru; $null = Await
    $s.ElapsedMilliseconds
    Stop-Process -Id $p.Id -Force; Start-Sleep 2
}
$p = Start-Process $Exe -PassThru; Start-Sleep 30
$idle = Mb $p; $cpu = $p.TotalProcessorTime.TotalMilliseconds
Start-Sleep 60; $p.Refresh(); $cpu = [math]::Round($p.TotalProcessorTime.TotalMilliseconds - $cpu)
$after = foreach ($i in 1..3) {
    Start-Process $Exe /settings; $w = Await; Start-Sleep 2
    foreach ($page in 'General', 'Personalization', 'Layout', 'Audio', 'Brightness', 'About') {
        $e = $w.FindFirst('Descendants', (New-Object System.Windows.Automation.PropertyCondition($auto::NameProperty, $page)))
        if ($e) { $e.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select(); Start-Sleep -Milliseconds 700 }
    }
    $w.GetCurrentPattern([System.Windows.Automation.WindowPattern]::Pattern).Close(); Start-Sleep 9
    Mb $p
}
if ($p.HasExited) { throw "$Label closed by itself" }
Stop-Process -Id $p.Id -Force; Start-Sleep 2
$size = [math]::Round((Get-Item $Exe).Length / 1MB)
Write-Host "MEASURE $Label | file $size MB | opens ms $(($times | Sort-Object) -join ' ') | idle $idle MB | cpu in 60s $cpu ms | after closing window $($after -join ' ') MB"
