-- Sobre Mis Rutas: tablas, permisos y fotos (versión con compartir).
-- Pégalo entero en Supabase > SQL Editor > New query y pulsa Run.
-- Si ya ejecutaste una versión anterior, ejecuta este igualmente: no borra tus datos.

-- 1) Sitios -----------------------------------------------------------
create table if not exists public.sites (
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  id text not null,
  data jsonb not null default '{}'::jsonb,
  deleted boolean not null default false,
  updated_at timestamptz not null default now(),
  primary key (user_id, id)
);
create index if not exists sites_user_updated_idx on public.sites (user_id, updated_at);
create index if not exists sites_updated_idx on public.sites (updated_at);

create or replace function public.touch_updated_at()
returns trigger language plpgsql as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists sites_touch on public.sites;
create trigger sites_touch before insert or update on public.sites
for each row execute function public.touch_updated_at();

-- 2) Quién comparte con quién ------------------------------------------
create table if not exists public.shares (
  owner_id uuid not null references auth.users(id) on delete cascade,
  shared_with uuid not null references auth.users(id) on delete cascade,
  owner_email text not null,
  shared_email text not null,
  can_edit boolean not null default false,
  created_at timestamptz not null default now(),
  primary key (owner_id, shared_with),
  check (owner_id <> shared_with)
);
create index if not exists shares_shared_with_idx on public.shares (shared_with);

-- 3) Funciones de apoyo para las reglas ---------------------------------
create or replace function public.can_read_owner(o text)
returns boolean language sql stable security definer set search_path = '' as $$
  select o = auth.uid()::text
      or exists (select 1 from public.shares s
                 where s.owner_id::text = o and s.shared_with = auth.uid());
$$;

create or replace function public.can_write_owner(o text)
returns boolean language sql stable security definer set search_path = '' as $$
  select o = auth.uid()::text
      or exists (select 1 from public.shares s
                 where s.owner_id::text = o and s.shared_with = auth.uid() and s.can_edit);
$$;

grant execute on function public.can_read_owner(text) to authenticated;
grant execute on function public.can_write_owner(text) to authenticated;

-- 4) Compartir por correo (solo con personas que ya tienen cuenta) -------
create or replace function public.share_with(p_email text, p_can_edit boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_me uuid := auth.uid();
  v_me_email text;
  v_target uuid;
  v_target_email text;
begin
  if v_me is null then raise exception 'not_authenticated'; end if;
  select id, email into v_target, v_target_email
    from auth.users where lower(email) = lower(trim(p_email)) limit 1;
  if v_target is null then raise exception 'user_not_found'; end if;
  if v_target = v_me then raise exception 'self_share'; end if;
  select email into v_me_email from auth.users where id = v_me;
  insert into public.shares (owner_id, shared_with, owner_email, shared_email, can_edit)
  values (v_me, v_target, v_me_email, v_target_email, coalesce(p_can_edit, false))
  on conflict (owner_id, shared_with) do update set can_edit = excluded.can_edit;
end;
$$;

revoke all on function public.share_with(text, boolean) from public, anon;
grant execute on function public.share_with(text, boolean) to authenticated;

-- 5) Reglas de seguridad ---------------------------------------------------
alter table public.sites enable row level security;
alter table public.shares enable row level security;

drop policy if exists "own sites" on public.sites;
drop policy if exists "sites select" on public.sites;
drop policy if exists "sites insert" on public.sites;
drop policy if exists "sites update" on public.sites;
drop policy if exists "sites delete" on public.sites;

create policy "sites select" on public.sites for select
  using (public.can_read_owner(user_id::text));
create policy "sites insert" on public.sites for insert
  with check (public.can_write_owner(user_id::text));
create policy "sites update" on public.sites for update
  using (public.can_write_owner(user_id::text))
  with check (public.can_write_owner(user_id::text));
create policy "sites delete" on public.sites for delete
  using (public.can_write_owner(user_id::text));

drop policy if exists "shares select" on public.shares;
drop policy if exists "shares delete" on public.shares;
create policy "shares select" on public.shares for select
  using (auth.uid() = owner_id or auth.uid() = shared_with);
create policy "shares delete" on public.shares for delete
  using (auth.uid() = owner_id or auth.uid() = shared_with);

revoke all on public.sites from anon;
revoke all on public.shares from anon;
grant select, insert, update, delete on public.sites to authenticated;
grant select, delete on public.shares to authenticated;

-- 6) Cambios en vivo entre dispositivos ----------------------------------------
do $$
begin
  alter publication supabase_realtime add table public.sites;
