-- 같이 했어요 태그: 한 명이 인증을 올리며 함께한 친구를 고르면, 친구가 수락할 때 같은 사진으로 친구의 인증도 올라간다.
-- 거절하면 아무것도 남지 않는다. 태그는 그날(한국 시간) 안에만 수락할 수 있다.

create table if not exists public.together_tags (
  room_id uuid not null references public.rooms(id) on delete cascade,
  owner_id uuid not null references auth.users(id) on delete cascade,   -- 사진을 올린 사람
  slot_date date not null,
  friend_id uuid not null references auth.users(id) on delete cascade,  -- 태그된 친구
  status text not null default 'pending' check (status in ('pending', 'accepted', 'declined')),
  created_at timestamptz not null default now(),
  answered_at timestamptz,
  primary key (room_id, owner_id, slot_date, friend_id)
);
alter table public.together_tags enable row level security;

-- 방금 올린 내 인증에 같이 한 친구들을 태그한다. 친구는 닉네임과 구분 번호로 고른다.
create or replace function public._tag_together_at(r uuid, u uuid, nicks text[], nos int[], at timestamptz)
returns int language plpgsql security definer set search_path = public as $$
declare
  d date := kst_date(at);
  n int := 0;
  f uuid;
  i int;
begin
  if not exists (select 1 from checkin_slots where room_id = r and user_id = u and slot_date = d and valid) then
    raise exception 'checkin_not_found';
  end if;
  for i in 1 .. coalesce(array_length(nicks, 1), 0) loop
    select m.user_id into f from room_members m
    where m.room_id = r and m.status = 'joined' and m.nickname = nicks[i] and m.nickname_no = coalesce(nos[i], 1);
    if f is null or f = u then continue; end if;
    insert into together_tags (room_id, owner_id, slot_date, friend_id)
    values (r, u, d, f) on conflict do nothing;
    if found then n := n + 1; end if;
  end loop;
  return n;
end $$;

create or replace function public.tag_together(r uuid, nicks text[], nos int[])
returns int language sql security definer set search_path = public as $$
  select public._tag_together_at(r, auth.uid(), nicks, nos, now())
$$;

