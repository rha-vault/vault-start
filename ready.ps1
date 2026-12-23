# VaultDash readiness check  (Windows 10/11, Windows PowerShell 5.1)
#
# Run on the PC that is getting a Vault, before install day:
#     irm https://raw.githubusercontent.com/rha-vault/vault-start/main/ready.ps1 | iex
#
# It looks at this PC and writes a text report to the Desktop. Nothing is installed, nothing is changed,
# no Administrator rights are needed, and nothing is sent anywhere: you email the report yourself.
# The report holds the computer's name, its Windows version and hardware, which web addresses the PC can
# reach, and the names of the programs installed on it (so the Vault can be planned around the estimating,
# CAD, takeoff, accounting and scheduling programs already in use). No files, no passwords, no account
# names, and nothing from inside any program.

function Start-ReadyCheck {
    $ErrorActionPreference = "SilentlyContinue"
    $ProgressPreference = "SilentlyContinue"
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $rows = New-Object System.Collections.ArrayList
    $problems = New-Object System.Collections.ArrayList
    function Row($k, $v) { [void]$rows.Add(("{0,-28} {1}" -f $k, $v)) }
    function Problem($t) { [void]$problems.Add($t) }

    Write-Host ""
    Write-Host "  VAULTDASH - readiness check. Looking at this PC (about 20 seconds)..." -ForegroundColor White

    # ------------------------------------------------------------ the PC
    $os = Get-CimInstance Win32_OperatingSystem
    $cs = Get-CimInstance Win32_ComputerSystem
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
    $disk = Get-CimInstance Win32_LogicalDisk -Filter ("DeviceID='" + $env:SystemDrive + "'")
    $ramGb = 0; if ($cs.TotalPhysicalMemory) { $ramGb = [math]::Round($cs.TotalPhysicalMemory / 1GB) }
    $freeGb = 0; if ($disk.FreeSpace) { $freeGb = [math]::Round($disk.FreeSpace / 1GB) }
    Row "Computer name" $env:COMPUTERNAME
    Row "Checked" (Get-Date -Format "yyyy-MM-dd HH:mm")
    Row "Windows" (("" + $os.Caption + " " + $os.Version + " " + $os.OSArchitecture).Trim())
    Row "Make and model" (("" + $cs.Manufacturer + " " + $cs.Model).Trim())
    Row "Processor" (("" + $cpu.Name).Trim() + " (" + $cpu.NumberOfLogicalProcessors + " threads)")
    Row "Memory" ("$ramGb GB")
    Row ("Free on " + $env:SystemDrive) ("$freeGb GB")
    Row "On a company domain" $(if ($cs.PartOfDomain) { "yes" } else { "no" })
    if ($os.OSArchitecture -notmatch "64") { Problem "Windows is not 64-bit." }
    if ($ramGb -lt 8) { Problem "Less than 8 GB of memory." }
    if ($freeGb -lt 10) { Problem "Less than 10 GB free on the system drive." }
    if ([int]("" + $os.BuildNumber) -lt 19041) { Problem "Windows is older than Windows 10 version 2004." }

    # ------------------------------------------------------------ what PowerShell is allowed to do
    $mode = "" + $ExecutionContext.SessionState.LanguageMode
    Row "PowerShell" ("" + $PSVersionTable.PSVersion + ", language mode " + $mode)
    Row "Script policy" (((Get-ExecutionPolicy -List | ForEach-Object { "" + $_.Scope + "=" + $_.ExecutionPolicy }) -join ", "))
    foreach ($s in @(Get-ExecutionPolicy -List)) {
        if (("" + $s.Scope) -in "MachinePolicy", "UserPolicy", "LocalMachine" -and ("" + $s.ExecutionPolicy) -in "AllSigned", "Restricted") { Problem ("The script policy (" + $s.Scope + ") is " + $s.ExecutionPolicy + ". The installer needs IT to set it to RemoteSigned on this PC.") }
    }
    if (("" + $env:PROCESSOR_ARCHITECTURE + $env:PROCESSOR_ARCHITEW6432) -notmatch "AMD64" -or $env:PROCESSOR_ARCHITEW6432 -eq "ARM64") { Problem "The processor is not a 64-bit Intel or AMD one." }
    if ($mode -ne "FullLanguage") { Problem "PowerShell is in a restricted language mode. The installer needs IT to allow it on this PC." }
    $admin = $false
    try { $admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) } catch {}
    $inAdmins = $false
    try { $inAdmins = [bool](([Security.Principal.WindowsIdentity]::GetCurrent()).Groups | Where-Object { $_.Value -eq "S-1-5-32-544" }) } catch {}
    Row "Administrator sign-in" $(if ($admin -or $inAdmins) { "yes" } else { "not seen: Windows may ask for an administrator once, for Git for Windows" })

    # ------------------------------------------------------------ programs the install uses
    function Have($name) { $g = Get-Command $name -ErrorAction SilentlyContinue; if ($g) { return $g.Source } return "" }
    $winget = Have "winget"
    Row "winget (app installer)" $(if ($winget) { "present" } else { "missing" })
    $py = ""
    if (Have "py") { $py = ("" + (& py -3 --version 2>$null)).Trim() }
    if (-not $py) { $p = Have "python"; if ($p -and $p -notlike "*WindowsApps*") { $py = ("" + (& python --version 2>$null)).Trim() } }
    Row "Python" $(if ($py) { $py } else { "not installed (the installer adds it)" })
    $git = Have "git"
    Row "Git for Windows" $(if ($git) { ("" + (& git --version 2>$null)).Trim() } else { "not installed (the installer adds it; Windows asks to allow it)" })
    $claude = Join-Path $env:USERPROFILE ".local\bin\claude.exe"
    if (-not (Test-Path $claude)) { $claude = Have "claude" }
    Row "Claude Code" $(if ($claude) { "installed" } else { "not installed (the installer adds it)" })
    $app = $null
    try { $app = Get-AppxPackage -Name "Claude" | Where-Object { $_.Publisher -match "Anthropic" } | Select-Object -First 1 } catch {}
    Row "Claude desktop app" $(if ($app) { "installed, version " + $app.Version } else { "not installed (the installer adds it)" })
    if (-not $winget) { Row "" "(the installer adds winget, or uses the makers' own downloads)" }

    # ------------------------------------------------------------ what this PC can reach
    $proxy = ""
    try { $u = [Uri]"https://github.com"; $px = [Net.WebRequest]::GetSystemWebProxy().GetProxy($u); if ($px -and $px.Host -ne $u.Host) { $proxy = "" + $px.Host } } catch {}
    Row "Web proxy" $(if ($proxy) { "yes (" + $proxy + ")" } else { "none seen" })
    $sites = @(
        @("github.com", "the install is downloaded from here"),
        @("api.github.com", "the sign-in for the download"),
        @("raw.githubusercontent.com", "the starter"),
        @("codeload.github.com", "the install is downloaded from here"),
        @("pypi.org", "program libraries"),
        @("files.pythonhosted.org", "program libraries"),
        @("claude.ai", "Claude"),
        @("downloads.claude.ai", "Claude's program files"),
        @("api.anthropic.com", "Claude"),
        @("api.hcssapps.com", "HCSS: the Vault reads HeavyJob from here")
    )
    foreach ($s in $sites) {
        $ok = $false
        try {
            $c = New-Object Net.Sockets.TcpClient
            $a = $c.BeginConnect($s[0], 443, $null, $null)
            if ($a.AsyncWaitHandle.WaitOne(5000)) { $c.EndConnect($a); $ok = $c.Connected }
            $c.Close()
        } catch {}
        Row ("Reach " + $s[0]) $(if ($ok) { "yes" } else { "NO  (" + $s[1] + ")" })
        if (-not $ok) { Problem ("This PC cannot reach " + $s[0] + " (" + $s[1] + "). IT may be blocking it.") }
    }

    # ------------------------------------------------------------ programs on this PC (names only)
    $apps = @{}
    foreach ($key in @("HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
                       "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*",
                       "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*")) {
        foreach ($a in @(Get-ItemProperty -Path $key -ErrorAction SilentlyContinue)) {
            $n = ("" + $a.DisplayName).Trim()
            if (-not $n -or $a.SystemComponent -eq 1 -or $a.ParentKeyName) { continue }
            if (-not $apps.ContainsKey($n)) { $apps[$n] = @((("" + $a.DisplayVersion).Trim()), (("" + $a.Publisher).Trim())) }
        }
    }
    # the kinds of program a Vault may need to read from or hand work to
    $groups = @(
        @("Estimating and job cost", "HCSS|HeavyBid|HeavyJob|B2W|Bid2Win|InEight|Hard Dollar|Sage Estimating|ProEst|WinEst|Timberline"),
        @("CAD and design", "AutoCAD|Civil 3D|Autodesk|Revit|Navisworks|MicroStation|Bentley|OpenRoads|InRoads|Carlson|SketchUp|BricsCAD|DraftSight|ZWCAD"),
        @("Takeoff, earthwork and machine control", "AGTEK|Earthwork 4D|Gradework|Trimble|InSite|Kubla|Bluebeam|On-Screen Takeoff|PlanSwift|Topcon|MAGNET|Leica|SITECH|Propeller|DroneDeploy|Pix4D"),
        @("Accounting and payroll", "Viewpoint|\bVista\b|Spectrum|\bSage\b|Foundation Software|FOUNDATION for Windows|QuickBooks|Intuit|CMiC|ComputerEase|Computer Ease|Dexter \+ Chaney|Acumatica|Deltek|\bADP\b|Paychex|Paycom"),
        @("Scheduling", "Primavera|\bP6\b|Microsoft Project|Project Professional|Project Standard|Phoenix Project|Powerproject|SmartPM|Smartsheet"),
        @("Documents and project management", "Procore|PlanGrid|Autodesk Build|Newforma|e-Builder|ProjectWise|Adobe Acrobat|Egnyte|Dropbox|\bBox\b|OneDrive|SharePoint|DocuSign"),
        @("Maps and GIS", "ArcGIS|Esri|QGIS|Global Mapper|Google Earth"),
        @("Fleet and telematics", "VisionLink|JDLink|Samsara|Geotab|Verizon Connect|Tenna|Fleetio"),
        @("Office and data", "Microsoft 365|Microsoft Office|Office 16|Office 365|Microsoft Access|Power BI|SQL Server|Tableau|Crystal Reports|Teams")
    )
    $noise = "Redistributable|Runtime|\.NET|Update for|Security Update|Hotfix|Driver|WebView2|\bSDK\b|Language Pack|\bMUI\b|Bonjour|Chipset|Firmware|Visual C\+\+|Click-to-Run|Windows Software Development|Update Health"
    $found = New-Object System.Collections.ArrayList
    $other = New-Object System.Collections.ArrayList
    $used = @{}
    function AppLine($n) { $v = $apps[$n]; $s = $n; if ($v[1]) { $s += "  (" + $v[1] + ")" }; if ($v[0]) { $s += "  " + $v[0] }; return $s }
    foreach ($grp in $groups) {
        $hits = @($apps.Keys | Where-Object { -not $used.ContainsKey($_) -and (($_ -match $grp[1]) -or ($apps[$_][1] -match $grp[1])) } | Sort-Object)
        if ($hits.Count -eq 0) { continue }
        [void]$found.Add("  " + $grp[0])
        foreach ($h in $hits) { $used[$h] = 1; [void]$found.Add("    " + (AppLine $h)) }
    }
    foreach ($n in @($apps.Keys | Sort-Object)) {
        if ($used.ContainsKey($n) -or $n -match $noise) { continue }
        [void]$other.Add("    " + (AppLine $n))
    }
    # which program opens the drawing, model and schedule file types
    $opens = New-Object System.Collections.ArrayList
    foreach ($ext in @(".dwg", ".dxf", ".dgn", ".rvt", ".vce", ".ttm", ".esz", ".mpp", ".xer", ".kmz", ".shp", ".pdf", ".xlsx")) {
        $prog = ""
        try { $prog = "" + (Get-ItemProperty -Path ("Registry::HKEY_CLASSES_ROOT\" + $ext) -ErrorAction Stop)."(default)" } catch {}
        try { $u = "" + (Get-ItemProperty -Path ("HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts\" + $ext + "\UserChoice") -ErrorAction Stop).ProgId; if ($u) { $prog = $u } } catch {}
        if ($prog) { [void]$opens.Add(("    {0,-7} {1}" -f $ext, $prog)) }
    }

    # ------------------------------------------------------------ the report
    $verdict = if ($problems.Count -eq 0) { "READY: nothing found that would stop an install." } else { "" + $problems.Count + " thing(s) to sort out first (listed below)." }
    $text = New-Object System.Collections.ArrayList
    [void]$text.Add("VAULTDASH READINESS REPORT")
    [void]$text.Add("")
    [void]$text.Add("Result: " + $verdict)
    [void]$text.Add("")
    foreach ($r in $rows) { [void]$text.Add($r) }
    if ($problems.Count -gt 0) {
        [void]$text.Add("")
        [void]$text.Add("To sort out first:")
        foreach ($p in $problems) { [void]$text.Add("  - " + $p) }
    }
    $screen = $text.Count           # the long list below goes to the file only
    [void]$text.Add("")
    [void]$text.Add("PROGRAMS ON THIS PC (names only; nothing inside them was read)")
    [void]$text.Add("")
    [void]$text.Add("Construction and business programs:")
    if ($found.Count -eq 0) { [void]$text.Add("  none of the programs on the watch list were found") } else { foreach ($l in $found) { [void]$text.Add($l) } }
    if ($opens.Count -gt 0) {
        [void]$text.Add("")
        [void]$text.Add("Opens these file types:")
        foreach ($l in $opens) { [void]$text.Add($l) }
    }
    $screenEnd = $text.Count
    [void]$text.Add("")
    [void]$text.Add("Other programs installed (" + $other.Count + "). Delete any line you would rather not send:")
    foreach ($l in $other) { [void]$text.Add($l) }
    [void]$text.Add("")
    [void]$text.Add("Web-based programs do not show up here. Please add a line for each one you use for estimating,")
    [void]$text.Add("takeoff, CAD or machine-control models, accounting and payroll, scheduling, and documents.")
    [void]$text.Add("")
    [void]$text.Add("Nothing was installed or changed on this PC, and this report was not sent anywhere.")
    $desktop = [Environment]::GetFolderPath("Desktop")
    if (-not $desktop -or -not (Test-Path $desktop)) { $desktop = $env:USERPROFILE }
    if ($env:READY_OUT -and (Test-Path $env:READY_OUT)) { $desktop = $env:READY_OUT }      # for testing: save somewhere else
    $file = Join-Path $desktop ("Vault-Readiness-" + $env:COMPUTERNAME + ".txt")
    try { [IO.File]::WriteAllLines($file, [string[]]$text, [Text.Encoding]::ASCII) } catch { $file = "" }

    Write-Host ""
    for ($i = 0; $i -lt $screenEnd; $i++) { Write-Host ("  " + $text[$i]) }
    Write-Host ""
    Write-Host ("  " + $other.Count + " other installed programs are listed in the report file.")
    Write-Host ""
    if ($file) {
        Write-Host ("  The report is on the Desktop: " + $file) -ForegroundColor Green
        Write-Host "  Open it, add any web-based programs you use, and email it to the person setting up your Vault."
    } else {
        Write-Host "  The report could not be saved. Copy the lines above into an email instead." -ForegroundColor Yellow
    }
    Write-Host ""
}

Start-ReadyCheck
