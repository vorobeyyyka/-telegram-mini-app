-- VOR UP server-side economy. Run once in Supabase SQL Editor.
-- All RPC functions are callable only with the server's service_role key.

create or replace function public.vorup_buy_gift(p_telegram_id bigint, p_gift_id integer)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_price integer;
  v_balance bigint;
  v_quantity integer;
begin
  v_price := case p_gift_id
    when 0 then 15 when 1 then 25 when 2 then 25 when 3 then 15
    when 4 then 50 when 5 then 50 when 6 then 50 when 7 then 100
    when 8 then 100 when 9 then 100 when 10 then 50
    else null end;
  if v_price is null then raise exception 'INVALID_GIFT'; end if;

  select balance into v_balance from players where telegram_id=p_telegram_id for update;
  if not found then raise exception 'PLAYER_NOT_FOUND'; end if;
  if v_balance < v_price then raise exception 'INSUFFICIENT_BALANCE'; end if;

  update players set balance=balance-v_price where telegram_id=p_telegram_id returning balance into v_balance;
  update inventory set quantity=quantity+1
    where telegram_id=p_telegram_id and gift_id=p_gift_id returning quantity into v_quantity;
  if not found then
    insert into inventory(telegram_id,gift_id,quantity) values(p_telegram_id,p_gift_id,1);
    v_quantity := 1;
  end if;
  return jsonb_build_object('balance',v_balance,'gift_id',p_gift_id,'quantity',v_quantity);
end;
$$;

create or replace function public.vorup_sell_gift(p_telegram_id bigint, p_gift_id integer)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_price integer;
  v_refund integer;
  v_balance bigint;
  v_quantity integer;
begin
  v_price := case p_gift_id
    when 0 then 15 when 1 then 25 when 2 then 25 when 3 then 15
    when 4 then 50 when 5 then 50 when 6 then 50 when 7 then 100
    when 8 then 100 when 9 then 100 when 10 then 50
    else null end;
  if v_price is null then raise exception 'INVALID_GIFT'; end if;
  v_refund := floor(v_price * 0.7);

  select balance into v_balance from players where telegram_id=p_telegram_id for update;
  if not found then raise exception 'PLAYER_NOT_FOUND'; end if;

  update inventory set quantity=quantity-1
    where telegram_id=p_telegram_id and gift_id=p_gift_id and quantity>0
    returning quantity into v_quantity;
  if not found then raise exception 'GIFT_NOT_OWNED'; end if;
  if v_quantity=0 then
    delete from inventory where telegram_id=p_telegram_id and gift_id=p_gift_id and quantity=0;
  end if;

  update players set balance=balance+v_refund where telegram_id=p_telegram_id returning balance into v_balance;
  return jsonb_build_object('balance',v_balance,'gift_id',p_gift_id,'refund',v_refund,'quantity',greatest(v_quantity,0));
end;
$$;

create or replace function public.vorup_claim_daily(p_telegram_id bigint)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_player players%rowtype;
  v_roll numeric;
  v_total numeric := 99.0;
  v_reward integer;
  v_balance bigint;
begin
  select * into v_player from players where telegram_id=p_telegram_id for update;
  if not found then raise exception 'PLAYER_NOT_FOUND'; end if;

  if exists(select 1 from daily_claims where telegram_id=p_telegram_id and claim_date=current_date) then
    raise exception 'DAILY_ALREADY_CLAIMED';
  end if;

  v_roll := random()*v_total;
  v_reward := case
    when v_roll < 24 then 1
    when v_roll < 42 then 2
    when v_roll < 57 then 3
    when v_roll < 67 then 4
    when v_roll < 76 then 5
    when v_roll < 82 then 6
    when v_roll < 87 then 7
    when v_roll < 91 then 8
    when v_roll < 94 then 9
    when v_roll < 96 then 10
    when v_roll < 97.5 then 15
    when v_roll < 98.3 then 20
    when v_roll < 98.7 then 25
    when v_roll < 98.9 then 30
    when v_roll < 98.98 then 40
    else 50 end;

  insert into daily_claims(telegram_id,claim_date,amount) values(p_telegram_id,current_date,v_reward);
  update players set balance=balance+v_reward where telegram_id=p_telegram_id returning balance into v_balance;
  return jsonb_build_object('reward',v_reward,'balance',v_balance);
