-- easypanel.tr [1-C] Filo Şikayet & Öneri Kutusu + Bağımsız Filo Yönetici Girişi
-- Supabase Dashboard > SQL Editor > New query alanında tüm dosyayı çalıştır.
-- 1) Herkes (anon) şikayet veya öneri gönderebilir (nick ile veya anonim).
-- 2) Dışarıdan (anon) kimse gönderilen şikayet/önerileri okuyamaz.
-- 3) easypanel.tr/yonetim/ yöneticileri (is_admin()) doğrudan okuyup yönetebilir.
-- 4) easypanel.tr/filo/ içindeki Filo Yönetim Paneli, aşağıdaki ayrı kullanıcı adı + şifre ile (bcrypt) güvenli RPC üzerinden giriş yapar.

create extension if not exists pgcrypto with schema extensions;

-- 1. Şikayet & Öneri tablosu
create table if not exists public.fleet_feedback (
  id uuid primary key default gen_random_uuid(),
  category text not null check (category in ('sikayet', 'oneri')),
  is_anonymous boolean not null default false,
  sender_nick text,
  subject text not null check (char_length(btrim(subject)) between 2 and 120),
  message text not null check (char_length(btrim(message)) between 5 and 2000),
  status text not null default 'yeni' check (status in ('yeni', 'incelendi', 'cozuldu')),
  admin_note text,
  created_at timestamptz not null default now(),
  constraint fleet_feedback_sender_check
    check (is_anonymous = true or char_length(btrim(coalesce(sender_nick, ''))) between 1 and 40)
);

create index if not exists fleet_feedback_created_idx
  on public.fleet_feedback (created_at desc);

alter table public.fleet_feedback enable row level security;

revoke all on table public.fleet_feedback from public, anon, authenticated;
grant usage on schema public to anon, authenticated;
grant insert (category, is_anonymous, sender_nick, subject, message)
  on table public.fleet_feedback to anon, authenticated;
grant select, delete on table public.fleet_feedback to authenticated;
grant update (status, admin_note) on table public.fleet_feedback to authenticated;

drop policy if exists fleet_feedback_public_insert on public.fleet_feedback;
create policy fleet_feedback_public_insert
  on public.fleet_feedback for insert to anon, authenticated
  with check (true);

drop policy if exists fleet_feedback_admin_read on public.fleet_feedback;
create policy fleet_feedback_admin_read
  on public.fleet_feedback for select to authenticated
  using (public.is_admin());

drop policy if exists fleet_feedback_admin_update on public.fleet_feedback;
create policy fleet_feedback_admin_update
  on public.fleet_feedback for update to authenticated
  using (public.is_admin())
  with check (public.is_admin());

drop policy if exists fleet_feedback_admin_delete on public.fleet_feedback;
create policy fleet_feedback_admin_delete
  on public.fleet_feedback for delete to authenticated
  using (public.is_admin());

