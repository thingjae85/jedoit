-- 프로필 사진: 계정마다 기본 사진 하나, 방마다 그 방에서만 쓰는 사진을 따로 고를 수 있다.
-- 방 사진이 없으면 기본 사진을 보여 주고, 둘 다 없으면 앱이 닉네임 첫 글자를 보여 준다.
-- 사진은 앱이 정사각형 192px JPEG(보통 10~20KB)로 줄여서 올린다.

-- 기본 프로필 사진
create table if not exists public.profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  photo_path text,
  updated_at timestamptz not null default now()
);
alter table public.profiles enable row level security;

-- 그 방에서만 쓰는 사진. 비어 있으면 기본 사진을 쓴다.
alter table public.room_members add column if not exists photo_path text;

-- 사진 저장소: 비공개 버킷, JPEG만, 200KB 이하. 경로는 '<내 사용자 ID>/<파일 이름>.jpg'
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('avatars', 'avatars', false, 204800, array['image/jpeg'])
on conflict (id) do update
  set public = false, file_size_limit = 204800, allowed_mime_types = array['image/jpeg'];

-- [other]의 사진을 지금 사용자가 볼 수 있는지: 나 자신이거나, 내가 참가 중인 방에 함께 있었던 사람.
create or replace function public.can_see_avatar(other uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select other = auth.uid() or exists (
    select 1 from room_members me join room_members them on them.room_id = me.room_id
    where me.user_id = auth.uid() and me.status = 'joined' and them.user_id = other)
$$;
revoke all on function public.can_see_avatar(uuid) from public, anon;
grant execute on function public.can_see_avatar(uuid) to authenticated;

drop policy if exists "avatar upload own folder" on storage.objects;
create policy "avatar upload own folder" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "avatar delete own" on storage.objects;
create policy "avatar delete own" on storage.objects
  for delete to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "avatar read by roommates" on storage.objects;
create policy "avatar read by roommates" on storage.objects
  for select to authenticated
  using (bucket_id = 'avatars' and public.can_see_avatar(((storage.foldername(name))[1])::uuid));

-- 내가 올린 파일인지 확인한다. null은 '사진 지우기'라서 통과.
create or replace function public._check_avatar_path(p text)
returns void language plpgsql stable security definer set search_path = public, storage as $$
begin
  if p is null then return; end if;
  if split_part(p, '/', 1) <> auth.uid()::text
     or not exists (select 1 from storage.objects o where o.bucket_id = 'avatars' and o.name = p) then
    raise exception 'bad_photo';
  end if;
end $$;
revoke all on function public._check_avatar_path(text) from public, anon, authenticated;

-- [p]가 이제 아무 데서도 쓰이지 않으면 p를 돌려준다 (앱이 저장소에서 지운다).
create or replace function public._unused_avatar(p text)
returns text language sql stable security definer set search_path = public as $$
  select case when p is null then null
              when exists (select 1 from profiles where photo_path = p) then null
              when exists (select 1 from room_members where photo_path = p) then null
              else p end
$$;
revoke all on function public._unused_avatar(text) from public, anon, authenticated;

-- 내 기본 프로필 사진 경로. 없으면 null.
create or replace function public.my_profile_photo()
returns text language sql stable security definer set search_path = public as $$
  select photo_path from profiles where user_id = auth.uid()
$$;

-- 기본 프로필 사진 바꾸기·지우기([p]가 null). 더 쓰이지 않는 예전 파일 경로를 돌려준다.
create or replace function public.set_profile_photo(p text)
returns text language plpgsql security definer set search_path = public as $$
declare
  old text;
begin
  if auth.uid() is null then raise exception 'not_signed_in'; end if;
  perform _check_avatar_path(p);
  select photo_path into old from profiles where user_id = auth.uid();
  insert into profiles (user_id, photo_path, updated_at) values (auth.uid(), p, now())
  on conflict (user_id) do update set photo_path = excluded.photo_path, updated_at = now();
  return case when old is distinct from p then _unused_avatar(old) end;
end $$;

-- 이 방에서만 쓰는 사진 바꾸기, 또는 [p]가 null이면 기본 사진으로 돌아가기.
create or replace function public.set_room_photo(r uuid, p text)
returns text language plpgsql security definer set search_path = public as $$
declare
  old text;
begin
  if not is_active_member(r) then raise exception 'not_member'; end if;
  perform _check_avatar_path(p);
  select photo_path into old from room_members
  where room_id = r and user_id = auth.uid() and status = 'joined';
  update room_members set photo_path = p
  where room_id = r and user_id = auth.uid() and status = 'joined';
  return case when old is distinct from p then _unused_avatar(old) end;
end $$;

-- 방 사람들의 프로필 사진 경로. 방 사진이 있으면 그것, 없으면 기본 사진.
-- room_only는 내가 이 방에서만 쓰는 사진을 골랐는지 (마이 탭과 방 화면 안내에 쓴다).
create or replace function public.room_photos(r uuid)
returns table (nickname text, nickname_no int, is_me boolean, photo_path text, room_only boolean)
language plpgsql stable security definer set search_path = public as $$
begin
  if not is_active_member(r) then raise exception 'not_member'; end if;
  return query
  select m.nickname, m.nickname_no, m.user_id = auth.uid(),
         coalesce(m.photo_path, p.photo_path), m.photo_path is not null
  from room_members m left join profiles p on p.user_id = m.user_id
  where m.room_id = r and m.user_id is not null;
end $$;
