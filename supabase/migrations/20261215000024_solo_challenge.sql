-- 챌린지를 혼자서도 시작할 수 있게 한다 (참가자 1명 이상이면 시작 확정 가능).
create or replace function public._confirm_start_at(r uuid, u uuid, at timestamptz, tomorrow boolean)
returns rooms
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  rm rooms;
  n int;
  start_ts timestamptz := ((kst_date(at) + case when tomorrow then 1 else 0 end)::timestamp at time zone 'Asia/Seoul');
begin
  select * into rm from rooms where id = r for update;
  if rm.host_id <> u then raise exception 'not_host'; end if;
  if rm.status <> 'recruiting' or at > rm.recruit_expires_at then raise exception 'not_recruiting'; end if;
  select count(*) into n from room_members where room_id = r and status = 'joined';
  if n < 1 then raise exception 'need_two_members'; end if;
  update rooms set status = case when tomorrow then 'scheduled'::room_status else 'active'::room_status end,
                   starts_at = start_ts, ends_at = start_ts + make_interval(days => rm.days),
                   n0 = n, goal = _goal_per_person(rm.days) * n
  where id = r returning * into rm;
  return rm;
end $$;