exception when duplicate_object then null;
end $$;
do $$
begin
  alter publication supabase_realtime add table public.shares;
exception when duplicate_object then null;
end $$;

-- 7) Fotos: privadas; cada persona en su carpeta; las compartidas se pueden ver ---
insert into storage.buckets (id, name, public)
values ('photos', 'photos', false)
on conflict (id) do nothing;

drop policy if exists "own photos" on storage.objects;
drop policy if exists "photos read" on storage.objects;
drop policy if exists "photos insert" on storage.objects;
drop policy if exists "photos update" on storage.objects;
drop policy if exists "photos delete" on storage.objects;

create policy "photos read" on storage.objects for select
  using (bucket_id = 'photos' and public.can_read_owner((storage.foldername(name))[1]));
create policy "photos insert" on storage.objects for insert
  with check (bucket_id = 'photos' and public.can_write_owner((storage.foldername(name))[1]));
create policy "photos update" on storage.objects for update
  using (bucket_id = 'photos' and public.can_write_owner((storage.foldername(name))[1]))
  with check (bucket_id = 'photos' and public.can_write_owner((storage.foldername(name))[1]));
create policy "photos delete" on storage.objects for delete
  using (bucket_id = 'photos' and public.can_write_owner((storage.foldername(name))[1]));


