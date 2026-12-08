import { json, authenticatedUser, ensurePlayer, supabase } from "./_lib/server.js";

export default async function handler(req, res) {
  if (req.method !== "GET") return json(res, 405, { error: "Method not allowed" });
  const user = await authenticatedUser(req, res);
  if (!user) return;
  try {
    const player = await ensurePlayer(user);
    const id = encodeURIComponent(String(user.id));
    const [inventory, daily, cases] = await Promise.all([
      supabase(`inventory?select=gift_id,quantity&telegram_id=eq.${id}`),
      supabase(`daily_claims?select=claim_date,amount&telegram_id=eq.${id}&order=claim_date.desc&limit=1`),
      supabase(`case_claims?select=claimed_at&telegram_id=eq.${id}&order=claimed_at.desc&limit=1`)
    ]);
    const inventoryItems = (inventory || []).flatMap(row =>
      Array.from({ length: Math.max(0, Math.min(100, Number(row.quantity) || 0)) }, () => Number(row.gift_id))
    );
    return json(res, 200, {
      player: {
        balance: Number(player.balance || 0),
        wins: Number(player.wins || 0),
        losses: Number(player.losses || 0),
        best_win: Number(player.best_win || 0),
        username: player.username,
        display_name: player.display_name
      },
      inventory: inventoryItems,
      last_daily: daily?.[0]?.claim_date || null,
      last_case: cases?.[0]?.claimed_at || null
    });
  } catch (error) {
    console.error("GET /api/me failed:", error);
    return json(res, 500, { error: "Could not load account data" });
  }
}