-- 2. Bağımsız Filo Yönetici Hesapları (sadece şikayet/öneri kutusu için, şifreler bcrypt hash'li)
create table if not exists public.fleet_feedback_admins (
  username text primary key check (char_length(btrim(username)) between 2 and 40),
  password_hash text not null,
  display_name text not null default 'Filo Yönetimi',
  active boolean not null default true,
  created_at timestamptz not null default now()
);

alter table public.fleet_feedback_admins enable row level security;
revoke all on table public.fleet_feedback_admins from public, anon, authenticated;

-- 3. Yardımcı kimlik doğrulama fonksiyonu (dışarıdan çağrılmaz)
create or replace function public.fb_verify_admin(p_user text, p_pass text)
returns text
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_name text;
begin
  if coalesce(btrim(p_user), '') = '' or coalesce(p_pass, '') = '' then
    raise exception 'INVALID_CREDENTIALS';
  end if;

  select display_name into v_name
  from public.fleet_feedback_admins
  where lower(username) = lower(btrim(p_user))
    and active = true
    and password_hash = crypt(p_pass, password_hash)
  limit 1;

  if v_name is null then
    raise exception 'INVALID_CREDENTIALS';
  end if;

  return v_name;
end;
$$;

revoke all on function public.fb_verify_admin(text, text) from public, anon, authenticated;

-- 4. Filo Yönetici Giriş RPC
create or replace function public.fb_login(p_user text, p_pass text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_name text;
begin
  v_name := public.fb_verify_admin(p_user, p_pass);
  return jsonb_build_object(
    'ok', true,
    'username', lower(btrim(p_user)),
    'display_name', v_name
  );
end;
$$;

-- 5. Şikayet & Öneri Listeleme RPC
create or replace function public.fb_list_feedback(p_user text, p_pass text)
returns setof public.fleet_feedback
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  perform public.fb_verify_admin(p_user, p_pass);
  return query
    select *
    from public.fleet_feedback
    order by created_at desc;
end;
$$;

-- 6. Durum & Yönetici Notu Güncelleme RPC
create or replace function public.fb_update_feedback(
  p_user text,
  p_pass text,
  p_id uuid,
  p_status text,
  p_note text default null
)
returns boolean
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  perform public.fb_verify_admin(p_user, p_pass);
  if p_status not in ('yeni', 'incelendi', 'cozuldu') then
    raise exception 'INVALID_STATUS';
  end if;

  update public.fleet_feedback
  set status = p_status,
      admin_note = case when p_note is null then admin_note else nullif(btrim(p_note), '') end
  where id = p_id;

  return found;
end;
$$;

-- 7. Kayıt Silme RPC
create or replace function public.fb_delete_feedback(p_user text, p_pass text, p_id uuid)
returns boolean
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  perform public.fb_verify_admin(p_user, p_pass);
  delete from public.fleet_feedback where id = p_id;
  return found;
end;
$$;

-- 8. Kolay Yetkili Ekleme / Şifre Güncelleme Fonksiyonu (sadece SQL Editor veya is_admin())
create or replace function public.fb_set_admin(
  p_username text,
  p_password text,
  p_display_name text default 'Filo Yönetimi'
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  if current_user in ('anon', 'authenticated') and not public.is_admin() then
    raise exception 'FORBIDDEN';
  end if;

  insert into public.fleet_feedback_admins (username, password_hash, display_name, active)
  values (
    lower(btrim(p_username)),
    crypt(p_password, gen_salt('bf')),
    coalesce(nullif(btrim(p_display_name), ''), 'Filo Yönetimi'),
    true
  )
  on conflict (username) do update
    set password_hash = excluded.password_hash,
        display_name  = excluded.display_name,
        active        = true;
end;
$$;

revoke all on function public.fb_login(text, text) from public;
revoke all on function public.fb_list_feedback(text, text) from public;
revoke all on function public.fb_update_feedback(text, text, uuid, text, text) from public;
revoke all on function public.fb_delete_feedback(text, text, uuid) from public;
revoke all on function public.fb_set_admin(text, text, text) from public, anon;

grant execute on function public.fb_login(text, text) to anon, authenticated;
grant execute on function public.fb_list_feedback(text, text) to anon, authenticated;
grant execute on function public.fb_update_feedback(text, text, uuid, text, text) to anon, authenticated;
grant execute on function public.fb_delete_feedback(text, text, uuid) to anon, authenticated;
grant execute on function public.fb_set_admin(text, text, text) to authenticated;

-- İLK YÖNETİCİ HESABI (ŞİFREYİ ÇALIŞTIRMADAN ÖNCE KENDİ İSTEDİĞİN ŞİFREYLE DEĞİŞTİR!)
-- Yeni yetkili eklemek veya şifre değiştirmek için aynı satırı yeni bilgilerle tekrar çalıştırman yeterli:
select public.fb_set_admin('1c-yonetim', 'DEGISTIR_GUCLU_SIFRE_2026', '[1-C] Filo Yönetimi');

notify pgrst, 'reload schema';
