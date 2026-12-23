# VaultDash starter

Puts a VaultDash Vault on the one computer it was set up for.

## 1. Readiness check, before install day

On the PC that is getting the Vault, open PowerShell and run:

```powershell
irm https://raw.githubusercontent.com/rha-vault/vault-start/main/ready.ps1 | iex
```

It looks at the PC and writes a text report to the Desktop: the computer's name, its Windows version and hardware, which web addresses the PC can reach, and the names of the programs installed on it, sorted into estimating, CAD, takeoff, accounting, scheduling and documents. Nothing is installed, nothing is changed and nothing is sent anywhere. Nothing inside any program is read. You open the report, add the web-based programs you use, and email it in.

## 2. Install day

```powershell
irm https://raw.githubusercontent.com/rha-vault/vault-start/main/start.ps1 | iex
```

A window shows a short code and a QR code. The person setting up the Vault approves the code on their own phone, signing in with their own two-factor code. The PC then downloads its own Vault kit to `%USERPROFILE%\VaultDash-Kit` and starts its installer.

The starter first checks that the PC can take the install. If something is blocked, it stops, says what, and saves a note for the company's IT on the Desktop. It does not work around a block.

Every PC gets its own install. A kit is set up for one computer, by name, from that computer's readiness report. The starter downloads only the kit that names the PC it is running on. A PC with no install on file gets nothing.

When a PC's name cannot be known beforehand, its record can be left open for one claim: until a date, on one PC model, with one named person's approval. The starter offers it only to a PC that no record names, and only after the person at the PC types the name it asks for. The record is closed for good when the computer's name is written into it.

## What is and is not in here

| | |
|---|---|
| Keys, passwords, tokens | None. The Client ID in the script is a public identifier, not a secret. |
| The Vault kit | Not here. It is in a private repository that only the approved sign-in can read. |
| What the sign-in can reach | Only the repositories the sign-in app is installed on, read-only. |
| How long the sign-in lasts | Up to 8 hours. It is held in memory only and never written to the PC. |
| Your HCSS credential | Never here and never in the kit. It is typed on your own computer on install day and stays there. |

Without the approval, the script does nothing but show a sign-in code.

## If it stops

| It says | Do |
|---|---|
| Your IT has to change something first | Send them `Vault-For-IT.txt` from the Desktop, then run the line again. |
| The code ran out | Run the line again for a new code. Codes last 15 minutes. |
| No custom install is on file for this PC | Run the readiness check on the PC and send the report in. The line works once that PC's install has been set up. |
| It cannot see a Vault kit | The sign-in app must be installed on the kit's repository, and the person who approved needs access to that repository. |
| An earlier kit was there | Nothing is lost. The earlier folder is renamed `VaultDash-Kit.old-<date>-<time>`. |
