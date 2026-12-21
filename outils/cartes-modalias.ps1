# The PC's graphics cards as LINUX modaliases, read on Windows (14/12/2026, doc coquille-pilotes-graphiques.md).
# WSL sees no real card, so installer-linux.ps1 reads them here and hands them to outils/pilotes-graphiques.sh, where
# the target's kernel says which driver takes each one. Nothing is named: the ids are carried, never compared.
# Usage: . cartes-modalias.ps1; Get-CartesModalias   (or ConvertTo-Modalias <HardwareIds> <CompatibleIds>, pure, guard 151)
# Linux form (drivers/pci/pci-sysfs.c modalias_show): pci:v%08Xd%08Xsv%08Xsd%08Xbc%02Xsc%02Xi%02X.
function ConvertTo-Modalias([string[]]$HardwareIds, [string[]]$CompatibleIds) {
  # Windows: PCI\VEN_vvvv&DEV_dddd&SUBSYS_ssssSSSS&REV_rr (SUBSYS = subsystem DEVICE then subsystem VENDOR) and
  # PCI\CC_bbssii (class, subclass, interface). A card without one of them = $null (nothing guessed).
  $h = $HardwareIds | Where-Object { $_ -match '^PCI\\VEN_([0-9A-F]{4})&DEV_([0-9A-F]{4})&SUBSYS_([0-9A-F]{4})([0-9A-F]{4})' } | Select-Object -First 1
  if (-not $h) { return $null }
  $null = $h -match '^PCI\\VEN_([0-9A-F]{4})&DEV_([0-9A-F]{4})&SUBSYS_([0-9A-F]{4})([0-9A-F]{4})'
  $v = $Matches[1]; $d = $Matches[2]; $sd = $Matches[3]; $sv = $Matches[4]
  $c = $CompatibleIds | Where-Object { $_ -match '^PCI\\CC_([0-9A-F]{2})([0-9A-F]{2})([0-9A-F]{2})$' } | Select-Object -First 1
  if (-not $c) { return $null }
  $null = $c -match '^PCI\\CC_([0-9A-F]{2})([0-9A-F]{2})([0-9A-F]{2})$'
  "pci:v0000${v}d0000${d}sv0000${sv}sd0000${sd}bc$($Matches[1])sc$($Matches[2])i$($Matches[3])"
}
function Get-CartesModalias {
  # Display class = every graphics card Windows sees, with or without its driver (basic display adapter included).
  $l = foreach ($p in Get-PnpDevice -PresentOnly -Class Display -ErrorAction SilentlyContinue) {
    $hw = (Get-PnpDeviceProperty -InstanceId $p.InstanceId -KeyName DEVPKEY_Device_HardwareIds -ErrorAction SilentlyContinue).Data
    $cc = (Get-PnpDeviceProperty -InstanceId $p.InstanceId -KeyName DEVPKEY_Device_CompatibleIds -ErrorAction SilentlyContinue).Data
    ConvertTo-Modalias $hw $cc
  }
  ($l | Where-Object { $_ } | Sort-Object -Unique) -join ' '
}
