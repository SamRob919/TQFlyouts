# Installs TQ Widgets. Run with Install.cmd.
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
Write-Host ''
Write-Host '  Installing TQ Widgets' -ForegroundColor Cyan
Write-Host ''
try {
  # 1. Trust the certificate the package was signed with. Windows asks for permission for this one step.
  $cer = Join-Path $here 'TQ-Marketing.cer'
  $thumb = (New-Object Security.Cryptography.X509Certificates.X509Certificate2 $cer).Thumbprint
  if (-not (Test-Path "Cert:\LocalMachine\TrustedPeople\$thumb")) {
    Write-Host '  Windows will ask to let this make changes: click Yes.'
    $p = Start-Process powershell.exe -Verb RunAs -Wait -PassThru -WindowStyle Hidden -ArgumentList "-NoProfile -Command `"Import-Certificate -FilePath '$cer' -CertStoreLocation Cert:\LocalMachine\TrustedPeople | Out-Null`""
    if (-not (Test-Path "Cert:\LocalMachine\TrustedPeople\$thumb")) { throw 'The certificate was not trusted, so Windows will not install the package.' }
  }
  Write-Host '  [ok] Certificate trusted'

  # 2. The Windows App SDK runtime it needs (skipped if a newer one is already there).
  foreach ($fw in Get-ChildItem $here -Filter 'Microsoft.WindowsAppRuntime*.msix') {
    try { Add-AppxPackage -Path $fw.FullName -ErrorAction Stop } catch { }
  }
  Write-Host '  [ok] Windows App SDK runtime'

  # 3. TQ Widgets itself.
  Get-Process TQWidgets -ErrorAction SilentlyContinue | Stop-Process -Force
  Add-AppxPackage -Path (Join-Path $here 'TQWidgets.msix') -ForceApplicationShutdown -ForceUpdateFromAnyVersion
  Write-Host '  [ok] TQ Widgets installed'

  # 4. Restart the Widgets board so it sees the new widget.
  Get-Process Widgets, WidgetBoard, WidgetService -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  Write-Host ''
  Write-Host '  Done. Add it: Settings > Personalisation > Lock screen > Widgets > Add widget > TQ Now playing' -ForegroundColor Green
} catch {
  Write-Host ''
  Write-Host ('  Install failed: ' + $_.Exception.Message) -ForegroundColor Red
  Write-Host '  Send Claude a photo of this window.'
}
