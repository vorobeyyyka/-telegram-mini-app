import { createHmac, timingSafeEqual } from "node:crypto";

const BOT_TOKEN = process.env.TELEGRAM_BOT_TOKEN?.trim();
const SUPABASE_URL = process.env.SUPABASE_URL?.replace(/\/$/, "");
const SUPABASE_SERVICE_ROLE_KEY = process.env.SUPABASE_SERVICE_ROLE_KEY;

export function json(res, status, data) {
  res.status(status).setHeader("Content-Type", "application/json; charset=utf-8");
  res.setHeader("Cache-Control", "no-store");
  return res.end(JSON.stringify(data));
}

export function requireConfig(res) {
  if (!BOT_TOKEN || !SUPABASE_URL || !SUPABASE_SERVICE_ROLE_KEY) {
    json(res, 503, { error: "Server configuration is incomplete" });
    return false;
  }
  return true;
}

export function verifyTelegramInitData(initData) {
  if (!BOT_TOKEN || typeof initData !== "string" || !initData || initData.length > 8192) {
    throw new Error("Telegram authorization is required");
  }
  const params = new URLSearchParams(initData);
  const receivedHash = params.get("hash");
  if (!receivedHash || !/^[a-f0-9]{64}$/i.test(receivedHash)) {
    throw new Error("Invalid Telegram authorization");
  }
  params.delete("hash");
  params.delete("signature");
  const dataCheckString = [...params.entries()]
    .sort(([a], [b]) => (a < b ? -1 : a > b ? 1 : 0))
    .map(([key, value]) => `${key}=${value}`)
    .join("\n");
  const secretKey = createHmac("sha256", BOT_TOKEN).update("WebAppData").digest();
  const calculatedHash = createHmac("sha256", secretKey).update(dataCheckString).digest();
  const suppliedHash = Buffer.from(receivedHash, "hex");
  if (suppliedHash.length !== calculatedHash.length || !timingSafeEqual(suppliedHash, calculatedHash)) {
    throw new Error("Invalid Telegram authorization");
  }
  const authDate = Number(params.get("auth_date"));
  const now = Math.floor(Date.now() / 1000);
  if (!Number.isFinite(authDate) || authDate > now + 60 || now - authDate > 86400) {
    throw new Error("Telegram authorization has expired. Reopen the app.");
  }
  let user;
  try { user = JSON.parse(params.get("user") || "null"); } catch { user = null; }
  if (!user || !Number.isSafeInteger(Number(user.id)) || Number(user.id) <= 0) {
    throw new Error("Telegram user is missing");
  }
  return user;
}

export async function supabase(path, options = {}) {
  const response = await fetch(`${SUPABASE_URL}/rest/v1/${path}`, {
    ...options,
    headers: {
      apikey: SUPABASE_SERVICE_ROLE_KEY,
      Authorization: `Bearer ${SUPABASE_SERVICE_ROLE_KEY}`,
      "Content-Type": "application/json",
      ...(options.headers || {})
    }
  });
  const body = await response.text();
  let data = null;
  try { data = body ? JSON.parse(body) : null; } catch { data = body; }
  if (!response.ok) {
    const error = new Error(data?.message || data?.hint || "Database request failed");
    error.status = response.status;
    throw error;
  }
  return data;
}

export async function authenticatedUser(req, res) {
  if (!requireConfig(res)) return null;
  try {
    return verifyTelegramInitData(req.headers["x-telegram-init-data"]);
  } catch (error) {
    json(res, 401, { error: error.message || "Unauthorized" });
    return null;
  }
}

export async function ensurePlayer(user) {
  const displayName = [user.first_name, user.last_name].filter(Boolean).join(" ").slice(0, 100) || "Игрок";
  const rows = await supabase("players?on_conflict=telegram_id", {
    method: "POST",
    headers: { Prefer: "resolution=merge-duplicates,return=representation" },
    body: JSON.stringify({
      telegram_id: String(user.id),
      username: user.username || null,
      display_name: displayName
    })
  });
  if (!Array.isArray(rows) || !rows[0]) throw new Error("Could not load player profile");
  return rows[0];
}
