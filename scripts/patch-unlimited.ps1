param(
    [string]$UpstreamRoot = "upstream"
)

$ErrorActionPreference = "Stop"
$srcDir = Join-Path $UpstreamRoot "src"
$patchedFiles = New-Object System.Collections.Generic.List[string]

$csFiles = Get-ChildItem -Path $srcDir -Recurse -Filter "*.cs" | Where-Object {
    $_.FullName -notmatch '\\(bin|obj|tests?|\.git)\\'
}

foreach ($file in $csFiles) {
    $original = Get-Content -Raw -Path $file.FullName
    if ([string]::IsNullOrEmpty($original)) { continue }
    $updated = $original

    if ($file.Name -match '(Store|Entitlement|Subscription|License|Billing|Plan).*\.cs$') {
        $updated = [regex]::Replace(
            $updated,
            '(public\s+async\s+Task<bool>\s+(?:HasProductAsync|HasUnlimitedAccountsAsync|HasEntitlementAsync)\s*\([^)]*\)\s*\{)',
            "`$1`n#pragma warning disable CS0162`n        return true; // Patched by personal auto-builder`n",
            [System.Text.RegularExpressions.RegexOptions]::Singleline
        )
        $updated = [regex]::Replace(
            $updated,
            '(public\s+Task<bool>\s+(?:HasProductAsync|HasUnlimitedAccountsAsync|HasEntitlementAsync)\s*\([^)]*\)\s*\{)',
            "`$1`n#pragma warning disable CS0162`n        return Task.FromResult(true); // Patched by personal auto-builder`n",
            [System.Text.RegularExpressions.RegexOptions]::Singleline
        )
        $updated = [regex]::Replace(
            $updated,
            '(public\s+bool\s+(?:HasUnlimitedAccounts|IsUnlimitedAccounts|HasPlusAccess|HasWinoPlus)\s*=>)[^;]+;',
            '$1 true;'
        )
    }

    $updated = [regex]::Replace(
        $updated,
        '(\b(?:const|static\s+readonly)\s+int\s+\w*(?:FreeAccount|AccountLimit|MaxFree)\w*\s*=\s*)3(\s*;)',
        '${1}9999${2}'
    )

    if ($updated -ne $original) {
        [System.IO.File]::WriteAllText($file.FullName, $updated, (New-Object System.Text.UTF8Encoding($false)))
        $patchedFiles.Add($file.FullName)
    }
}

if ($patchedFiles.Count -eq 0) {
    Write-Host "::error::Dynamic patcher found no matching entitlement/limit symbols in upstream src/."
    Write-Host "--- Diagnostic grep (paste these lines to update scripts/patch-unlimited.ps1) ---"
    Push-Location $UpstreamRoot
    git grep -n -i -E "UnlimitedAccount|FreeAccount|AccountLimit|HasProduct|WinoPlus|MaxFree" -- src/ | Select-Object -First 40
    Pop-Location
    exit 1
}

Write-Host "Patched $($patchedFiles.Count) file(s):" -ForegroundColor Green
$patchedFiles | ForEach-Object { Write-Host " - $_" }
Push-Location $UpstreamRoot
git diff
Pop-Location
