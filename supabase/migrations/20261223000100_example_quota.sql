-- Dedicated Supabase project only. No cards, generated text or passwords.
begin;
create schema if not exists yandeck_private;
revoke all on schema yandeck_private from public, anon, authenticated;

create table if not exists yandeck_private.usage (
    day date not null,
    account uuid not null references auth.users(id) on delete cascade,
    attempts int not null check (attempts between 1 and 10),
    primary key (day, account)
);
alter table yandeck_private.usage enable row level security;

create or replace function public.reserve_example(account_id uuid)
returns boolean language plpgsql security definer set search_path = '' as $$
declare
    today date := (now() at time zone 'Asia/Taipei')::date;
begin
    -- Serialize both limits in one transaction, including simultaneous submissions.
    perform pg_advisory_xact_lock(938571, 1);
    delete from yandeck_private.usage where day < today;
    if (select coalesce(sum(attempts), 0) from yandeck_private.usage where day = today) >= 50 then
        return false;
    end if;
    insert into yandeck_private.usage as u values (today, account_id, 1)
    on conflict (day, account) do update set attempts = u.attempts + 1 where u.attempts < 10;
    return found;
end;
$$;
revoke execute on function public.reserve_example(uuid) from public, anon, authenticated;
grant execute on function public.reserve_example(uuid) to service_role;
commit;
