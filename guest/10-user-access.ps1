# Step 10 (CLIENT01): runs AS the test user, over the network, to prove what that user can really reach.
$ErrorActionPreference = 'Stop'
$share = '\\dc01.corp.internal\Departments'
$script:failed = 0
function Test-Item($Name, [scriptblock]$Check) {
    $ok = try { [bool](& $Check) } catch { $false }
    if (-not $ok) { $script:failed++ }
    '{0}  {1}' -f $(if ($ok) { '[PASS]' } else { '[FAIL]' }), $Name
}
function Get-ErrorType([scriptblock]$Action) {
    try { & $Action | Out-Null; 'None' } catch { $_.Exception.GetBaseException().GetType().Name }
}

"Running as: $(whoami.exe)"
"Folders visible in ${share}: $((Get-ChildItem $share).Name -join ', ')"
''
Test-Item 'Only the IT folder is visible' { ((Get-ChildItem $share).Name -join ',') -eq 'IT' }
Test-Item 'Can create and delete a file in IT' {
    $f = "$share\IT\access-test.txt"; Set-Content $f 'test'; $ok = Test-Path $f; Remove-Item $f; $ok -and -not (Test-Path $f)
}
foreach ($dept in 'HR', 'Finance', 'Sales') {
    # Access-based enumeration makes a forbidden folder look as if it does not exist.
    Test-Item "Cannot open $dept (hidden)" { (Get-ErrorType { [IO.Directory]::GetFiles("$share\$dept") }) -eq 'DirectoryNotFoundException' }
    Test-Item "Cannot write to $dept (denied)" { (Get-ErrorType { [IO.File]::WriteAllText("$share\$dept\access-test.txt", 'x') }) -eq 'UnauthorizedAccessException' }
}
''
"$script:failed check(s) failed."
exit [int]($script:failed -gt 0)
