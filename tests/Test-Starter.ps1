# Test-Starter.ps1: which PC gets a kit from start.ps1, and which gets nothing.
# The starter runs whole, against a stand-in for GitHub on this PC (fake_github.py) and a made-up kit. A small
# approval window opens for a second in each case. No sign-in, no real kit, nothing installed.  Needs Python.
param([int]$Part = 0)      # 1, 2 or 3 runs a third of it, so three windows can share the work. 0 runs all
$ErrorActionPreference = "Continue"
$Here = Split-Path -Parent $MyInvocation.MyCommand.Path
$T = Join-Path $env:TEMP ("vault starter test " + [guid]::NewGuid().ToString("N").Substring(0, 6))
New-Item -ItemType Directory -Force $T | Out-Null
$script:Passed = 0; $script:Failed = 0
function Is($name, $got, $want) { if ("$got" -eq "$want") { $script:Passed++ } else { $script:Failed++; Write-Host "FAIL $name : got '$got', wanted '$want'" -ForegroundColor Red } }
$l = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback, 0); $l.Start(); $Port = $l.LocalEndpoint.Port; $l.Stop()
$CaseFile = Join-Path $T "case.json"
[IO.File]::WriteAllText($CaseFile, "{}")
$srv = Start-Process (Get-Command python).Source -ArgumentList ('"' + (Join-Path $Here "fake_github.py") + '" ' + $Port + ' "' + $CaseFile + '"') -PassThru -WindowStyle Hidden
Start-Sleep -Seconds 1

$src = [IO.File]::ReadAllText((Join-Path (Split-Path -Parent $Here) "start.ps1"))
function Swap($text, $from, $to) { if (-not $text.Contains($from)) { throw "start.ps1 no longer has: $from" }; return $text.Replace($from, $to) }
function Run-Case {
    param($Records, [string]$Pc, [string]$Model = "Contoso Book 14 CB1234", [string]$Login = "the-approver", [string]$Typed = "",
          [string]$Sites = "", [string]$Arch = "AMD64", [string]$Policy = "Undefined", [bool]$Sees = $true, [bool]$Refused = $false, [switch]$KeepKit)
    $kit = Join-Path $T "kit"
    if (-not $KeepKit) { Get-ChildItem $T -Filter "kit*" -Directory | Remove-Item -Recurse -Force }
    Remove-Item ($CaseFile + ".downloaded"), (Join-Path $T "Vault-For-IT.txt") -ErrorAction SilentlyContinue
    [IO.File]::WriteAllText($CaseFile, (@{ login = $Login; records = $Records; sees = $Sees; refused = $Refused } | ConvertTo-Json -Depth 9))
    $s = Swap $src '"https://github.com"' "`"http://127.0.0.1:$Port`""
    $s = Swap $s '"https://api.github.com"' "`"http://127.0.0.1:$Port`""
    $s = Swap $s 'Join-Path $env:USERPROFILE "VaultDash-Kit"' "'$kit'"
    $s = Swap $s '[Environment]::GetFolderPath("Desktop")' "'$T'"
    if ($Sites -ne "real") { $s = Swap $s 'foreach ($s in $Sites)' ('foreach ($s in @(' + $(if ($Sites) { ",@('$Sites','a test')" }) + '))') }
    $pre = "`$env:COMPUTERNAME='$Pc'; `$env:PROCESSOR_ARCHITECTURE='$Arch'`r`n" +
           "function Get-CimInstance { [pscustomobject]@{ Model = '$Model' } }`r`n" +
           "function Get-ExecutionPolicy { [pscustomobject]@{ Scope = 'MachinePolicy'; ExecutionPolicy = '$Policy' } }`r`n" +
           "function Read-Host { Write-Host 'ASKED'; '$Typed' }`r`n"
    $f = Join-Path $T "run.ps1"
    [IO.File]::WriteAllText($f, $pre + $s)
    $out = (& powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File $f 2>&1 | Out-String)
    return [pscustomobject]@{ Out = $out; Ran = ($out -match "INSTALLER RAN"); Asked = ($out -match "ASKED"); Kit = $kit
                              Downloaded = (Test-Path ($CaseFile + ".downloaded")); Note = (Test-Path (Join-Path $T "Vault-For-IT.txt")) }
}
function Named($person, $pc) { return @{ vault = $person.Split(" ")[0]; person = $person; client = "Acme"; pc = @{ computer = $pc; checked = "2026-12-20" } } }
function Open($until = "2099-01-01", $open = $true, $pc = "") {
    return @{ vault = "Dana"; person = "Dana Smith"; client = "Acme"; pc = @{ computer = $pc; checked = ""; claim = @{ open = $open; until = $until; approver = "the-approver"; model = "CB1234" } } }
}
function Nothing($name, $r, $asked = $false) {
    Is "$name : nothing ran" $r.Ran $false; Is "$name : nothing downloaded" $r.Downloaded $false; Is "$name : no kit folder" (Test-Path $r.Kit) $false; Is "$name : asked" $r.Asked $asked
}

