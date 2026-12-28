-- Еднократни билети за системни известия (проверката от GitHub).
-- GitHub пише в базата хеша на случаен билет за 5 минути, а функцията
-- notify го приема веднъж и го изтрива. Така не е нужен служебният ключ.
create table if not exists public.system_tickets (
  hash text primary key,
  expires_at timestamptz not null
);
alter table public.system_tickets enable row level security;
revoke all on public.system_tickets from anon, authenticated;
