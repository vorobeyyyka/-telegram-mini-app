import { json, authenticatedUser, ensurePlayer, supabase } from "./_lib/server.js";

const ACTIONS = {
  buy: { rpc: "vorup_buy_gift", args: (id, body) => ({ p_telegram_id: id, p_gift_id: Number(body.gift_id) }) },
  sell: { rpc: "vorup_sell_gift", args: (id, body) => ({ p_telegram_id: id, p_gift_id: Number(body.gift_id) }) },
  daily: { rpc: "vorup_claim_daily", args: id => ({ p_telegram_id: id }) },
  case: { rpc: "vorup_open_case", args: id => ({ p_telegram_id: id }) }
};

export default async function handler(req, res) {
  if (req.method !== "POST") return json(res, 405, { error: "Method not allowed" });
  const user = await authenticatedUser(req, res);
  if (!user) return;
  try {
    await ensurePlayer(user);
    const body = typeof req.body === "string" ? JSON.parse(req.body) : (req.body || {});
    const action = ACTIONS[body.action];
    if (!action) return json(res, 400, { error: "Unknown action" });
    if (["buy", "sell"].includes(body.action) &&
        (!Number.isInteger(Number(body.gift_id)) || Number(body.gift_id) < 0 || Number(body.gift_id) > 10)) {
      return json(res, 400, { error: "Invalid gift" });
    }
    const result = await supabase(`rpc/${action.rpc}`, {
      method: "POST",
      body: JSON.stringify(action.args(String(user.id), body))
    });
    return json(res, 200, { result });
  } catch (error) {
    const message = String(error.message || "");
    const known = ["INSUFFICIENT_BALANCE", "GIFT_NOT_OWNED", "DAILY_ALREADY_CLAIMED", "CASE_COOLDOWN", "INVALID_GIFT", "PLAYER_NOT_FOUND"];
    const code = known.find(x => message.includes(x));
    if (code) return json(res, 409, { error: code });
    console.error("POST /api/action failed:", error);
    return json(res, 500, { error: "Action failed" });
  }
}
