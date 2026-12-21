-- celado: Sicherheit prüfen + Serverzeit für die Synchronisation (Code-Review 2026-12-21).
-- Einmal im Supabase SQL Editor ausführen, kann gefahrlos wiederholt werden. Ändert keine vorhandenen Regeln.

-- 1) updated_at setzt ab jetzt der Server (nicht mehr die Uhr des Geräts).
--    Vorher: ging die Uhr eines Geräts nach, kamen seine Änderungen auf anderen Geräten nie an.
create or replace function public.celado_touch_updated_at() returns trigger
language plpgsql as $$
begin
  new.updated_at := now();
  return new;
end $$;
drop trigger if exists celado_touch_updated_at on public.gymbuch_docs;
create trigger celado_touch_updated_at before insert or update on public.gymbuch_docs
  for each row execute function public.celado_touch_updated_at();

-- 2) Zeilenschutz (RLS) einschalten, falls er aus ist. Bereits eingeschaltet: ändert nichts.
--    glowrep_members bewusst nicht anfassen: bestehende Regeln von gymbuch_docs können darauf verweisen.
alter table public.gymbuch_docs enable row level security;

-- 3) Nur wenn es für gymbuch_docs noch GAR KEINE Regel gibt: jede Person sieht und ändert nur ihre eigenen Zeilen.
--    Gibt es schon Regeln (z. B. aus sicherheit.sql mit Größenlimits), bleiben sie unverändert.
do $$
begin
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'gymbuch_docs') then
    create policy celado_own_select on public.gymbuch_docs for select to authenticated using (user_id = auth.uid());
    create policy celado_own_insert on public.gymbuch_docs for insert to authenticated with check (user_id = auth.uid());
    create policy celado_own_update on public.gymbuch_docs for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
    create policy celado_own_delete on public.gymbuch_docs for delete to authenticated using (user_id = auth.uid());
  end if;
end $$;

-- 4) Ergebnis anzeigen (eine Tabelle, weil der SQL Editor nur das letzte Ergebnis zeigt):
--    je Tabelle: RLS an? und jede Regel mit Bedingung. Bitte Screenshot davon an Claude schicken.
select c.relname as tabelle, c.relrowsecurity as rls_an,
       p.policyname as regel, p.cmd as aktion, p.qual as bedingung, p.with_check as pruefung
from pg_class c
join pg_namespace n on n.oid = c.relnamespace
left join pg_policies p on p.schemaname = n.nspname and p.tablename = c.relname
where n.nspname = 'public' and c.relname in ('gymbuch_docs', 'glowrep_members')
order by c.relname, p.policyname;