-- 나를 태그한 오늘의 인증들 (수락·거절 대기)
create or replace function public.my_together_invites(r uuid)
returns table (nickname text, nickname_no int, slot_date date, media_type text, media_path text, note text,
               checked_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  if not is_active_member(r) then raise exception 'not_member'; end if;
  return query
  select m.nickname, m.nickname_no, t.slot_date, c.media_type, c.photo_path, c.memo, c.checked_at
  from together_tags t
  join room_members m on m.room_id = t.room_id and m.user_id = t.owner_id and m.status = 'joined'
  join checkin_slots c on c.room_id = t.room_id and c.user_id = t.owner_id and c.slot_date = t.slot_date and c.valid
  where t.room_id = r and t.friend_id = auth.uid() and t.status = 'pending' and t.slot_date = kst_date(now())
  order by t.created_at;
end $$;

-- 태그에 답한다. 수락하면 내 인증이 없을 때 같은 사진·한 줄로 내 인증을 만들고, 두 인증을 같이 인증으로 묶는다.
-- 같이 인증 보너스는 방마다 하루 한 번.
create or replace function public._answer_together_at(r uuid, u uuid, nick text, nick_no int, d date,
  accept boolean, at timestamptz)
returns boolean language plpgsql security definer set search_path = public as $$
declare
  owner uuid;
  tag together_tags;
  src checkin_slots;
  mine checkin_slots;
  rm rooms;
  a int;
begin
  select m.user_id into owner from room_members m
  where m.room_id = r and m.status = 'joined' and m.nickname = nick and m.nickname_no = coalesce(nick_no, 1);
  select * into tag from together_tags
  where room_id = r and owner_id = owner and slot_date = d and friend_id = u for update;
  if not found or tag.status <> 'pending' then raise exception 'tag_not_found'; end if;

  if not accept then
    update together_tags set status = 'declined', answered_at = at
    where room_id = r and owner_id = owner and slot_date = d and friend_id = u;
    return false;
  end if;

  if d <> kst_date(at) then raise exception 'date_changed'; end if;
  select * into rm from rooms where id = r for update;
  if rm.status = 'scheduled' and at >= rm.starts_at then
    update rooms set status = 'active' where id = r returning * into rm;
  end if;
  if rm.status <> 'active' or at >= rm.ends_at then raise exception 'room_not_active'; end if;
  if not exists (select 1 from room_members where room_id = r and user_id = u and status = 'joined') then
    raise exception 'not_member';
  end if;
  select * into src from checkin_slots where room_id = r and user_id = owner and slot_date = d and valid;
  if not found then raise exception 'checkin_not_found'; end if;

  -- 내 인증이 아직 없으면 친구 인증의 사진·한 줄로 만든다. 이미 있으면 그대로 두고 묶기만 한다.
  insert into checkin_slots as cs
    (room_id, user_id, slot_date, photo_path, memo, checked_at, media_type, before_path, before_note,
     before_at, place_at, change_pct, together, video_sound)
  values (r, u, d, src.photo_path, src.memo, at, src.media_type, src.before_path, src.before_note,
          src.before_at, src.place_at, src.change_pct, true, src.video_sound)
  on conflict (room_id, user_id, slot_date) do update
    set valid = true, photo_path = excluded.photo_path, memo = excluded.memo, checked_at = excluded.checked_at,
        media_type = excluded.media_type, before_path = excluded.before_path, before_note = excluded.before_note,
        before_at = excluded.before_at, place_at = excluded.place_at, change_pct = excluded.change_pct,
        together = true, video_sound = excluded.video_sound
    where not cs.valid
  returning * into mine;
  if mine is null then
    update checkin_slots set together = true where room_id = r and user_id = u and slot_date = d;
  elsif not mine.rewarded then
    update checkin_slots set rewarded = true where room_id = r and user_id = u and slot_date = d;
    update rooms set earned = earned + 1 where id = r returning * into rm;
  end if;
  update checkin_slots set together = true where room_id = r and user_id = owner and slot_date = d;
  update together_tags set status = 'accepted', answered_at = at
  where room_id = r and owner_id = owner and slot_date = d and friend_id = u;

  insert into together_bonus (room_id, slot_date) values (r, d) on conflict do nothing;
  if found then
    update rooms set earned = earned + 1 where id = r returning * into rm;
  end if;
  select count(*) into a from room_members where room_id = r and status = 'joined';
  if rm.goal_reached_at is null and a >= 1 and rm.earned >= rm.goal then
    update rooms set goal_reached_at = at where id = r;
  end if;
  return true;
end $$;

create or replace function public.answer_together(r uuid, nick text, nick_no int, d date, accept boolean)
returns boolean language sql security definer set search_path = public as $$
  select public._answer_together_at(r, auth.uid(), nick, nick_no, d, accept, now())
$$;

-- 피드: 같이 인증한 친구 = 같은 장소에서 30분 안에 인증한 친구 + 태그를 수락한 친구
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
                            order by c2.checked_at)
           from checkin_slots c2
           join room_members m2 on m2.room_id = c2.room_id and m2.user_id = c2.user_id and m2.status = 'joined'
           where c2.room_id = c.room_id and c2.slot_date = c.slot_date and c2.user_id <> c.user_id and c2.valid
             and (
               (c.place_at is not null and c2.place_at is not null
                and abs(extract(epoch from c2.place_at - c.place_at)) <= 1800)
               or exists (select 1 from together_tags t
                          where t.room_id = c.room_id and t.slot_date = c.slot_date and t.status = 'accepted'
                            and ((t.owner_id = c.user_id and t.friend_id = c2.user_id)
                              or (t.owner_id = c2.user_id and t.friend_id = c.user_id)))
             )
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

revoke execute on function public._tag_together_at, public._answer_together_at from public, anon, authenticated;
revoke execute on function public.tag_together, public.my_together_invites, public.answer_together, public.room_feed
  from public, anon;
grant execute on function public.tag_together, public.my_together_invites, public.answer_together, public.room_feed
  to authenticated;
