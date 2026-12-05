$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$files = @(
  @{ Path = 'test/controllers/zakat_controller_test.rb'; Old = 'valid_params(base_currency: "EUR")'; New = 'valid_params(base_currency: "CHF")' },
  @{ Path = 'test/services/zakat/reviewed_import_test.rb'; Old = '@manifest["policies"][0]["nisabs"][0]["currency"] = "EUR"'; New = '@manifest["policies"][0]["nisabs"][0]["currency"] = "CHF"' }
)
foreach ($entry in $files) {
  $file = Join-Path $root $entry.Path
  if (!(Test-Path $file)) { continue }
  $content = [System.IO.File]::ReadAllText($file)
  if ($content.Contains($entry.Old)) {
    [System.IO.File]::WriteAllText($file, $content.Replace($entry.Old, $entry.New), [System.Text.UTF8Encoding]::new($false))
    Write-Output "Updated obsolete unsupported-EUR assertion: $($entry.Path)"
  } else { Write-Output "No matching old assertion: $($entry.Path)" }
}