end;
$$;

create or replace function public.vorup_open_case(p_telegram_id bigint)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_player players%rowtype;
  v_last timestamptz;
  v_roll numeric;
  v_reward_type text;
  v_reward_value integer;
  v_balance bigint;
  v_quantity integer;
  v_label text;
begin
  select * into v_player from players where telegram_id=p_telegram_id for update;
  if not found then raise exception 'PLAYER_NOT_FOUND'; end if;

  select claimed_at into v_last from case_claims
    where telegram_id=p_telegram_id order by claimed_at desc limit 1;
  if v_last is not null and v_last > now()-interval '24 hours' then
    raise exception 'CASE_COOLDOWN';
  end if;

  v_roll := random()*100;
  if v_roll < 55 then v_reward_type:='money'; v_reward_value:=1;
  elsif v_roll < 75 then v_reward_type:='money'; v_reward_value:=5;
  elsif v_roll < 85 then v_reward_type:='money'; v_reward_value:=7;
  elsif v_roll < 92 then v_reward_type:='money'; v_reward_value:=10;
  elsif v_roll < 96 then v_reward_type:='gift'; v_reward_value:=0;
  elsif v_roll < 98 then v_reward_type:='gift'; v_reward_value:=3;
  elsif v_roll < 99.5 then v_reward_type:='gift'; v_reward_value:=2;
  else v_reward_type:='gift'; v_reward_value:=8;
  end if;

  insert into case_claims(telegram_id,reward_type,reward_value)
    values(p_telegram_id,v_reward_type,v_reward_value);

  if v_reward_type='money' then
    update players set balance=balance+v_reward_value where telegram_id=p_telegram_id returning balance into v_balance;
    v_label := v_reward_value::text || ' VOR';
  else
    update inventory set quantity=quantity+1
      where telegram_id=p_telegram_id and gift_id=v_reward_value returning quantity into v_quantity;
    if not found then
      insert into inventory(telegram_id,gift_id,quantity) values(p_telegram_id,v_reward_value,1);
    end if;
    v_balance := v_player.balance;
    v_label := case v_reward_value when 0 then 'Мишка' when 3 then 'Сердце' when 2 then 'Подарок' else 'Кольцо' end;
  end if;

  return jsonb_build_object('type',v_reward_type,'value',v_reward_value,'label',v_label,'balance',v_balance);
end;
$$;

revoke all on function public.vorup_buy_gift(bigint,integer) from public, anon, authenticated;
revoke all on function public.vorup_sell_gift(bigint,integer) from public, anon, authenticated;
revoke all on function public.vorup_claim_daily(bigint) from public, anon, authenticated;
revoke all on function public.vorup_open_case(bigint) from public, anon, authenticated;
grant execute on function public.vorup_buy_gift(bigint,integer) to service_role;
grant execute on function public.vorup_sell_gift(bigint,integer) to service_role;
grant execute on function public.vorup_claim_daily(bigint) to service_role;
grant execute on function public.vorup_open_case(bigint) to service_role;


