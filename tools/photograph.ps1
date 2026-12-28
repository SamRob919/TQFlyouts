# Opens each app, visits its pages and saves a picture of each. Fails if an app doesn't start.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing, UIAutomationClient, UIAutomationTypes
New-Item -ItemType Directory photos -Force | Out-Null
$auto = [System.Windows.Automation.AutomationElement]

function Photo($name) {
    Start-Sleep -Milliseconds 1800
    $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $i = New-Object System.Drawing.Bitmap $b.Width, $b.Height
    $g = [System.Drawing.Graphics]::FromImage($i)
    $g.CopyFromScreen($b.Location, [System.Drawing.Point]::Empty, $b.Size)
    $i.Save("$pwd\photos\$name.png")
    $g.Dispose(); $i.Dispose()
}
function Window($title) {
    $c = New-Object System.Windows.Automation.PropertyCondition($auto::NameProperty, $title)
    for ($n = 0; $n -lt 40; $n++) {
        $w = $auto::RootElement.FindFirst('Children', $c)
        if ($w) { return $w }
        Start-Sleep 1
    }
    Photo "$title - did not open"
    Get-WinEvent -FilterHashtable @{ LogName = 'Application'; Level = 2 } -MaxEvents 5 -ErrorAction SilentlyContinue | Format-List TimeCreated, ProviderName, Message
    throw "$title did not open"
}
function Press($window, $name) {
    $c = New-Object System.Windows.Automation.PropertyCondition($auto::NameProperty, $name)
    $e = $window.FindFirst('Descendants', $c)
    if (-not $e) { Write-Warning "$name not found"; return }
    $p = $null
    if ($e.TryGetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern, [ref]$p)) { $p.Select(); return }
    if ($e.TryGetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern, [ref]$p)) { $p.Invoke(); return }
    $r = $e.Current.BoundingRectangle
    [System.Windows.Forms.Cursor]::Position = New-Object System.Drawing.Point ([int]($r.X + $r.Width / 2)), ([int]($r.Y + $r.Height / 2))
    $m = Add-Type -PassThru -Name Mouse -Namespace Win -MemberDefinition '[DllImport("user32.dll")] public static extern void mouse_event(uint f, uint x, uint y, uint d, System.UIntPtr e);'
    $m::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero); $m::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero)
}

$p = Start-Process release\TQ-Flyouts.exe /settings -PassThru
$w = Window 'TQ Flyouts'
foreach ($page in 'Home', 'General', 'Personalization', 'Layout', 'Audio', 'Brightness', 'About') { Press $w $page; Photo "TQ Flyouts - $page" }
Press $w 'Home'; Start-Sleep 1
Press $w 'Show the pop-up now'; Start-Sleep -Milliseconds 200; Photo 'TQ Flyouts - pop-up'

# The link EdgeSwipe uses: the same calls as its Flyouts class
$link = Add-Type -PassThru -Name Link -Namespace Win -MemberDefinition @'
[DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int RegisterWindowMessage(string s);
[DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern System.IntPtr FindWindowEx(System.IntPtr parent, System.IntPtr after, string cls, string title);
[DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern System.IntPtr SendMessageTimeout(System.IntPtr h, int m, System.IntPtr w, System.IntPtr l, uint flags, uint ms, out System.IntPtr result);
public static int Ask(int what) {
    System.IntPtr h = FindWindowEx(new System.IntPtr(-3), System.IntPtr.Zero, null, "TQ Flyouts link"), r;
    if (h == System.IntPtr.Zero) return -1;
    return SendMessageTimeout(h, RegisterWindowMessage("TQFlyouts.Link"), new System.IntPtr(what), System.IntPtr.Zero, 2, 2000, out r) == System.IntPtr.Zero ? -2 : r.ToInt32();
}
'@
Write-Host "LINK brightness: $($link::Ask(1))"   # 0 here: the build machine has no brightness to change
$on = $link::Ask(2); Photo 'TQ Flyouts - Meeting mode'
$off = $link::Ask(2); Start-Sleep 1
Write-Host "LINK meeting: $on then $off"
# Pretend Zoom starts, then stops, using the microphone: Meeting mode should follow by itself
$mic = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\microphone\NonPackaged'
$key = "$mic\C:#Test#Zoom.exe"
New-Item $key -Force | Out-Null
Set-ItemProperty $key LastUsedTimeStart 1 -Type QWord; Set-ItemProperty $key LastUsedTimeStop 0 -Type QWord
Start-Sleep 12; $call = $link::Ask(3)
Set-ItemProperty $key LastUsedTimeStop 2 -Type QWord
Start-Sleep 3; $still = $link::Ask(3); Start-Sleep 6; $ended = $link::Ask(3)
Remove-Item $key
Write-Host "CALL during: $call, 3 seconds after: $still, 9 seconds after: $ended"
if ($call -ne 2 -or $still -ne 2 -or $ended -ne 1) { throw 'Meeting mode did not follow the call' }
if ($on -ne 2 -or $off -ne 1) { throw 'The EdgeSwipe link did not answer correctly' }
if ($p.HasExited) { throw 'TQ Flyouts closed by itself' }
Stop-Process -Id $p.Id -Force
