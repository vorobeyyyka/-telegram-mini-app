import { json, authenticatedUser, ensurePlayer, supabase } from "./_lib/server.js";

const ACTIONS = {
  buy: { rpc: "vorup_buy_gift", args: (id, body) => ({ p_telegram_id: id, p_gift_id: Number(body.gift_id) }) },
  sell: { rpc: "vorup_sell_gift", args: (id, body) => ({ p_telegram_id: id, p_gift_id: Number(body.gift_id) }) },
  daily: { rpc: "vorup_claim_daily", args: id => ({ p_telegram_id: id }) },
  promo: { rpc: "vorup_redeem_promo", args: (id, body) => ({ p_telegram_id: id, p_code: String(body.code || "").trim().toUpperCase() }) },
  case: { rpc: "vorup_open_case", args: id => ({ p_telegram_id: id }) },
  upgrade: { rpc: "vorup_run_upgrade", args: (id, body) => ({
    p_telegram_id: id,
    p_balance_stake: Number(body.balance_stake || 0),
    p_gift_ids: Array.isArray(body.gift_ids) ? body.gift_ids.map(Number) : [],
    p_target_gift_id: Number(body.target_gift_id)
  }) }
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
    if (body.action === "upgrade" && (!Number.isInteger(Number(body.target_gift_id)) || Number(body.target_gift_id) < 0 || Number(body.target_gift_id) > 10 || !Number.isSafeInteger(Number(body.balance_stake || 0)) || Number(body.balance_stake || 0) < 0 || (body.gift_ids !== undefined && (!Array.isArray(body.gift_ids) || body.gift_ids.length > 50 || body.gift_ids.some(x => !Number.isInteger(Number(x)) || Number(x) < 0 || Number(x) > 10))))) {
      return json(res, 400, { error: "Invalid upgrade stake" });
    }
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
    const known = ["INSUFFICIENT_BALANCE", "GIFT_NOT_OWNED", "DAILY_ALREADY_CLAIMED", "CASE_COOLDOWN", "INVALID_GIFT", "PLAYER_NOT_FOUND", "INVALID_TARGET", "INVALID_STAKE", "EMPTY_STAKE", "PROMO_INVALID", "PROMO_ALREADY_USED", "PROMO_EXPIRED"];
    const code = known.find(x => message.includes(x));
    if (code) return json(res, 409, { error: code });
    console.error("POST /api/action failed:", error);
    return json(res, 500, { error: "Action failed" });
  }
}