try {
    $two = @{ Lee = (Named "Lee Jones" "LEE-PC"); Dana = (Open) }

    if ($Part -in 0, 1) {
    $r = Run-Case $two "LEE-PC" -Typed "DANA"
    Is "named PC gets its kit" $r.Ran $true; Is "named PC is not asked" $r.Asked $false; Is "named PC gets its own record" ($r.Out -match "Install on file: Lee Jones") $true
    $d = [IO.File]::ReadAllText((Join-Path $r.Kit "install\Dana\vault.json")) | ConvertFrom-Json
    Is "named PC does not use up the claim" $d.pc.computer ""
    Is "the version is recorded" ([IO.File]::ReadAllText((Join-Path $r.Kit "kit\source.json")) | ConvertFrom-Json).commit "abc1234"

    $r = Run-Case $two "NEW-LAPTOP" -Typed "dana"
    Is "claim gives the kit" $r.Ran $true; Is "claim asks once" ([regex]::Matches($r.Out, "ASKED").Count) 1; Is "claim says the name" ($r.Out -match "PC's name is  NEW-LAPTOP") $true
    $d = [IO.File]::ReadAllText((Join-Path $r.Kit "install\Dana\vault.json")) | ConvertFrom-Json
    Is "claim ties the record to the PC" $d.pc.computer "NEW-LAPTOP"; Is "claim is closed in the kit" $d.pc.claim.open $false
    $l = [IO.File]::ReadAllText((Join-Path $r.Kit "install\Lee\vault.json")) | ConvertFrom-Json
    Is "claim leaves the named record alone" $l.pc.computer "LEE-PC"
    $r = Run-Case $two "NEW-LAPTOP" -Typed "DANA" -KeepKit
    Is "second run works" $r.Ran $true; Is "second run keeps the earlier kit" @(Get-ChildItem $T -Filter "kit.old-*" -Directory).Count 1

    Nothing "nothing typed" (Run-Case $two "NEW-LAPTOP") $true
    Nothing "the other person's name typed" (Run-Case $two "NEW-LAPTOP" -Typed "LEE") $true
    Nothing "another model" (Run-Case $two "OTHER-PC" -Model "ThinkPad X1" -Typed "DANA")
    Nothing "model cannot be read" (Run-Case $two "OTHER-PC" -Model "" -Typed "DANA")
    Nothing "another approver" (Run-Case $two "NEW-LAPTOP" -Login "someone-else" -Typed "DANA")
    Nothing "approver cannot be read" (Run-Case $two "NEW-LAPTOP" -Login "" -Typed "DANA")
    }
    if ($Part -in 0, 2) {
    Nothing "past the date" (Run-Case @{ Dana = (Open "2026-01-01") } "NEW-LAPTOP" -Typed "DANA")
    Nothing "no date" (Run-Case @{ Dana = (Open "") } "NEW-LAPTOP" -Typed "DANA")
    Nothing "claim closed" (Run-Case @{ Dana = (Open "2099-01-01" $false) } "NEW-LAPTOP" -Typed "DANA")
    Nothing "record already has its PC" (Run-Case @{ Dana = (Open "2099-01-01" $true "NEW-LAPTOP") } "SECOND-LAPTOP" -Typed "DANA")
    Nothing "two open claims" (Run-Case @{ Dana = (Open); Dana2 = (Open) } "NEW-LAPTOP" -Typed "DANA")
    $noModel = Open; $noModel.pc.claim.model = ""
    Nothing "claim without a model" (Run-Case @{ Dana = $noModel } "NEW-LAPTOP" -Typed "DANA")
    $r = Run-Case @{ Lee = (Named "Lee Jones" "LEE-PC"); Kim = (Named "Kim Hall" "") } "STRANGER" -Typed "LEE"
    Nothing "unknown PC" $r; Is "unknown PC is told why" ($r.Out -match "no custom install is on file for this PC \(STRANGER\)") $true
    Nothing "record with no name and no claim" (Run-Case @{ Kim = (Named "Kim Hall" "") } "" -Typed "KIM")
    }
    if ($Part -in 0, 3) {
    Nothing "approval refused" (Run-Case $two "LEE-PC" -Refused $true)
    $r = Run-Case $two "LEE-PC" -Sees $false; Nothing "sign-in app not on the repository" $r; Is "and says so" ($r.Out -match "sign-in app has to be installed") $true

    $r = Run-Case $two "LEE-PC" -Sites "blocked.invalid"
    Nothing "blocked address" $r; Is "blocked before any code is shown" ($r.Out -match "TEST-CODE") $false; Is "note for IT" $r.Note $true
    $r = Run-Case $two "LEE-PC" -Policy "AllSigned"; Nothing "script policy" $r; Is "policy is named" ($r.Out -match "RemoteSigned") $true
    Nothing "ARM processor" (Run-Case $two "LEE-PC" -Arch "ARM64")
    $r = Run-Case $two "LEE-PC" -Sites "real"; Is "the real address list answers from here" $r.Ran $true
    }
} finally {
    Stop-Process -Id $srv.Id -Force -ErrorAction SilentlyContinue; Start-Sleep -Milliseconds 500
    Set-Location $env:TEMP; Remove-Item $T -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host "$script:Passed passed, $script:Failed failed"
exit $script:Failed
