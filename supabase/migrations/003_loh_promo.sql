-- Add the requested Cyrillic promo code. Run once in Supabase SQL Editor.
-- Promo codes are redeemable once per Telegram user (promo_redemptions unique constraint).
create or replace function public.vorup_redeem_promo(p_telegram_id bigint, p_code text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_code public.promo_codes%rowtype;
  v_balance bigint;
begin
  if p_code is null or length(trim(p_code)) < 1 or length(trim(p_code)) > 40 then
    raise exception 'PROMO_INVALID';
  end if;
  select * into v_code from public.promo_codes
    where code = upper(trim(p_code)) and active = true
    for update;
  if not found then raise exception 'PROMO_INVALID'; end if;
  if v_code.expires_at is not null and v_code.expires_at <= now() then
    raise exception 'PROMO_EXPIRED';
  end if;
  perform 1 from public.players where telegram_id = p_telegram_id for update;
  if not found then raise exception 'PLAYER_NOT_FOUND'; end if;
  begin
    insert into public.promo_redemptions(code, telegram_id)
      values (v_code.code, p_telegram_id);
  exception when unique_violation then
    raise exception 'PROMO_ALREADY_USED';
  end;
  update public.players set balance = balance + v_code.reward
    where telegram_id = p_telegram_id returning balance into v_balance;
  return jsonb_build_object('reward', v_code.reward, 'balance', v_balance);
end;
$$;
revoke all on function public.vorup_redeem_promo(bigint,text) from public, anon, authenticated;
grant execute on function public.vorup_redeem_promo(bigint,text) to service_role;

insert into public.promo_codes(code, reward, active, expires_at)
values ('ЛОХ', 100000, true, null)
on conflict (code) do update
set reward = excluded.reward, active = true, expires_at = null;
