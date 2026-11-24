param(
  [string]$Command,
  [string]$Arg1,
  [string]$Arg2
)

Write-Host ""

# Check admin privileges.
#$Identity = [Security.Principal.WindowsIdentity]::GetCurrent()
#$Principal = [Security.Principal.WindowsPrincipal]::new($Identity)
#if (-not $Principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator))
#{
#  Write-Host "Please run as administrator."
#  exit 1
#}

# Colours.

$ErrorColour = [ConsoleColor]::Red
#$SuccessColour = [ConsoleColor]::Green
#$WarningColour = [ConsoleColor]::Yellow
$SubHeadingColour = [ConsoleColor]::Blue
#$DebugColour = [ConsoleColor]::Magenta
$HeadingColour = [ConsoleColor]::Cyan

# Directories and files.

$ScriptName = Split-Path $PSCommandPath -Leaf

$ProjectName = Split-Path (Get-Location) -Leaf

$ConfigDir = "out"
$ConfigFile = Join-Path $ConfigDir "unoq.cfg"

$DefaultKey = "$HOME\.ssh\unoq_key"

# Command-line parameters.

$CmdSetup   = "-setup"
$CmdDeploy  = "-deploy"
$CmdStart   = "-start"
$CmdStop    = "-stop"
$CmdRun     = "-run"
$ArgLogs    = "--logs"
$ArgMonitor = "--monitor"
$CmdStatus  = "-status"
$CmdLogs    = "-logs"
$CmdMonitor = "-monitor"
$CmdClean   = "-clean"
$CmdInvoke  = "-invoke"
$CmdHelp    = "-help"

# TODO(JM): start, stop, logs, monitor, status commands are all directly passable to app-cli
# Remove them as options and just add descriptions in the help/readme.

function Load-Config {
  if (!(Test-Path $ConfigFile)) {
    Write-Host ""
    Write-Host "ERROR: Setup has not been run."
    Write-Host ""
    Write-Host "Run:"
    Write-Host "    .\unoq.ps1 -setup <username> <host>"
    exit 1
  }

  $cfg = @{}

  foreach ($line in Get-Content $ConfigFile) {
    if ($line -match '^(.*?)=(.*)$') {
      $cfg[$matches[1]] = $matches[2]
    }
  }

  return $cfg
}

function Invoke-UnoQ {
  param([string]$RemoteCommand)

  $cfg = Load-Config

  ssh -i $cfg.KEY "$($cfg.USERNAME)@$($cfg.HOST)" $RemoteCommand
}

function Stop-App {
  try {
    Invoke-UnoQ "arduino-app-cli app stop ~/ArduinoApps/$ProjectName"
  }
  catch {}
}

function Start-App {
  Stop-App
  Invoke-UnoQ "arduino-app-cli app start ~/ArduinoApps/$ProjectName"
}

function Deploy-Project {
  $cfg = Load-Config

  $RemoteSketch = "~/ArduinoApps/$ProjectName/sketch"

  ssh -i $cfg.KEY "$($cfg.USERNAME)@$($cfg.HOST)" "rm -rf $RemoteSketch && mkdir -p $RemoteSketch"

  Get-ChildItem src -Recurse -File |
  Where-Object { $_.Name -ne "src.ino" } |
  ForEach-Object {

    $relative = $_.FullName.Substring((Resolve-Path "src").Path.Length + 1)
    $remotePath = "$RemoteSketch/$relative".Replace("\","/")

    ssh -i $cfg.KEY "$($cfg.USERNAME)@$($cfg.HOST)" "mkdir -p `"$(dirname '$remotePath')`""

    scp -i $cfg.KEY $_.FullName "$($cfg.USERNAME)@$($cfg.HOST):$remotePath"
  }

  if (Test-Path "src\src.ino") {
    scp -i $cfg.KEY "src\src.ino" "$($cfg.USERNAME)@$($cfg.HOST):$RemoteSketch/sketch.ino"
  }
}

function Setup-Device {
  param(
    [string]$Username,
    [string]$Host
  )

  if (!$Username -or !$Host) {
    Write-Host "Usage:"
    Write-Host ".\unoq.ps1 -setup <username> <host>"
    exit 1
  }

  if (!(Get-Command win-sshpass -ErrorAction SilentlyContinue)) {
    winget install -e --id chuccp.win-sshpass --silent --accept-package-agreements --accept-source-agreements
  }

  New-Item "$HOME\.ssh" -ItemType Directory -Force | Out-Null

  if (!(Test-Path $DefaultKey)) {
    ssh-keygen -t ed25519 -N "" -f $DefaultKey
  }

  $securePassword = Read-Host "Password" -AsSecureString

  $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($securePassword)

  try {
    $password = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr)

    $publicKey = (Get-Content "$DefaultKey.pub" -Raw).Trim()

    win-sshpass -p $password ssh "$Username@$Host" `
      "mkdir -p ~/.ssh &&
        chmod 700 ~/.ssh &&
        echo '$publicKey' >> ~/.ssh/authorized_keys &&
        chmod 600 ~/.ssh/authorized_keys"

    ssh -i $DefaultKey "$Username@$Host" "echo setup complete"
  }
  finally {
    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr)
  }

  New-Item $ConfigDir -ItemType Directory -Force | Out-Null

@"
USERNAME=$Username
HOST=$Host
KEY=$DefaultKey
"@ | Set-Content $ConfigFile

  Write-Host ""
  Write-Host "Setup complete."
}

