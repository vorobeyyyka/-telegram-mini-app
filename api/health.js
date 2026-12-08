import { json } from "./_lib/server.js";

export default async function handler(req, res) {
  if (req.method !== "GET") return json(res, 405, { error: "Method not allowed" });
  const token = process.env.TELEGRAM_BOT_TOKEN?.trim();
  const url = process.env.SUPABASE_URL?.trim();
  const key = process.env.SUPABASE_SERVICE_ROLE_KEY?.trim();
  const result = {
    telegram_token_configured: Boolean(token),
    supabase_url_configured: Boolean(url),
    supabase_service_key_configured: Boolean(key),
    telegram_bot: null,
    telegram_api_ok: false
  };
  if (token) {
    try {
      const response = await fetch("https://api.telegram.org/bot" + token + "/getMe");
      const data = await response.json();
      result.telegram_api_ok = Boolean(response.ok && data.ok && data.result?.is_bot);
      if (result.telegram_api_ok) {
        result.telegram_bot = {
          username: data.result.username || null,
          first_name: data.result.first_name || null
        };
      } else {
        result.telegram_error = data.description || "Telegram getMe failed";
      }
    } catch {
      result.telegram_error = "Could not reach Telegram API";
    }
  }
  return json(res, 200, result);
}
