import { json, authenticatedUser, ensurePlayer } from "./_lib/server.js";

export default async function handler(req, res) {
  if (req.method !== "GET") return json(res, 405, { error: "Method not allowed" });
  const user = await authenticatedUser(req, res);
  if (!user) return;
  try {
    const player = await ensurePlayer(user);
    return json(res, 200, {
      player: {
        balance: Number(player.balance || 0),
        wins: Number(player.wins || 0),
        losses: Number(player.losses || 0),
        best_win: Number(player.best_win || 0),
        username: player.username,
        display_name: player.display_name
      }
    });
  } catch (error) {
    console.error("GET /api/me failed:", error);
    return json(res, 500, { error: "Could not load account data" });
  }
}
