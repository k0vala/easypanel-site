-- easypanel.tr Filo Merkezi
-- Supabase Dashboard > SQL Editor > New query alanında tüm dosyayı çalıştır.
-- Public anon rolü nick + oyun ID'si okuyabilir ve kayıt ekleyebilir.
-- Telefonu içeren tam satırları sadece mevcut is_admin() yöneticileri okuyabilir.

create table if not exists public.fleet_members (
  id uuid primary key default gen_random_uuid(),
  nickname text not null check (char_length(btrim(nickname)) between 1 and 32),
  game_id text not null check (char_length(btrim(game_id)) between 1 and 40),
  phone text not null check (char_length(btrim(phone)) between 1 and 24),
  whatsapp_member boolean,
  fleet_member boolean,
  ship_level smallint check (ship_level between 1 and 12),
  created_at timestamptz not null default now()
);

alter table public.fleet_members
  add column if not exists whatsapp_member boolean;

alter table public.fleet_members
  add column if not exists fleet_member boolean;

alter table public.fleet_members
  add column if not exists ship_level smallint;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'fleet_members_ship_level_range'
      and conrelid = 'public.fleet_members'::regclass
  ) then
    alter table public.fleet_members
      add constraint fleet_members_ship_level_range
      check (ship_level is null or ship_level between 1 and 12);
  end if;

  if not exists (
    select 1 from pg_constraint
    where conname = 'fleet_members_whatsapp_required'
      and conrelid = 'public.fleet_members'::regclass
  ) then
    alter table public.fleet_members
      add constraint fleet_members_whatsapp_required
      check (whatsapp_member is not null) not valid;
  end if;

  if not exists (
    select 1 from pg_constraint
    where conname = 'fleet_members_fleet_required'
      and conrelid = 'public.fleet_members'::regclass
  ) then
    alter table public.fleet_members
      add constraint fleet_members_fleet_required
      check (fleet_member is not null) not valid;
  end if;
end $$;

-- Daha önce ikinci gemi alanı için eklenmiş zorunluluğu kaldır; bu alan kullanılmıyor.
alter table public.fleet_members
  drop constraint if exists fleet_members_second_ship_required;

-- Numara uluslararası biçimde saklanır (+ ülke kodu + ulusal numara).
alter table public.fleet_members
  drop constraint if exists fleet_members_phone_tr_mobile;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'fleet_members_phone_e164'
      and conrelid = 'public.fleet_members'::regclass
  ) then
    alter table public.fleet_members
      add constraint fleet_members_phone_e164
      check (phone ~ '^[+][1-9][0-9]{6,14}$') not valid;
  end if;
end $$;

-- Aynı nick veya oyuncu ID tekrar kaydedilemesin; aynı telefon numarası birden fazla gemide kullanılabilir.
create unique index if not exists fleet_members_nickname_unique_idx
  on public.fleet_members (lower(btrim(nickname)));

create unique index if not exists fleet_members_game_id_unique_idx
  on public.fleet_members (lower(btrim(game_id)));

alter table public.fleet_members enable row level security;

revoke all on table public.fleet_members from anon, authenticated;
grant insert (nickname, game_id, phone, whatsapp_member, fleet_member, ship_level) on table public.fleet_members to anon, authenticated;
grant select (nickname, game_id, created_at) on table public.fleet_members to anon;
grant select, delete on table public.fleet_members to authenticated;
grant update (whatsapp_member, fleet_member, ship_level) on table public.fleet_members to authenticated;

drop policy if exists fleet_members_public_insert on public.fleet_members;
create policy fleet_members_public_insert
  on public.fleet_members for insert to anon, authenticated
  with check (true);

drop policy if exists fleet_members_public_list on public.fleet_members;
create policy fleet_members_public_list
  on public.fleet_members for select to anon
  using (true);

drop policy if exists fleet_members_admin_read on public.fleet_members;
create policy fleet_members_admin_read
  on public.fleet_members for select to authenticated
  using (public.is_admin());

drop policy if exists fleet_members_admin_delete on public.fleet_members;
create policy fleet_members_admin_delete
  on public.fleet_members for delete to authenticated
  using (public.is_admin());

drop policy if exists fleet_members_admin_update on public.fleet_members;
create policy fleet_members_admin_update
  on public.fleet_members for update to authenticated
  using (public.is_admin())
  with check (public.is_admin());

notify pgrst, 'reload schema';
