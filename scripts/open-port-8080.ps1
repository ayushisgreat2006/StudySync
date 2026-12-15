# Opens TCP 8080 so a phone on the same Wi-Fi can reach the StudySync API.
# Run as Administrator:
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts\open-port-8080.ps1

$ruleName = 'StudySync API 8080'
$log = Join-Path $PSScriptRoot '..\firewall.log'

try {
    $existing = Get-NetFirewallRule -DisplayName $ruleName -ErrorAction SilentlyContinue
    if ($existing) {
        Set-NetFirewallRule -DisplayName $ruleName -Enabled True -Action Allow -Profile Any -ErrorAction Stop
        'OK (rule updated)' | Out-File -FilePath $log -Encoding utf8
    }
    else {
        New-NetFirewallRule -DisplayName $ruleName -Direction Inbound -Protocol TCP `
            -LocalPort 8080 -Action Allow -Profile Any -ErrorAction Stop | Out-Null
        'OK (rule added)' | Out-File -FilePath $log -Encoding utf8
    }
}
catch {
    ('FAILED: ' + $_.Exception.Message) | Out-File -FilePath $log -Encoding utf8
}
