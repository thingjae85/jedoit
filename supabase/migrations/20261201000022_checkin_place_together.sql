-- 전후 인증: '전'을 찍은 시각(걸린 시간)과 전후 변화량
-- 장소 인증: 방장이 정한 장소 근처에서만 인증. 같은 장소에서 30분 안에 인증한 친구는 '같이 인증'

alter table public.checkin_slots add column if not exists before_at timestamptz;
alter table public.checkin_slots add column if not exists change_pct smallint
  check (change_pct between 0 and 100);
alter table public.checkin_slots add column if not exists place_at timestamptz;
alter table public.checkin_slots add column if not exists together boolean not null default false;

alter table public.rooms add column if not exists place_name text;
alter table public.rooms add column if not exists place_lat double precision;
alter table public.rooms add column if not exists place_lng double precision;
alter table public.rooms add column if not exists place_radius int not null default 150
  check (place_radius between 50 and 1000);

-- 장소 확인 기록. 좌표는 남기지 않고 거리와 시각만 둔다. 30분 동안 인증에 쓸 수 있다.
create table if not exists public.place_passes (
  room_id uuid not null references public.rooms(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  slot_date date not null,
  verified_at timestamptz not null,
  distance_m int not null,
  primary key (room_id, user_id, slot_date)
);
alter table public.place_passes enable row level security;

-- 같이 인증 보너스는 방마다 하루 한 번
create table if not exists public.together_bonus (
  room_id uuid not null references public.rooms(id) on delete cascade,
  slot_date date not null,
  created_at timestamptz not null default now(),
  primary key (room_id, slot_date)
);
alter table public.together_bonus enable row level security;

-- 두 좌표 사이 거리(m)
create or replace function public._distance_m(lat1 double precision, lng1 double precision,
                                              lat2 double precision, lng2 double precision)
returns double precision language sql immutable as $$
  select 2 * 6371000 * asin(sqrt(
    power(sin(radians(lat2 - lat1) / 2), 2) +
    cos(radians(lat1)) * cos(radians(lat2)) * power(sin(radians(lng2 - lng1) / 2), 2)))
$$;

-- 방장이 인증 장소를 정하거나(name·좌표) 지운다(name null). 끝난 방은 바꿀 수 없다.
create or replace function public._set_room_place_as(r uuid, u uuid, name text,
  lat double precision, lng double precision, radius int)
returns void language plpgsql security definer set search_path = public as $$
declare
  rm rooms;
  n text := nullif(btrim(coalesce(name, '')), '');
begin
  select * into rm from rooms where id = r for update;
  if not found or rm.host_id <> u then raise exception 'place_host_only'; end if;
  if rm.status not in ('recruiting', 'scheduled', 'active') then raise exception 'room_not_active'; end if;
  if n is null then
    update rooms set place_name = null, place_lat = null, place_lng = null where id = r;
    return;
  end if;
  if lat is null or lng is null or lat not between -90 and 90 or lng not between -180 and 180 then
    raise exception 'bad_place';
  end if;
  update rooms set place_name = left(n, 20), place_lat = lat, place_lng = lng,
                   place_radius = least(greatest(coalesce(radius, 150), 50), 1000)
  where id = r;
end $$;

create or replace function public.set_room_place(r uuid, name text,
  lat double precision default null, lng double precision default null, radius int default 150)
returns void language sql security definer set search_path = public as $$
  select public._set_room_place_as(r, auth.uid(), name, lat, lng, radius)
$$;

-- 방의 인증 장소. 좌표는 돌려주지 않는다.
create or replace function public.room_place(r uuid)
returns table (place_name text, place_radius int)
language plpgsql stable security definer set search_path = public as $$
begin
  if not is_active_member(r) then raise exception 'not_member'; end if;
  return query select rm.place_name, rm.place_radius from rooms rm where rm.id = r and rm.place_name is not null;
end $$;

-- 지금 위치가 인증 장소 근처인지 서버가 판정한다. 근처면 30분짜리 확인 기록을 남긴다.
-- 위치 정확도(accuracy, m)는 100m까지만 반경에 더해 준다.
create or replace function public._verify_place_at(r uuid, u uuid, lat double precision, lng double precision,
  accuracy double precision, at timestamptz)
returns table (ok boolean, distance_m int, place_radius int)
language plpgsql security definer set search_path = public as $$
declare
  rm rooms;
  dist double precision;
begin
  if not exists (select 1 from room_members m where m.room_id = r and m.user_id = u and m.status = 'joined') then
    raise exception 'not_member';
  end if;
  select * into rm from rooms where id = r;
  if rm.place_name is null then raise exception 'no_place'; end if;
  if lat is null or lng is null or lat not between -90 and 90 or lng not between -180 and 180 then
    raise exception 'bad_place';
  end if;
  dist := _distance_m(rm.place_lat, rm.place_lng, lat, lng);
  ok := dist <= rm.place_radius + least(greatest(coalesce(accuracy, 0), 0), 100);
  distance_m := round(dist)::int;
  place_radius := rm.place_radius;
  if ok then
    insert into place_passes (room_id, user_id, slot_date, verified_at, distance_m)
    values (r, u, kst_date(at), at, distance_m)
    on conflict on constraint place_passes_pkey do update
      set verified_at = excluded.verified_at, distance_m = excluded.distance_m;
  end if;
  return next;
end $$;

create or replace function public.verify_place(r uuid, lat double precision, lng double precision,
  accuracy double precision default null)
returns table (ok boolean, distance_m int, place_radius int)
language sql security definer set search_path = public as $$
  select * from public._verify_place_at(r, auth.uid(), lat, lng, accuracy, now())
$$;

-- 인증 저장: 장소가 정해진 방은 30분 안의 장소 확인이 있어야 한다.
-- 전후 인증은 '전'을 찍은 시각을 남기고, 같은 장소에서 30분 안에 인증한 친구가 있으면 같이 인증으로 묶는다.
create or replace function public._submit_checkin_at(r uuid, u uuid, ticket uuid, note text, at timestamptz)
returns public.checkin_slots language plpgsql security definer set search_path = public as $$
declare
  rm rooms;
  t upload_tickets;
  b checkin_befores;
  p place_passes;
  s checkin_slots;
  a int;
  d date := kst_date(at);
  media text := 'none';
  file_path text;
  pals int;
begin
  select * into rm from rooms where id = r for update;
  if rm.status = 'scheduled' and at >= rm.starts_at then
    update rooms set status = 'active' where id = r returning * into rm;
  end if;
  if rm.status <> 'active' or at >= rm.ends_at then raise exception 'room_not_active'; end if;
  if not exists (select 1 from room_members where room_id = r and user_id = u and status = 'joined') then
    raise exception 'not_member';
  end if;

  if rm.place_name is not null then
    select * into p from place_passes
    where room_id = r and user_id = u and slot_date = d and verified_at >= at - interval '30 minutes';
    if not found then raise exception 'place_required'; end if;
  end if;

  if rm.checkin_mode = 'light' then
    if coalesce(trim(note), '') = '' then raise exception 'note_required'; end if;
  else
    if ticket is null then raise exception 'media_required'; end if;
    t := _use_ticket(r, u, ticket, at);
    d := t.slot_date;
    file_path := t.path;
    media := case when t.path like '%.jpg' then 'photo' else 'video' end;
    if rm.checkin_mode = 'before_after' then
      if media <> 'photo' then raise exception 'bad_media'; end if;
      select * into b from checkin_befores where room_id = r and user_id = u and slot_date = d;
      if not found then raise exception 'before_required'; end if;
    end if;
  end if;

  insert into checkin_slots as cs
    (room_id, user_id, slot_date, photo_path, memo, checked_at, media_type, before_path, before_note,
     before_at, place_at, change_pct, together)
  values (r, u, d, file_path, left(note, 100), at, media, b.path, b.note, b.created_at, p.verified_at, null, false)
  on conflict (room_id, user_id, slot_date) do update
    set valid = true, photo_path = excluded.photo_path, memo = excluded.memo, checked_at = excluded.checked_at,
        media_type = excluded.media_type, before_path = excluded.before_path, before_note = excluded.before_note,
        before_at = excluded.before_at, place_at = excluded.place_at, change_pct = null, together = false
    where not cs.valid
  returning * into s;
  if s is null then raise exception 'already_checked_in'; end if;
  delete from checkin_befores where room_id = r and user_id = u and slot_date = d;

  if not s.rewarded then
    update checkin_slots set rewarded = true
    where room_id = r and user_id = u and slot_date = s.slot_date returning * into s;
    update rooms set earned = earned + 1 where id = r returning * into rm;
  end if;

  -- 같이 인증: 같은 날, 장소 확인 시각이 30분 안인 다른 친구의 인증
  if s.place_at is not null then
    update checkin_slots c set together = true
    from room_members m
    where c.room_id = r and c.slot_date = s.slot_date and c.user_id <> u and c.valid
      and c.place_at is not null and abs(extract(epoch from c.place_at - s.place_at)) <= 1800
      and m.room_id = c.room_id and m.user_id = c.user_id and m.status = 'joined';
    get diagnostics pals = row_count;
    if pals > 0 then
      update checkin_slots set together = true
      where room_id = r and user_id = u and slot_date = s.slot_date returning * into s;
      insert into together_bonus (room_id, slot_date) values (r, s.slot_date) on conflict do nothing;
      if found then
        update rooms set earned = earned + 1 where id = r returning * into rm;
      end if;
    end if;
  end if;

  select count(*) into a from room_members where room_id = r and status = 'joined';
  if rm.goal_reached_at is null and a >= 1 and rm.earned >= rm.goal then
    update rooms set goal_reached_at = at where id = r;
  end if;
  return s;
end $$;

-- 전후 인증의 변화량(%)을 남긴다. 사진 비교는 앱이 한다.
create or replace function public.set_checkin_change(r uuid, d date, pct int)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not is_active_member(r) then raise exception 'not_member'; end if;
  update checkin_slots set change_pct = least(greatest(pct, 0), 100)
   where room_id = r and user_id = auth.uid() and slot_date = d and before_path is not null;
end $$;

-- 피드: 걸린 시간, 변화량, 인증 장소, 같이 인증한 친구를 함께 돌려준다.
drop function if exists public.room_feed(uuid);
create function public.room_feed(r uuid)
returns table(nickname text, nickname_no integer, is_me boolean, slot_date date, checked_at timestamptz,
              media_type text, media_path text, note text, before_path text, before_note text,
              clap_count integer, fire_count integer, my_clap boolean, my_fire boolean, video_sound boolean,
              before_at timestamptz, change_pct smallint, place_name text, together_with text[])
language plpgsql stable security definer set search_path = public as $$
begin
  if not is_active_member(r) then raise exception 'not_member'; end if;
  return query
  select m.nickname, m.nickname_no, m.user_id = auth.uid(), c.slot_date, c.checked_at,
         c.media_type, c.photo_path, c.memo, c.before_path, c.before_note,
         coalesce(x.claps, 0), coalesce(x.fires, 0), coalesce(x.my_clap, false), coalesce(x.my_fire, false),
         c.video_sound, c.before_at, c.change_pct,
         case when c.place_at is not null then coalesce(rm.place_name, '인증 장소') end,
         case when c.together then (
           select array_agg(case when m2.nickname_no > 1 then m2.nickname || ' ' || m2.nickname_no else m2.nickname end
                            order by c2.place_at)
           from checkin_slots c2
           join room_members m2 on m2.room_id = c2.room_id and m2.user_id = c2.user_id and m2.status = 'joined'
           where c2.room_id = c.room_id and c2.slot_date = c.slot_date and c2.user_id <> c.user_id and c2.valid
             and c2.place_at is not null and abs(extract(epoch from c2.place_at - c.place_at)) <= 1800
         ) end
  from checkin_slots c
  join rooms rm on rm.id = c.room_id
  join room_members m on m.room_id = c.room_id and m.user_id = c.user_id
  left join lateral (
    select count(*) filter (where k.kind = 'clap')::int as claps,
           count(*) filter (where k.kind = 'fire')::int as fires,
           bool_or(k.kind = 'clap' and k.reactor_id = auth.uid()) as my_clap,
           bool_or(k.kind = 'fire' and k.reactor_id = auth.uid()) as my_fire
    from checkin_reactions k
    where k.room_id = c.room_id and k.owner_id = c.user_id and k.slot_date = c.slot_date
  ) x on true
  where c.room_id = r and c.valid and m.status = 'joined'
  order by c.checked_at desc;
end $$;

-- 오늘 찍어 둔 '전' 사진에 찍은 시각과 저장 경로를 더한다 (앱이 사진을 내려받아 구도를 맞춘다).
drop function if exists public.my_before_today(uuid);
create function public.my_before_today(r uuid)
returns table (path text, note text, created_at timestamptz)
language sql stable security definer set search_path = public as $$
  select b.path, b.note, b.created_at from checkin_befores b
  where b.room_id = r and b.user_id = auth.uid() and b.slot_date = kst_date(now())
$$;

revoke execute on function public._set_room_place_as, public._verify_place_at, public._submit_checkin_at,
  public._distance_m from public, anon, authenticated;
revoke execute on function public.set_room_place, public.room_place, public.verify_place,
  public.set_checkin_change, public.room_feed, public.my_before_today from public, anon;
grant execute on function public.set_room_place, public.room_place, public.verify_place,
  public.set_checkin_change, public.room_feed, public.my_before_today to authenticated;
