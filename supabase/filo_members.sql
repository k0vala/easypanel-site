-- easypanel.tr Filo Merkezi
-- Supabase Dashboard > SQL Editor > New query alanında tüm dosyayı çalıştır.
-- Public anon rolü nick + oyun ID'si okuyabilir ve kayıt ekleyebilir.
-- Telefonu içeren tam satırları sadece mevcut is_admin() yöneticileri okuyabilir.

create table if not exists public.fleet_members (
  id uuid primary key default gen_random_uuid(),
  nickname text not null check (char_length(btrim(nickname)) between 1 and 32),
  game_id text not null check (char_length(btrim(game_id)) between 1 and 40),
  second_ship text,
  phone text not null check (char_length(btrim(phone)) between 1 and 24),
  created_at timestamptz not null default now()
);

-- Tablo daha önce oluşturulduysa yeni özel alanı ekle.
alter table public.fleet_members
  add column if not exists second_ship text;

-- Yeni kayıtların ikinci gemi adını da içermesini zorunlu tut; eski kayıtlar kalır.
do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'fleet_members_second_ship_required'
      and conrelid = 'public.fleet_members'::regclass
  ) then
    alter table public.fleet_members
      add constraint fleet_members_second_ship_required
      check (second_ship is not null and char_length(btrim(second_ship)) between 1 and 40) not valid;
  end if;
end $$;

-- Türkiye cep telefonu: 05 ile başlayan, boşluksuz tam 11 rakam.
-- NOT VALID eski kayıtları engellemez; yeni kayıtlar bu kurala uymalıdır.
do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'fleet_members_phone_tr_mobile'
      and conrelid = 'public.fleet_members'::regclass
  ) then
    alter table public.fleet_members
      add constraint fleet_members_phone_tr_mobile
      check (phone ~ '^05[0-9]{9}$') not valid;
  end if;
end $$;

alter table public.fleet_members enable row level security;

revoke all on table public.fleet_members from anon, authenticated;
grant insert (nickname, game_id, second_ship, phone) on table public.fleet_members to anon, authenticated;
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

notify pgrst, 'reload schema';
