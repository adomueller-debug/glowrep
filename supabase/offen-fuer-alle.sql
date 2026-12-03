-- Glowrep ohne Einladungscode (App-Store-Start).
-- Einmal im Supabase SQL Editor ausführen, kann gefahrlos wiederholt werden.
-- Jedes neue Konto wird automatisch freigeschaltet. Die Größenlimits aus sicherheit.sql bleiben.
create or replace function public.glowrep_auto_member() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.glowrep_members(user_id) values (new.id) on conflict do nothing;
  return new;
end $$;
revoke all on function public.glowrep_auto_member() from public, anon, authenticated;
drop trigger if exists glowrep_auto_member on auth.users;
create trigger glowrep_auto_member after insert on auth.users for each row execute function public.glowrep_auto_member();

-- alle Konten, die schon angelegt sind, aber noch keinen Code eingegeben haben
insert into public.glowrep_members(user_id) select id from auth.users on conflict do nothing;
