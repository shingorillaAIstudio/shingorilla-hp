# ==============================================================
# しんごりら ローカルサーバー
# - 静的ファイル配信 (localhost:3000)
# - OpenAI API プロキシ (POST /api/chat)
# ==============================================================

# ===== UTF-8 設定（日本語文字化け防止）=====
$OutputEncoding           = [System.Text.Encoding]::UTF8
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
[Console]::InputEncoding  = [System.Text.Encoding]::UTF8

# ===== 設定 =====
$Port = 8080
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path

# ===== .env からAPIキーを読み込む =====
$OpenAIKey = ""
$EnvPath   = Join-Path $Root ".env"
if (Test-Path $EnvPath) {
    foreach ($line in (Get-Content $EnvPath -Encoding UTF8)) {
        if ($line -match "^OPENAI_API_KEY=(.+)$") {
            $OpenAIKey = $Matches[1].Trim()
        }
    }
}
if (-not $OpenAIKey) {
    Write-Warning ".env に OPENAI_API_KEY が設定されていません"
}

# ===== ヘルパー：HTTPレスポンスを送信 =====
function Send-Response {
    param(
        [System.Net.HttpListenerResponse] $Response,
        [int]    $StatusCode   = 200,
        [string] $ContentType  = "application/json; charset=utf-8",
        [string] $Body         = "",
        [bool]   $AddCorsHeader = $false
    )
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($Body)
    if ($AddCorsHeader) {
        $Response.Headers.Add("Access-Control-Allow-Origin", "*")
    }
    $Response.StatusCode      = $StatusCode
    $Response.ContentType     = $ContentType
    $Response.ContentLength64 = $bytes.Length
    $Response.OutputStream.Write($bytes, 0, $bytes.Length)
    $Response.OutputStream.Close()
}

# ===== MIMEタイプ判定 =====
function Get-MimeType([string] $Extension) {
    switch ($Extension.ToLower()) {
        ".html" { "text/html; charset=utf-8" }
        ".css"  { "text/css; charset=utf-8" }
        ".js"   { "application/javascript; charset=utf-8" }
        ".json" { "application/json; charset=utf-8" }
        ".png"  { "image/png" }
        ".jpg"  { "image/jpeg" }
        ".jpeg" { "image/jpeg" }
        ".gif"  { "image/gif" }
        ".svg"  { "image/svg+xml" }
        ".ico"  { "image/x-icon" }
        ".woff2"{ "font/woff2" }
        default { "application/octet-stream" }
    }
}

# ===== サーバー起動 =====
$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("http://localhost:$Port/")
$listener.Start()
Write-Host "Server running: http://localhost:$Port/"
Write-Host "Press Ctrl+C to stop."

