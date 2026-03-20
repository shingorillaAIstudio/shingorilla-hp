// Vercel サーバーレス関数 — OpenAI API プロキシ
// POST /api/chat
// Request:  { messages: [{ role, content }, ...] }
// Response: { reply: "..." }

const SYSTEM_PROMPT = `あなたは「谷川 しんご｜AIエージェント構築代行」のサービス案内AIアシスタントです。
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
- 料金は「目安」として案内し、詳細は個別相談に誘導する`;

module.exports = async function handler(req, res) {
  // CORS ヘッダー
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type');

  // プリフライトリクエスト対応
  if (req.method === 'OPTIONS') {
    return res.status(204).end();
  }

  if (req.method !== 'POST') {
    return res.status(405).json({ error: 'Method Not Allowed' });
  }

  // Vercel 環境変数からAPIキーを取得
  const apiKey = process.env.OPENAI_API_KEY;
  if (!apiKey) {
    return res.status(500).json({ error: 'OPENAI_API_KEY が設定されていません' });
  }

  const { messages } = req.body;
  if (!Array.isArray(messages) || messages.length === 0) {
    return res.status(400).json({ error: 'messages が不正です' });
  }

  try {
    // OpenAI API 呼び出し（Node 18+ のネイティブ fetch を使用）
    const openaiRes = await fetch('https://api.openai.com/v1/chat/completions', {
      method: 'POST',
      headers: {
        'Authorization': `Bearer ${apiKey}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        model: 'gpt-4o-mini',
        messages: [
          { role: 'system', content: SYSTEM_PROMPT },
          ...messages,
        ],
      }),
    });

    if (!openaiRes.ok) {
      const errBody = await openaiRes.text();
      return res.status(openaiRes.status).json({ error: `OpenAI API エラー: ${errBody}` });
    }

    const data = await openaiRes.json();
    const reply = data.choices[0].message.content;

    return res.status(200).json({ reply });

  } catch (err) {
    return res.status(500).json({ error: err.message });
  }
};