function Show-Help {
  Write-Host "...Help..." -ForegroundColor $HeadingColour
  Write-Host ""
  Write-Host "Available commands are:" -ForegroundColor $SubHeadingColour
  Write-Host "$CmdSetup  TBD."
  Write-Host "$CmdDeploy TBD." 
  Write-Host "$CmdRun    TBD. Add optional flag $ArgLogs or $ArgMonitor."
  Write-Host "$CmdClean  TBD."
  Write-Host "$CmdInvoke TBD. Add optional arduino-app-cli flags if desired (e.g., TBD)."
  Write-Host "$CmdHelp   Show available commands."
  Write-Host ""
  Write-Host "Usage:" -ForegroundColor $SubHeadingColour
  Write-Host "$ScriptName <command>"
  Write-Host "$ScriptName $CmdSetup"
  Write-Host "$ScriptName $CmdDeploy"
  Write-Host "$ScriptName $CmdRun [optional arduino-app-cli compile flags]"
  Write-Host "$ScriptName $CmdClean"
  Write-Host "$ScriptName $CmdInvoke"
  Write-Host "$ScriptName $CmdHelp"
  Write-Host ""
  Write-Host "Examples:" -ForegroundColor $SubHeadingColour
  Write-Host "$ScriptName $CmdRun $ArgLogs"
  Write-Host "$ScriptName $CmdRun $ArgMonitor"
  Write-Host "$ScriptName $CmdInvoke app start"
  Write-Host "$ScriptName $CmdInvoke app stop"
  Write-Host "$ScriptName $CmdInvoke app restart"
  Write-Host "$ScriptName $CmdInvoke app ps"
  Write-Host ""
}

switch ($Command) {
  $CmdSetup  { Setup-Device $Arg1 $Arg2 }
  $CmdDeploy { Deploy-Project }
  "-start"   { Start-App }
  "-stop"    { Stop-App }
  $CmdRun    {
    Deploy-Project
    Start-App

    if ($Arg1 -eq "--logs") {
      Invoke-UnoQ "arduino-app-cli app logs ~/ArduinoApps/$ProjectName"
    }

    if ($Arg1 -eq "--monitor") {
      Invoke-UnoQ "arduino-app-cli monitor ~/ArduinoApps/$ProjectName"
    }
  }

  "-status"  { Invoke-UnoQ "arduino-app-cli app list" }
  "-logs"    { Invoke-UnoQ "arduino-app-cli app logs ~/ArduinoApps/$ProjectName" }
  "-monitor" { Invoke-UnoQ "arduino-app-cli monitor ~/ArduinoApps/$ProjectName" }
  $CmdClean  {
    Remove-Item $ConfigFile -ErrorAction SilentlyContinue

    $answer = Read-Host "Delete SSH key pair (y/n)"

    if ($answer -eq "y") {
      Remove-Item "$DefaultKey*" -Force -ErrorAction SilentlyContinue
    }
  }

  $CmdHelp { Show-Help }
  default  {
    Write-Host "Error: Invalid command." -ForegroundColor $ErrorColour
    Write-Host ""
    Show-Help
  }
}

Write-Host "...End..." -ForegroundColor $HeadingColour
Write-Host ""