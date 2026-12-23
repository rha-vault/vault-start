# VaultDash starter  (Windows 10/11, Windows PowerShell 5.1)
#
# Run on the PC that is getting a Vault:
#     irm https://raw.githubusercontent.com/rha-vault/vault-start/main/start.ps1 | iex
#
# It shows a short code and a QR code. The person setting up the Vault approves the code on their own
# phone, signing in to GitHub with their own two-factor code. That approval lets this PC download its own
# Vault kit, once: the one set up for this exact computer. A PC with no install on file gets nothing. The
# kit's own installer then starts.
#
# It looks at the PC first (processor, disk space, script policy, which addresses it can reach) and stops with
# a note for the company's IT when something is blocked. It never works around a block.
#
# An install is tied to a PC in one of two ways, both recorded in the private kit:
#   named   the record names the computer, from its readiness report. Only that computer gets it.
#   claim   for a PC whose name nobody could know beforehand. The record is open for one PC, until a date, on one
#           model, for one approver. It is used only when no record names this PC, only when the person who
#           approved is that approver, and only after the person at this PC types the name asked for.
#
# This file holds no keys and no passwords. The sign-in can read only the Vault kit, it is never written
# to disk, and it stops working by itself after 8 hours.

function Start-VaultInstall {
    $ErrorActionPreference = "Stop"
    $ProgressPreference = "SilentlyContinue"
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

    $ClientId = "Iv23liv2jGPurX7KZqUo"          # the GitHub app that carries the sign-in. Public by design: it is not a secret.
    $Web      = "https://github.com"
    $Api      = "https://api.github.com"
    $KitDir   = Join-Path $env:USERPROFILE "VaultDash-Kit"
    $Entry    = "Install-Vault.cmd"           # what to start, at the top of the kit
    $Agent    = "vault-start"
    $Sites    = @(                            # what the install cannot do without, and why
        @("github.com", "the sign-in and the download"),
        @("api.github.com", "the sign-in and the download"),
        @("codeload.github.com", "the download"),
        @("pypi.org", "the Vault's program libraries"),
        @("files.pythonhosted.org", "the Vault's program libraries"),
        @("claude.ai", "Claude, its sign-in and its installer"),
        @("downloads.claude.ai", "Claude's program files"),
        @("api.anthropic.com", "Claude")
    )

    # The QR code for https://github.com/login/device (version 3, error level M). It never changes.
    $Qr = @(
    "11111110110010101001001111111"
    "10000010111000110111101000001"
    "10111010111100100010001011101"
    "10111010111110000011101011101"
    "10111010100001101011001011101"
    "10000010010101000011101000001"
    "11111110101010101010101111111"
    "00000000110100011101000000000"
    "01101011001101110101101011111"
    "11110001000110111000111000101"
    "11100110101000100010100101111"
    "10101101010001101101111001010"
    "01110010001011101100101100000"
    "10110100100010100010111100011"
    "00010111100111001010000100111"
    "01000001011110001110100100001"
    "01001110110011011100111001010"
    "00111100001101110100111000111"
    "10111110101110001000010101011"
    "01000100011101010110101010001"
    "10010011001010101101111110010"
    "00000000111001101101100010011"
    "11111110101000001111101010111"
    "10000010010010101110100010001"
    "10111010111011011100111111001"
    "10111010000100110100110010100"
    "10111010111111000111000110101"
    "10000010111010111101101100010"
    "11111110011011001110100010011"
    )

    function Say($t) { Write-Host ("  " + $t) }
    function Stop-WithMessage($t) {
        Write-Host ""
        Write-Host ("  STOPPED: " + $t) -ForegroundColor Red
        Write-Host ""
        throw "vault-start-stopped"
    }
    function Get-Api($path, $token) {
        $h = @{ Authorization = "Bearer $token"; Accept = "application/vnd.github+json"; "X-GitHub-Api-Version" = "2022-11-28" }
        return Invoke-RestMethod -Method Get -Uri ($Api + $path) -Headers $h -UserAgent $Agent -TimeoutSec 30
    }

    function Test-Site($name) {
        # "" when the address answers over https (any answer counts), else what went wrong
        $why = ""
        for ($i = 0; $i -lt 2; $i++) {
            try { [void](Invoke-WebRequest -UseBasicParsing -Method Head -Uri ("https://" + $name + "/") -TimeoutSec 10 -UserAgent $Agent); return "" }
            catch {
                if ($_.Exception.Response) { return "" }
                $why = "" + $_.Exception.Message
                if ($why -match "trust|SSL|TLS|certificate") { $why = "a security device is replacing its certificate" } else { $why = "no answer" }
            }
        }
        return $why
    }
    function Test-ThisPc {
        # what would stop the install, as sentences the company's IT can act on
        $stop = New-Object System.Collections.ArrayList
        $mode = "" + $ExecutionContext.SessionState.LanguageMode
        if ($mode -ne "FullLanguage") { [void]$stop.Add("PowerShell runs in $mode mode on this PC. Please allow full PowerShell for this user (AppLocker / App Control policy).") }
        $arch = "" + $env:PROCESSOR_ARCHITEW6432; if (-not $arch) { $arch = "" + $env:PROCESSOR_ARCHITECTURE }
        if ($arch -ne "AMD64") { [void]$stop.Add("The processor type is $arch. The Vault needs a 64-bit Intel or AMD PC.") }
        foreach ($s in @(Get-ExecutionPolicy -List)) {
            # set on purpose by an administrator, and too strict for the installer. It is not overridden here.
            if (("" + $s.Scope) -in "MachinePolicy", "UserPolicy", "LocalMachine" -and ("" + $s.ExecutionPolicy) -in "AllSigned", "Restricted") {
                [void]$stop.Add("The PowerShell script policy ($($s.Scope)) is $($s.ExecutionPolicy). Please set it to RemoteSigned for this PC.")
            }
        }
        try {
            $free = [math]::Round((New-Object IO.DriveInfo($env:SystemDrive)).AvailableFreeSpace / 1GB)
            if ($free -lt 5) { [void]$stop.Add("Only $free GB is free on $env:SystemDrive. The install needs 5 GB.") }
        } catch {}
        foreach ($s in $Sites) {
            $why = Test-Site $s[0]
            if ($why) { [void]$stop.Add("This PC cannot use https://$($s[0]) ($why). Please allow it: $($s[1]).") }
        }
        return ,@($stop)
    }

    Write-Host ""
    Write-Host "  VAULTDASH - starter" -ForegroundColor White
    if ($ClientId -notmatch "^[A-Za-z0-9._-]{12,}$" -or $ClientId -like "PUT-*") {
        Stop-WithMessage "this starter is not finished yet: the GitHub app's Client ID has not been filled in."
    }

    # ------------------------------------------------------------ 0. can this PC take the install?
    Say "Checking this PC (about 10 seconds)..."
    $stop = Test-ThisPc
    if ($stop.Count -gt 0) {
        $note = @("Please help with the VaultDash install on this PC: " + $env:COMPUTERNAME, "") + @($stop | ForEach-Object { "- " + $_ }) +
                @("", "Checked " + (Get-Date -Format "yyyy-MM-dd HH:mm") + ". Nothing was installed or changed.")
        Write-Host ""
        foreach ($l in $stop) { Write-Host ("   - " + $l) -ForegroundColor Yellow }
        $desk = [Environment]::GetFolderPath("Desktop"); if (-not $desk) { $desk = $env:USERPROFILE }
        $file = Join-Path $desk "Vault-For-IT.txt"
        try { [IO.File]::WriteAllLines($file, [string[]]$note); $where = "The list is saved on the Desktop as Vault-For-IT.txt." } catch { $where = "Copy the lines above." }
        Stop-WithMessage ("your IT has to change something first. " + $where + " Send it to them, and run the same line again when it is done.")
    }
    Say "This PC can take the install."

    # ------------------------------------------------------------ 1. ask GitHub for a sign-in code
    try {
        $dev = Invoke-RestMethod -Method Post -Uri "$Web/login/device/code" -Headers @{ Accept = "application/json" } `
                 -Body @{ client_id = $ClientId } -UserAgent $Agent -TimeoutSec 30
    } catch { Stop-WithMessage ("GitHub could not be reached. Check the internet connection. (" + $_.Exception.Message + ")") }
    if (-not $dev.device_code -or -not $dev.user_code) {
        Stop-WithMessage ("GitHub did not give a sign-in code. It said: " + ("" + $dev.error_description + " " + $dev.error).Trim())
    }
    $wait = 5; if ($dev.interval) { $wait = [int]$dev.interval }
    $deadline = (Get-Date).AddSeconds(900); if ($dev.expires_in) { $deadline = (Get-Date).AddSeconds([int]$dev.expires_in - 5) }

    # ------------------------------------------------------------ 2. the window: QR code and short code
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    $n = $Qr.Count; $quiet = 4; $cell = 9
    $side = ($n + 2 * $quiet) * $cell
    $bmp = New-Object System.Drawing.Bitmap($side, $side)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.Clear([System.Drawing.Color]::White)
    for ($y = 0; $y -lt $n; $y++) {
        $row = $Qr[$y]
        for ($x = 0; $x -lt $n; $x++) {
            if ($row[$x] -eq "1") { $g.FillRectangle([System.Drawing.Brushes]::Black, ($x + $quiet) * $cell, ($y + $quiet) * $cell, $cell, $cell) }
        }
    }
    $g.Dispose()

    $W = 480
    $form = New-Object System.Windows.Forms.Form
    $form.Text = "VaultDash - approve this install"
    $form.ClientSize = New-Object System.Drawing.Size($W, 690)
    $form.StartPosition = "CenterScreen"
    $form.FormBorderStyle = "FixedDialog"
    $form.MaximizeBox = $false
    $form.BackColor = [System.Drawing.Color]::White
    $form.TopMost = $true
    function Add-Line($text, $top, $height, $size, $style, $color, $family) {
        $l = New-Object System.Windows.Forms.Label
        $l.Text = $text
        $l.SetBounds(10, $top, $W - 20, $height)
        $l.TextAlign = "MiddleCenter"
        $l.Font = New-Object System.Drawing.Font($family, $size, $style)
        $l.ForeColor = $color
        $form.Controls.Add($l)
        return $l
    }
    $black = [System.Drawing.Color]::Black
    $gray = [System.Drawing.Color]::FromArgb(90, 90, 90)
    $navy = [System.Drawing.Color]::FromArgb(31, 58, 95)
    $band = New-Object System.Windows.Forms.Label
    $band.Text = "VaultDash   |   approve this install"
    $band.SetBounds(0, 0, $W, 50)
    $band.TextAlign = "MiddleCenter"
    $band.Font = New-Object System.Drawing.Font("Segoe UI", 14, [System.Drawing.FontStyle]::Bold)
    $band.ForeColor = [System.Drawing.Color]::White
    $band.BackColor = $navy
    $form.Controls.Add($band)
    [void](Add-Line "1.  On site: scan this with a phone camera." 56 28 11 ([System.Drawing.FontStyle]::Regular) $black "Segoe UI")
    $pic = New-Object System.Windows.Forms.PictureBox
    $pic.SetBounds([int](($W - $side) / 2), 90, $side, $side)
    $pic.Image = $bmp
    $form.Controls.Add($pic)
    $below = 90 + $side
    [void](Add-Line "2.  By phone: read this code to the person setting up your Vault." ($below + 8) 28 11 ([System.Drawing.FontStyle]::Regular) $black "Segoe UI")
    [void](Add-Line ("" + $dev.user_code) ($below + 40) 70 34 ([System.Drawing.FontStyle]::Bold) $navy "Consolas")
    [void](Add-Line "3.  They approve it on their own phone. This window then closes." ($below + 114) 28 11 ([System.Drawing.FontStyle]::Regular) $black "Segoe UI")
    $status = Add-Line "Waiting for the approval..." ($below + 150) 26 10 ([System.Drawing.FontStyle]::Italic) $gray "Segoe UI"
    [void](Add-Line "The code is typed at  github.com/login/device  after signing in to GitHub." ($below + 180) 24 9 ([System.Drawing.FontStyle]::Regular) $gray "Segoe UI")
    [void](Add-Line "Close this window to cancel." ($below + 204) 22 9 ([System.Drawing.FontStyle]::Regular) $gray "Segoe UI")

    Say "A window with a short code is open. Read this code to the person setting up your Vault:  $($dev.user_code)"
    $form.Show()
    $form.Activate()
    # the window is up; the loop below keeps it alive while it waits

    # ------------------------------------------------------------ 3. wait for the approval
    $token = $null
    $why = ""
    $next = (Get-Date).AddSeconds($wait)
    while ($form.Visible -and -not $token -and -not $why) {
        [System.Windows.Forms.Application]::DoEvents()
        Start-Sleep -Milliseconds 80
        if ((Get-Date) -gt $deadline) { $why = "the code ran out before it was approved. Run the starter again for a new one."; break }
        if ((Get-Date) -lt $next) { continue }
        $r = $null
        try {
            $r = Invoke-RestMethod -Method Post -Uri "$Web/login/oauth/access_token" -Headers @{ Accept = "application/json" } `
                   -Body @{ client_id = $ClientId; device_code = $dev.device_code; grant_type = "urn:ietf:params:oauth:grant-type:device_code" } `
                   -UserAgent $Agent -TimeoutSec 20
        } catch { $status.Text = "Could not reach GitHub just now. Trying again..." }
        $next = (Get-Date).AddSeconds($wait)
        if (-not $r) { continue }
        if ($r.access_token) { $token = "" + $r.access_token; break }
        switch ("" + $r.error) {
            "authorization_pending" { $status.Text = "Waiting for the approval..." }
            "slow_down"             { $wait += 5; $next = (Get-Date).AddSeconds($wait) }
            "expired_token"         { $why = "the code ran out before it was approved. Run the starter again for a new one." }
            "access_denied"         { $why = "the approval was refused." }
            default                 { $why = "GitHub refused the sign-in: " + ("" + $r.error_description + " (" + $r.error + ")").Trim() }
        }
    }
    $closedByHand = (-not $form.Visible) -and (-not $token) -and (-not $why)
    $form.Close(); $form.Dispose(); $bmp.Dispose()
    if ($closedByHand) { Stop-WithMessage "the sign-in window was closed. Nothing was downloaded." }
    if (-not $token) { Stop-WithMessage $why }
    Say "Approved."

    # ------------------------------------------------------------ 4. the custom install on file for THIS PC
    # A kit records the PC it was set for in install\<name>\vault.json ("pc": { "computer": ... }). Only the kit
    # that names this PC is downloaded, or, when none does, the one that is open for a first claim.
    $pcName = ("" + $env:COMPUTERNAME).Trim()
    $repo = $null; $vault = $null; $record = ""; $seen = 0; $claims = @()
    try {
        foreach ($inst in @((Get-Api "/user/installations?per_page=100" $token).installations)) {
            foreach ($r in @((Get-Api ("/user/installations/" + $inst.id + "/repositories?per_page=100") $token).repositories)) {
                if (-not $r -or -not $r.full_name) { continue }
                $seen++
                $folders = @()
                try {
                    # GitHub answers with a list; it arrives as one object, so it is walked item by item here
                    $listing = Get-Api ("/repos/" + $r.full_name + "/contents/install") $token
                    $folders = @(foreach ($e in @($listing)) { if ($e -and ("" + $e.type) -eq "dir") { $e } })
                } catch { }       # no install folder: not a Vault kit
                foreach ($f in $folders) {
                    $d = $null
                    try {
                        $file = Get-Api ("/repos/" + $r.full_name + "/contents/install/" + [uri]::EscapeDataString("" + $f.name) + "/vault.json") $token
                        $json = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String((("" + $file.content) -replace "\s", "")))
                        $d = $json.TrimStart([char]0xFEFF) | ConvertFrom-Json
                    } catch { }
                    if ($d -and $d.pc -and $pcName -and (("" + $d.pc.computer).Trim() -ieq $pcName)) { $repo = $r; $vault = $d; $record = "" + $f.name; break }
                    # open for a claim: only while the record names no PC at all
                    if ($d -and $d.pc -and -not ("" + $d.pc.computer).Trim() -and $d.pc.claim -and $d.pc.claim.open -eq $true) {
                        $claims += [pscustomobject]@{ Repo = $r; Vault = $d; Record = "" + $f.name }
                    }
                }
                if ($repo) { break }
            }
            if ($repo) { break }
        }
    } catch { $token = $null; Stop-WithMessage ("the sign-in worked, but GitHub would not list the Vault kit. (" + $_.Exception.Message + ")") }
    if ($seen -eq 0) {
        $token = $null
        Stop-WithMessage "the sign-in worked, but it cannot see a Vault kit. The sign-in app has to be installed on the kit's repository, and the person who approved needs access to it."
    }
    $claimed = $false
    if (-not $repo -and $pcName) {
        # every condition has to hold. Anything missing or unreadable in the record counts as "no".
        $login = ""; $model = ""
        if ($claims.Count -gt 0) {
            try { $login = "" + (Get-Api "/user" $token).login } catch {}
            try { $model = ("" + (Get-CimInstance Win32_ComputerSystem).Model).Trim() } catch {}
        }
        $today = Get-Date -Format "yyyy-MM-dd"
        $fits = @($claims | Where-Object {
            $c = $_.Vault.pc.claim
            ("" + $c.until) -match "^\d{4}-\d\d-\d\d$" -and [string]::CompareOrdinal($today, "" + $c.until) -le 0 -and
            $login -and $login -ieq ("" + $c.approver) -and
            ("" + $c.model).Trim().Length -ge 4 -and $model.IndexOf(("" + $c.model).Trim(), [StringComparison]::OrdinalIgnoreCase) -ge 0
        })
        if ($fits.Count -eq 1) {
            $first = (("" + $fits[0].Vault.person).Trim() -split "\s+")[0].ToUpper()
            Write-Host ""
            Say ("One install is waiting for its first PC: " + $fits[0].Vault.person + ", " + $fits[0].Vault.client + ".")
            Say ("This PC is " + $pcName + " (" + $model + "), signed in as " + $env:USERNAME + ".")
            $said = ("" + (Read-Host ("  If this is " + $fits[0].Vault.person + "'s own " + $fits[0].Vault.client + " PC, type  " + $first + "  and press Enter. Anything else stops"))).Trim()
            if ($first -and $said -ieq $first) { $repo = $fits[0].Repo; $vault = $fits[0].Vault; $record = $fits[0].Record; $claimed = $true }
        }
    }
    if (-not $repo) {
        $token = $null
        Stop-WithMessage ("no custom install is on file for this PC (" + $pcName + "). Each PC gets its own: run the readiness check on this PC, send its report in, and run the starter again once its install is set up.")
    }
    $branch = "" + $repo.default_branch; if (-not $branch) { $branch = "main" }
    Say ("This PC: " + $pcName)
    Say ("Install on file: " + ("" + $vault.person) + ", " + ("" + $vault.client) + ". " + $(if ($claimed) { "Claimed by this PC now." } else { "Readiness check of " + ("" + $vault.pc.checked) + "." }))

    # ------------------------------------------------------------ 5. download and unpack
    $id = [guid]::NewGuid().ToString("N").Substring(0, 8)
    $zip = Join-Path $env:TEMP ("vdk-" + $id + ".zip")
    $tmp = Join-Path $env:TEMP ("vdk-" + $id)
    function Clear-Download {      # this run's own temporary files, also when it stops early
        Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
    Say "Downloading..."
    try {
        Invoke-WebRequest -UseBasicParsing -Uri ($Api + "/repos/" + $repo.full_name + "/zipball/" + $branch) -OutFile $zip -UserAgent $Agent `
            -Headers @{ Authorization = "Bearer $token"; Accept = "application/vnd.github+json"; "X-GitHub-Api-Version" = "2022-11-28" }
    } catch { $token = $null; Clear-Download; Stop-WithMessage ("the download failed. (" + $_.Exception.Message + ")") }
    $token = $null        # not needed again, and never written anywhere
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    try { [System.IO.Compression.ZipFile]::ExtractToDirectory($zip, $tmp) }
    catch { Clear-Download; Stop-WithMessage ("the download could not be unpacked. (" + $_.Exception.Message + ")") }
    $top = @(Get-ChildItem -LiteralPath $tmp -Directory)
    if ($top.Count -ne 1 -or -not (Test-Path -LiteralPath (Join-Path $top[0].FullName $Entry))) {
        Clear-Download
        Stop-WithMessage "the download does not look like a Vault kit (no $Entry at the top). Nothing was installed."
    }
    if (Test-Path -LiteralPath $KitDir) {
        # keep the earlier copy, moved aside: nothing is deleted
        $aside = $KitDir + ".old-" + (Get-Date -Format "yyyyMMdd-HHmmss")
        Move-Item -LiteralPath $KitDir -Destination $aside
        Say ("An earlier kit was there. It is now at " + $aside)
    }
    $commit = ""; if ($top[0].Name -match "-([0-9a-f]{7,40})$") { $commit = $Matches[1] }      # GitHub names the folder after the version
    Move-Item -LiteralPath $top[0].FullName -Destination $KitDir
    Clear-Download
    $utf = New-Object System.Text.UTF8Encoding($false)
    try { [IO.File]::WriteAllText((Join-Path $KitDir "kit\source.json"), (@{ commit = $commit; downloaded = (Get-Date -Format "yyyy-MM-dd HH:mm") } | ConvertTo-Json), $utf) } catch {}
    if ($claimed) {
        # from here on this copy of the kit names this PC, like any other install
        $vf = Join-Path $KitDir ("install\" + $record + "\vault.json")
        $d = [IO.File]::ReadAllText($vf) | ConvertFrom-Json
        $d.pc.computer = $pcName
        $d.pc.checked = (Get-Date -Format "yyyy-MM-dd")
        $d.pc.claim.open = $false
        [IO.File]::WriteAllText($vf, ($d | ConvertTo-Json -Depth 8), $utf)
        Say ("This install now belongs to " + $pcName + ".")
    }
    Say ("The Vault kit is at " + $KitDir)

    # ------------------------------------------------------------ 6. hand over to the kit's installer
    Say "Starting the installer..."
    Write-Host ""
    & (Join-Path $KitDir $Entry)
    if ($claimed) { Say ("Last thing: this PC's name is  " + $pcName + "  . Give it to the person who keeps the kit, so the record is closed to every other PC.") }
}

try { Start-VaultInstall }
catch {
    if ("" + $_.Exception.Message -ne "vault-start-stopped") {
        Write-Host ""
        Write-Host ("  STOPPED: " + $_.Exception.Message) -ForegroundColor Red
    }
    Write-Host "  Nothing else was changed on this PC. Close this window, or run the starter again."
}
