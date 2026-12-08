-- easypanel.tr Filo Merkezi
-- Supabase Dashboard > SQL Editor > New query alanında tüm dosyayı çalıştır.
-- Public anon rolü nick + oyun ID'si okuyabilir ve kayıt ekleyebilir.
-- Telefonu içeren tam satırları sadece mevcut is_admin() yöneticileri okuyabilir.

create table if not exists public.fleet_members (
  id uuid primary key default gen_random_uuid(),
  nickname text not null check (char_length(btrim(nickname)) between 1 and 32),
  game_id text not null check (char_length(btrim(game_id)) between 1 and 40),
  phone text not null check (char_length(btrim(phone)) between 1 and 24),
  created_at timestamptz not null default now()
);

alter table public.fleet_members enable row level security;

revoke all on table public.fleet_members from anon, authenticated;
grant insert (nickname, game_id, phone) on table public.fleet_members to anon, authenticated;
grant select (nickname, game_id) on table public.fleet_members to anon;
grant select, delete on table public.fleet_members to authenticated;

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