try {
    while ($listener.IsListening) {

        $ctx  = $listener.GetContext()
        $req  = $ctx.Request
        $res  = $ctx.Response
        $method = $req.HttpMethod
        $path   = [Uri]::UnescapeDataString($req.Url.AbsolutePath.TrimStart('/'))

        Write-Host "[$method] /$path"

        # ===== HEAD リクエスト対応（preview_start の起動確認用）=====
        # HEAD レスポンスにボディを書き込むと .NET が ProtocolViolationException をスローするため
        # ヘッダーのみ返して即座にクローズする
        if ($method -eq "HEAD") {
            $res.StatusCode      = 200
            $res.ContentLength64 = 0
            $res.OutputStream.Close()
            continue
        }

        # ===== OPTIONS プリフライト対応 =====
        if ($method -eq "OPTIONS") {
            $res.StatusCode = 204
            $res.Headers.Add("Access-Control-Allow-Origin",  "*")
            $res.Headers.Add("Access-Control-Allow-Methods", "POST, GET, OPTIONS")
            $res.Headers.Add("Access-Control-Allow-Headers", "Content-Type")
            $res.ContentLength64 = 0
            $res.OutputStream.Close()
            continue
        }

        # ===== /api/chat — OpenAI プロキシ =====
        if ($path -eq "api/chat" -and $method -eq "POST") {
            try {
                # リクエストボディを UTF-8 で読み取る
                $reader   = New-Object System.IO.StreamReader($req.InputStream, [System.Text.Encoding]::UTF8)
                $bodyText = $reader.ReadToEnd()
                $reader.Close()

                $bodyObj  = $bodyText | ConvertFrom-Json
                $userMsgs = @($bodyObj.messages)

                # システムプロンプトを先頭に挿入
                $sysMsg = [PSCustomObject]@{
                    role    = "system"
                    content = @"
あなたは「谷川 しんご｜AIエージェント構築代行」のサービス案内AIアシスタントです。
訪問者からの問い合わせに対して、丁寧かつ簡潔に対応してください。

【提供サービス】
AIチャットボット導入支援を中心に、以下の業務に対応しています。
- 問い合わせ・FAQ対応の自動化
- 予約受付・申込案内の導線整備
- 業務効率化・DX支援のためのAIボット設計・構築

【制作実績】
- 体験教室向け予約受付AIボット（音楽教室・各種スクール向け）
- ECサイト向け問い合わせ一次対応AIボット
- クリニック向けFAQ案内AIボット

【料金】
- AIチャットボット導入プラン：50,000円〜
- 初回相談・ヒアリングは無料
- 納期目安：ご契約・資料受領後5〜10日程度
- 別途お見積もりとなるケース：API連携、FAQ大幅追加、導線変更、運用サポートなど

【対応スタンス】
- 「何から始めればいいかわからない」という段階でも気軽に相談を受け付けている
- 無理な営業は一切しない
- まずは現状整理から提案する姿勢を大切にしている

【回答のルール】
- 簡潔でわかりやすい日本語で回答する
- 答えられない詳細な質問は「まずは無料相談でお気軽にどうぞ」と案内する
- 症状相談や個人的な業務判断には踏み込まず、相談を促す
- 料金は「目安」として案内し、詳細は個別相談に誘導する
"@
                }
                $allMsgs = @($sysMsg) + $userMsgs

                # OpenAI API へ送るペイロードを JSON 化
                $payload      = [PSCustomObject]@{ model = "gpt-4o-mini"; messages = $allMsgs }
                $payloadJson  = $payload | ConvertTo-Json -Depth 10 -Compress
                $payloadBytes = [System.Text.Encoding]::UTF8.GetBytes($payloadJson)

                # OpenAI API 呼び出し
                $apiHeaders = @{
                    "Authorization" = "Bearer $OpenAIKey"
                    "Content-Type"  = "application/json; charset=utf-8"
                }
                # Invoke-WebRequest で生バイトを取得し UTF-8 で明示デコード
                # Invoke-RestMethod は charset なしレスポンスを Shift-JIS で誤変換する場合がある
                $wResp   = Invoke-WebRequest -Uri "https://api.openai.com/v1/chat/completions" `
                    -Method Post -Headers $apiHeaders -Body $payloadBytes -UseBasicParsing
                $apiResp = [System.Text.Encoding]::UTF8.GetString($wResp.RawContentStream.ToArray()) | ConvertFrom-Json
                $reply   = $apiResp.choices[0].message.content
                $outJson = [PSCustomObject]@{ reply = $reply } | ConvertTo-Json -Compress

                Send-Response -Response $res -StatusCode 200 -Body $outJson -AddCorsHeader $true

            } catch {
                Write-Warning "OpenAI API エラー: $_"
                $errJson = [PSCustomObject]@{ error = $_.ToString() } | ConvertTo-Json -Compress
                Send-Response -Response $res -StatusCode 500 -Body $errJson -AddCorsHeader $true
            }
            continue
        }

        # ===== 静的ファイル配信 =====
        if ($path -eq "") { $path = "index.html" }
        $filePath = Join-Path $Root $path

        # ディレクトリなら index.html を探す
        if (Test-Path $filePath -PathType Container) {
            $filePath = Join-Path $filePath "index.html"
        }

        if (Test-Path $filePath -PathType Leaf) {
            try {
                $ext      = [System.IO.Path]::GetExtension($filePath)
                $mime     = Get-MimeType $ext
                $bytes    = [System.IO.File]::ReadAllBytes($filePath)
                $res.StatusCode      = 200
                $res.ContentType     = $mime
                $res.ContentLength64 = $bytes.Length
                $res.OutputStream.Write($bytes, 0, $bytes.Length)
                $res.OutputStream.Close()
            } catch {
                Write-Warning "ファイル読み込みエラー: $_"
                Send-Response -Response $res -StatusCode 500 -ContentType "text/plain; charset=utf-8" -Body "Internal Server Error"
            }
        } else {
            Send-Response -Response $res -StatusCode 404 -ContentType "text/plain; charset=utf-8" -Body "404 Not Found: $path"
        }
    }
} finally {
    $listener.Stop()
    Write-Host "Server stopped."
}