-- 8) Avatares de perfil: privados; cada persona solo ve y cambia el suyo -----
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('profile-avatars', 'profile-avatars', false, 3145728, array['image/jpeg'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "profile avatars read own" on storage.objects;
drop policy if exists "profile avatars insert own" on storage.objects;
drop policy if exists "profile avatars update own" on storage.objects;
drop policy if exists "profile avatars delete own" on storage.objects;

create policy "profile avatars read own" on storage.objects for select to authenticated
  using (bucket_id = 'profile-avatars' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "profile avatars insert own" on storage.objects for insert to authenticated
  with check (bucket_id = 'profile-avatars' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "profile avatars update own" on storage.objects for update to authenticated
  using (bucket_id = 'profile-avatars' and (storage.foldername(name))[1] = auth.uid()::text)
  with check (bucket_id = 'profile-avatars' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "profile avatars delete own" on storage.objects for delete to authenticated
  using (bucket_id = 'profile-avatars' and (storage.foldername(name))[1] = auth.uid()::text);

-- 9) Funciones sociales: privacidad y descubrimiento voluntario -------------
create table if not exists public.social_profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  profile_public boolean not null default false,
  discoverable boolean not null default false,
  share_name boolean not null default true,
  share_avatar boolean not null default false,
  share_about boolean not null default false,
  share_stats boolean not null default false,
  activities_public boolean not null default false,
  about text not null default '' check (char_length(about) <= 300),
  display_name text not null default '' check (char_length(display_name) <= 100),
  coarse_lat double precision,
  coarse_lon double precision,
  updated_at timestamptz not null default now(),
  check ((coarse_lat is null and coarse_lon is null) or
    (coarse_lat between -90 and 90 and coarse_lon between -180 and 180))
);
alter table public.social_profiles enable row level security;
drop policy if exists "social profile owner read" on public.social_profiles;
drop policy if exists "social profile owner insert" on public.social_profiles;
drop policy if exists "social profile owner update" on public.social_profiles;
create policy "social profile owner read" on public.social_profiles for select to authenticated using (user_id = (select auth.uid()));
create policy "social profile owner insert" on public.social_profiles for insert to authenticated with check (user_id = (select auth.uid()));
create policy "social profile owner update" on public.social_profiles for update to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
revoke all on public.social_profiles from anon;
grant select, insert, update on public.social_profiles to authenticated;
create or replace function public.social_can_view_avatar(p_owner uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select auth.uid() is not null and exists(
    select 1 from public.social_profiles sp where sp.user_id=p_owner and sp.profile_public and sp.share_avatar
  )
$$;
revoke all on function public.social_can_view_avatar(uuid) from public,anon;
grant execute on function public.social_can_view_avatar(uuid) to authenticated;
drop policy if exists "profile avatars read shared social" on storage.objects;
create policy "profile avatars read shared social" on storage.objects for select to authenticated
  using (bucket_id='profile-avatars' and public.social_can_view_avatar(((storage.foldername(name))[1])::uuid));

create or replace function public.social_nearby(p_lat double precision, p_lon double precision, p_radius_km double precision)
returns table(user_id uuid, display_name text, about text, avatar_path text, distance_km double precision, activity_count integer, distance_total_km double precision)
language sql stable security definer set search_path = '' as $$
  with candidates as (
    select sp.user_id,
      case when sp.share_name then nullif(sp.display_name, '') else null end as display_name,
      case when sp.share_about then nullif(sp.about, '') else null end as about,
      case when sp.share_avatar then sp.user_id::text || '/avatar.jpg' else null end as avatar_path,
      (6371 * 2 * asin(sqrt(least(1.0,
        power(sin(radians(sp.coarse_lat-p_lat)/2),2) + cos(radians(p_lat))*cos(radians(sp.coarse_lat))*power(sin(radians(sp.coarse_lon-p_lon)/2),2)
      )))) as distance_km,
      case when sp.share_stats and sp.activities_public then coalesce(st.cnt,0)::integer else null end as activity_count,
      case when sp.share_stats and sp.activities_public then coalesce(st.km,0)::double precision else null end as distance_total_km
    from public.social_profiles sp
    left join lateral (
      select count(*) cnt, sum(case when s.data->'track'->>'dist' ~ '^[0-9]+([.][0-9]+)?$' then (s.data->'track'->>'dist')::numeric else 0 end)/1000 km
      from public.sites s where s.user_id=sp.user_id and not s.deleted and s.data->>'visibility'='public'
    ) st on true
    where auth.uid() is not null and sp.user_id<>auth.uid() and sp.profile_public and sp.discoverable and sp.coarse_lat is not null
  )
  select c.user_id,c.display_name,c.about,c.avatar_path,round(c.distance_km::numeric,1)::double precision,c.activity_count,c.distance_total_km
  from candidates c where p_lat between -90 and 90 and p_lon between -180 and 180
    and (p_radius_km<=0 or c.distance_km<=p_radius_km)
  order by c.distance_km limit 100
$$;
revoke all on function public.social_nearby(double precision,double precision,double precision) from public, anon;
grant execute on function public.social_nearby(double precision,double precision,double precision) to authenticated;

create or replace function public.social_public_activities(p_user_id uuid)
returns table(id text, category text, title text, visit_date date, distance_km double precision, elevation_gain_m double precision)
language sql stable security definer set search_path = '' as $$
  select s.id, s.data->>'type', s.data->>'name', case when s.data->>'date' ~ '^\d{4}-\d{2}-\d{2}$' then (s.data->>'date')::date else null end,
    case when s.data->'track'->>'dist' ~ '^[0-9]+([.][0-9]+)?$' then (s.data->'track'->>'dist')::double precision/1000 else 0 end,
    case when s.data->'track'->>'gain' ~ '^[0-9]+([.][0-9]+)?$' then (s.data->'track'->>'gain')::double precision else 0 end
  from public.sites s join public.social_profiles sp on sp.user_id=s.user_id
  where auth.uid() is not null and s.user_id=p_user_id and sp.profile_public and sp.activities_public
    and not s.deleted and s.data->>'visibility'='public'
  order by s.data->>'date' desc nulls last limit 100
$$;
revoke all on function public.social_public_activities(uuid) from public, anon;
grant execute on function public.social_public_activities(uuid) to authenticated;

-- 10) Grupos, actividades, avisos y archivos ----------------------------------
create table if not exists public.social_groups (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  name text not null check (char_length(name) between 2 and 80),
  description text not null default '' check (char_length(description)<=500),
  invite_code text not null unique default upper(substr(replace(gen_random_uuid()::text,'-',''),1,10)),
  created_at timestamptz not null default now()
);
create table if not exists public.social_group_members (
  group_id uuid not null references public.social_groups(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null default 'member' check (role in ('owner','member')),
  joined_at timestamptz not null default now(), primary key(group_id,user_id)
);
create index if not exists social_group_members_user_idx on public.social_group_members(user_id,group_id);
create table if not exists public.social_group_posts (
  id bigint generated always as identity primary key,
  group_id uuid not null references public.social_groups(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  kind text not null default 'notice' check (kind in ('notice','event')),
  title text not null check (char_length(title) between 1 and 120),
  body text not null default '' check (char_length(body)<=3000),
  event_at timestamptz,
  attachments jsonb not null default '[]'::jsonb check (jsonb_typeof(attachments)='array'),
  created_at timestamptz not null default now()
);
create index if not exists social_group_posts_feed_idx on public.social_group_posts(group_id,created_at desc);
create table if not exists public.social_group_notifications (
  id bigint generated always as identity primary key,
  group_id uuid not null references public.social_groups(id) on delete cascade,
  post_id bigint not null references public.social_group_posts(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(), read_at timestamptz,
  unique(post_id,user_id)
);

create or replace function public.social_is_group_member(p_group_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select auth.uid() is not null and exists(select 1 from public.social_group_members m where m.group_id=p_group_id and m.user_id=auth.uid())
$$;
revoke all on function public.social_is_group_member(uuid) from public, anon;
grant execute on function public.social_is_group_member(uuid) to authenticated;

alter table public.social_groups enable row level security;
alter table public.social_group_members enable row level security;
alter table public.social_group_posts enable row level security;
alter table public.social_group_notifications enable row level security;
drop policy if exists "members read groups" on public.social_groups;
create policy "members read groups" on public.social_groups for select to authenticated using (public.social_is_group_member(id));
drop policy if exists "members read membership" on public.social_group_members;
create policy "members read membership" on public.social_group_members for select to authenticated using (public.social_is_group_member(group_id));
drop policy if exists "members read posts" on public.social_group_posts;
create policy "members read posts" on public.social_group_posts for select to authenticated using (public.social_is_group_member(group_id));
drop policy if exists "members create posts" on public.social_group_posts;
create policy "members create posts" on public.social_group_posts for insert to authenticated with check (user_id=(select auth.uid()) and public.social_is_group_member(group_id));
drop policy if exists "own notifications read" on public.social_group_notifications;
create policy "own notifications read" on public.social_group_notifications for select to authenticated using (user_id=(select auth.uid()));
drop policy if exists "own notifications update" on public.social_group_notifications;
create policy "own notifications update" on public.social_group_notifications for update to authenticated using (user_id=(select auth.uid())) with check (user_id=(select auth.uid()));
revoke all on public.social_groups,public.social_group_members,public.social_group_posts,public.social_group_notifications from anon;
grant select on public.social_groups,public.social_group_members,public.social_group_posts,public.social_group_notifications to authenticated;
grant update on public.social_group_notifications to authenticated;

create or replace function public.social_create_group(p_name text,p_description text default '')
returns uuid language plpgsql security definer set search_path = '' as $$
declare g public.social_groups;
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  insert into public.social_groups(owner_id,name,description) values(auth.uid(),left(trim(p_name),80),left(coalesce(p_description,''),500)) returning * into g;
  insert into public.social_group_members(group_id,user_id,role) values(g.id,auth.uid(),'owner');
  return g.id;
end $$;
revoke all on function public.social_create_group(text,text) from public,anon;
grant execute on function public.social_create_group(text,text) to authenticated;

create or replace function public.social_join_group(p_invite_code text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare gid uuid;
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  select id into gid from public.social_groups where invite_code=upper(trim(p_invite_code));
  if gid is null then raise exception 'invalid_invite_code'; end if;
  insert into public.social_group_members(group_id,user_id) values(gid,auth.uid()) on conflict do nothing;
  return gid;
end $$;
revoke all on function public.social_join_group(text) from public,anon;
grant execute on function public.social_join_group(text) to authenticated;

create or replace function public.social_notify_group_post()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into public.social_group_notifications(group_id,post_id,user_id)
  select new.group_id,new.id,m.user_id from public.social_group_members m
  where m.group_id=new.group_id and m.user_id<>new.user_id on conflict do nothing;
  return new;
end $$;
drop trigger if exists social_group_post_notify on public.social_group_posts;
create trigger social_group_post_notify after insert on public.social_group_posts for each row execute function public.social_notify_group_post();
revoke all on function public.social_notify_group_post() from public,anon,authenticated;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('social-files','social-files',false,10485760,array['image/jpeg','image/png','image/webp','application/gpx+xml','application/octet-stream','application/xml','application/vnd.garmin.tcx+xml','text/xml'])
on conflict(id) do update set public=false,file_size_limit=excluded.file_size_limit,allowed_mime_types=excluded.allowed_mime_types;
drop policy if exists "group members read files" on storage.objects;
drop policy if exists "group members upload files" on storage.objects;
create policy "group members read files" on storage.objects for select to authenticated
  using(bucket_id='social-files' and public.social_is_group_member(((storage.foldername(name))[1])::uuid));
create policy "group members upload files" on storage.objects for insert to authenticated
  with check(bucket_id='social-files' and (storage.foldername(name))[2]=auth.uid()::text and public.social_is_group_member(((storage.foldername(name))[1])::uuid));

do $$ begin alter publication supabase_realtime add table public.social_group_posts; exception when duplicate_object then null; end $$;
do $$ begin alter publication supabase_realtime add table public.social_group_notifications; exception when duplicate_object then null; end $$;

