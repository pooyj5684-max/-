<#
  동호회 증빙 OCR (Windows 내장 OCR 사용 · 설치 불필요 · 인터넷 미사용)
  - 폴더 안의 영수증 이미지(JPG/PNG/BMP/GIF/TIF)와 PDF를 글자로 읽어
    같은 이름의 .txt 파일로 저장합니다. (예: 러닝_01.jpg → 러닝_01.txt)
  - 그 폴더를 「동호회 증빙 검토실」 1. 파일 넣기의 ② 첨부증빙 폴더 칸에 넣으면 영수증 내용까지 검사됩니다.
  사용법: PowerShell 창에서  .\windows_ocr.ps1 "C:\Users\내이름\Desktop\auto_donghohei"
  ※ 스크립트 실행이 회사 정책으로 막혀 있으면 IT·정보보안팀에 실행 허용을 문의하세요.
#>
param(
  [Parameter(Position = 0)][string]$Folder = (Get-Location).Path,
  [switch]$Force
)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8

if (-not (Test-Path -LiteralPath $Folder -PathType Container)) {
  Write-Host "폴더를 찾을 수 없습니다: $Folder" -ForegroundColor Red; exit 1
}

# ---- Windows 런타임(WinRT) 불러오기 ----
Add-Type -AssemblyName System.Runtime.WindowsRuntime
$null = [Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime]
$null = [Windows.Storage.Streams.InMemoryRandomAccessStream, Windows.Storage.Streams, ContentType = WindowsRuntime]
$null = [Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType = WindowsRuntime]
$null = [Windows.Graphics.Imaging.BitmapDecoder, Windows.Graphics, ContentType = WindowsRuntime]
$null = [Windows.Data.Pdf.PdfDocument, Windows.Data.Pdf, ContentType = WindowsRuntime]
$null = [Windows.Globalization.Language, Windows.Globalization, ContentType = WindowsRuntime]

$asTaskOp = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
  $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' } | Select-Object -First 1
$asTaskAction = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
  $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncAction' } | Select-Object -First 1

function Await($op, [Type]$type) {
  $task = $asTaskOp.MakeGenericMethod($type).Invoke($null, @($op))
  $null = $task.Wait(-1)
  $task.Result
}
function AwaitAction($op) {
  $task = $asTaskAction.Invoke($null, @($op))
  $null = $task.Wait(-1)
}

# ---- 한국어 OCR 엔진 ----
$engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromLanguage([Windows.Globalization.Language]::new('ko'))
if (-not $engine) {
  Write-Host '한국어 OCR이 설치되어 있지 않습니다.' -ForegroundColor Red
  Write-Host '설정 > 시간 및 언어 > 언어 및 지역 > 한국어 > 언어 옵션 > "광학 문자 인식" 설치 후 다시 실행하세요.'
  exit 1
}
$maxDim = [Windows.Media.Ocr.OcrEngine]::MaxImageDimension

function Read-Bitmap($stream) {
  $decoder = Await ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($stream)) ([Windows.Graphics.Imaging.BitmapDecoder])
  if ($decoder.PixelWidth -gt $maxDim -or $decoder.PixelHeight -gt $maxDim) {
    $scale = [Math]::Min($maxDim / $decoder.PixelWidth, $maxDim / $decoder.PixelHeight)
    $tf = [Windows.Graphics.Imaging.BitmapTransform]::new()
    $tf.ScaledWidth = [uint32][Math]::Floor($decoder.PixelWidth * $scale)
    $tf.ScaledHeight = [uint32][Math]::Floor($decoder.PixelHeight * $scale)
    return Await ($decoder.GetSoftwareBitmapAsync(
        [Windows.Graphics.Imaging.BitmapPixelFormat]::Bgra8,
        [Windows.Graphics.Imaging.BitmapAlphaMode]::Premultiplied, $tf,
        [Windows.Graphics.Imaging.ExifOrientationMode]::RespectExifOrientation,
        [Windows.Graphics.Imaging.ColorManagementMode]::DoNotColorManage)) ([Windows.Graphics.Imaging.SoftwareBitmap])
  }
  return Await ($decoder.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])
}
function Ocr-Bitmap($bitmap) {
  $result = Await ($engine.RecognizeAsync($bitmap)) ([Windows.Media.Ocr.OcrResult])
  ($result.Lines | ForEach-Object { $_.Text }) -join "`r`n"
}

$files = Get-ChildItem -LiteralPath $Folder -Recurse -File | Where-Object { $_.Extension -match '^\.(jpe?g|png|bmp|gif|tiff?|pdf)$' }
if (-not $files) { Write-Host '이미지·PDF 파일이 없습니다.' -ForegroundColor Yellow; exit 0 }

$ok = 0; $skip = 0; $fail = 0; $empty = 0; $i = 0
foreach ($f in $files) {
  $i++
  $out = [IO.Path]::ChangeExtension($f.FullName, '.txt')
  if ((Test-Path -LiteralPath $out) -and -not $Force) { $skip++; continue }
  Write-Host ("[{0}/{1}] {2}" -f $i, $files.Count, $f.Name)
  try {
    $sf = Await ([Windows.Storage.StorageFile]::GetFileFromPathAsync($f.FullName)) ([Windows.Storage.StorageFile])
    if ($f.Extension -ieq '.pdf') {
      $pdf = Await ([Windows.Data.Pdf.PdfDocument]::LoadFromFileAsync($sf)) ([Windows.Data.Pdf.PdfDocument])
      $pages = @()
      for ($p = 0; $p -lt $pdf.PageCount; $p++) {
        $page = $pdf.GetPage([uint32]$p)
        $ms = [Windows.Storage.Streams.InMemoryRandomAccessStream]::new()
        $opt = [Windows.Data.Pdf.PdfPageRenderOptions]::new()
        $opt.DestinationWidth = [uint32][Math]::Min(2400, [Math]::Max(1200, $page.Size.Width * 2))
        AwaitAction ($page.RenderToStreamAsync($ms, $opt))
        $pages += "----- $($p + 1) 페이지 -----`r`n" + (Ocr-Bitmap (Read-Bitmap $ms))
        $ms.Dispose(); $page.Dispose()
      }
      $text = $pages -join "`r`n"
    } else {
      $stream = Await ($sf.OpenAsync([Windows.Storage.FileAccessMode]::Read)) ([Windows.Storage.Streams.IRandomAccessStream])
      $text = Ocr-Bitmap (Read-Bitmap $stream)
      $stream.Dispose()
    }
    [IO.File]::WriteAllText($out, $text, (New-Object Text.UTF8Encoding $true))
    if ($text.Trim().Length -lt 10) { $empty++; Write-Host '   글자를 거의 읽지 못했습니다(화질 확인 필요).' -ForegroundColor Yellow }
    $ok++
  } catch {
    $fail++; Write-Host ("   실패: {0}" -f $_.Exception.Message) -ForegroundColor Red
  }
}
Write-Host ''
Write-Host ("완료: 변환 {0}개 / 글자 거의 없음 {1}개 / 이미 있어서 건너뜀 {2}개 / 실패 {3}개" -f $ok, $empty, $skip, $fail) -ForegroundColor Green
Write-Host '이제 이 폴더를 「동호회 증빙 검토실」 1. 파일 넣기의 ② 첨부증빙 폴더 칸에 끌어다 놓으세요.'