create or replace function public.vorup_run_upgrade(
  p_telegram_id bigint,
  p_balance_stake bigint,
  p_gift_ids integer[],
  p_target_gift_id integer
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_player players%rowtype;
  v_target_price integer;
  v_stake_value bigint := 0;
  v_chance integer;
  v_won boolean;
  v_balance bigint;
  v_wins integer;
  v_losses integer;
  v_best bigint;
  v_gift_id integer;
  v_need integer;
  v_have integer;
  v_target_name text;
begin
  v_target_price := case p_target_gift_id
    when 0 then 15 when 1 then 25 when 2 then 25 when 3 then 15
    when 4 then 50 when 5 then 50 when 6 then 50 when 7 then 100
    when 8 then 100 when 9 then 100 when 10 then 50
    else null end;
  if v_target_price is null then raise exception 'INVALID_TARGET'; end if;
  if coalesce(p_balance_stake,0)<0 or coalesce(array_length(p_gift_ids,1),0)>50 then
    raise exception 'INVALID_STAKE';
  end if;
  if coalesce(p_balance_stake,0)=0 and coalesce(array_length(p_gift_ids,1),0)=0 then
    raise exception 'EMPTY_STAKE';
  end if;

  select * into v_player from players where telegram_id=p_telegram_id for update;
  if not found then raise exception 'PLAYER_NOT_FOUND'; end if;
  if p_balance_stake>v_player.balance then raise exception 'INSUFFICIENT_BALANCE'; end if;

  v_stake_value := coalesce(p_balance_stake,0);
  if coalesce(array_length(p_gift_ids,1),0)>0 then
    for v_gift_id, v_need in
      select u.gift_id, count(*)::integer
      from unnest(p_gift_ids) as u(gift_id)
      group by u.gift_id
    loop
      if v_gift_id<0 or v_gift_id>10 then raise exception 'INVALID_GIFT'; end if;
      select quantity into v_have from inventory
        where telegram_id=p_telegram_id and gift_id=v_gift_id for update;
      if coalesce(v_have,0)<v_need then raise exception 'GIFT_NOT_OWNED'; end if;
      v_stake_value := v_stake_value + v_need * case v_gift_id
        when 0 then 15 when 1 then 25 when 2 then 25 when 3 then 15
        when 4 then 50 when 5 then 50 when 6 then 50 when 7 then 100
        when 8 then 100 when 9 then 100 when 10 then 50 end;
    end loop;
  end if;

  v_chance := greatest(1,least(90,floor(v_stake_value::numeric/v_target_price*85)::integer));
  v_won := random()*100 < v_chance;

  if p_balance_stake>0 then
    update players set balance=balance-p_balance_stake where telegram_id=p_telegram_id;
  end if;
  if coalesce(array_length(p_gift_ids,1),0)>0 then
    for v_gift_id, v_need in
      select u.gift_id, count(*)::integer
      from unnest(p_gift_ids) as u(gift_id)
      group by u.gift_id
    loop
      update inventory set quantity=quantity-v_need
        where telegram_id=p_telegram_id and gift_id=v_gift_id;
      delete from inventory where telegram_id=p_telegram_id and gift_id=v_gift_id and quantity<=0;
    end loop;
  end if;

  v_target_name := case p_target_gift_id
    when 0 then 'Мишка' when 1 then 'Роза' when 2 then 'Подарок'
    when 3 then 'Сердце' when 4 then 'Торт' when 5 then 'Букет'
    when 6 then 'Ракета' when 7 then 'Кубок' when 8 then 'Кольцо'
    when 9 then 'Алмаз' when 10 then 'Шампанское' end;

  if v_won then
    update inventory set quantity=quantity+1
      where telegram_id=p_telegram_id and gift_id=p_target_gift_id;
    if not found then
      insert into inventory(telegram_id,gift_id,quantity) values(p_telegram_id,p_target_gift_id,1);
    end if;
    update players set wins=wins+1,
      best_win=greatest(best_win,v_target_price)
      where telegram_id=p_telegram_id;
    insert into public_wins(display_name,gift_name,multiplier)
      values(v_player.display_name,v_target_name,round(v_target_price::numeric/greatest(v_stake_value,1),2));
  else
    update players set losses=losses+1 where telegram_id=p_telegram_id;
  end if;

  insert into upgrades(telegram_id,stake_value,target_gift_id,target_value,chance,won)
    values(p_telegram_id,v_stake_value,p_target_gift_id,v_target_price,v_chance,v_won);

  select balance,wins,losses,best_win into v_balance,v_wins,v_losses,v_best
    from players where telegram_id=p_telegram_id;
  return jsonb_build_object(
    'won',v_won,'chance',v_chance,'balance',v_balance,
    'wins',v_wins,'losses',v_losses,'best_win',v_best,
    'target_gift_id',p_target_gift_id,'target_name',v_target_name,
    'target_value',v_target_price,'stake_value',v_stake_value
  );
end;
$$;

revoke all on function public.vorup_run_upgrade(bigint,bigint,integer[],integer) from public, anon, authenticated;
grant execute on function public.vorup_run_upgrade(bigint,bigint,integer[],integer) to service_role;
