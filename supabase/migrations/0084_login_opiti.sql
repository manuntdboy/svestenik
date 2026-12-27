-- Ограничение на грешните пароли при вход с потребителско име (през функцията login):
-- 5 грешни опита за едно име в рамките на 15 минути → изчакване до изтичането им.
-- Пише и чете само сървърната функция (service role); за приложението таблицата е затворена.
create table public.login_attempts (
  username text not null,
  at       timestamptz not null default now()
);
create index login_attempts_user_at on public.login_attempts (username, at desc);
alter table public.login_attempts enable row level security;
revoke all on public.login_attempts from public, anon, authenticated;
