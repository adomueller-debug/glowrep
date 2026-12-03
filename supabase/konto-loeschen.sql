-- Glowrep: Konto löschen (Pflicht für den App Store).
-- Einmal im Supabase SQL Editor ausführen, kann gefahrlos wiederholt werden.
-- Die angemeldete Person löscht damit ihr eigenes Konto. Alle Daten hängen per "on delete cascade" am Konto
-- (gymbuch_docs mit Trainings, Zielen, Gewichten und Kalender-Link, glowrep_members) und verschwinden mit.
create or replace function public.glowrep_delete_account() returns boolean
language plpgsql security definer set search_path = public, auth as $$
declare u uuid := auth.uid();
begin
  if u is null then return false; end if;
  delete from public.gymbuch_docs where user_id = u;
  delete from auth.users where id = u;
  return true;
end $$;
revoke all on function public.glowrep_delete_account() from public, anon;
grant execute on function public.glowrep_delete_account() to authenticated;
