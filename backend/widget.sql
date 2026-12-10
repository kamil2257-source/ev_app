-- ELEKTROVOLT 1.2.1. Read-only widget pairing, independent of App Groups.
-- The owner opts in using an authenticated request. Only a SHA-256 digest is
-- stored; the widget credential cannot edit records, read notes or fetch photos.
create schema if not exists ev_private;
revoke all on schema ev_private from public;
grant usage on schema ev_private to anon, authenticated;

create table ev_private.widget_access (
  user_id uuid primary key references auth.users(id) on delete cascade,
  token_hash bytea not null unique,
  expires_at timestamptz not null default (now() + interval '365 days')
);
alter table ev_private.widget_access enable row level security;
revoke all on ev_private.widget_access from public, anon, authenticated;
grant select, insert, update, delete on ev_private.widget_access to authenticated;
create policy widget_owner on ev_private.widget_access to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

create function public.ev_widget_pair(p_token text)
returns void language plpgsql security invoker set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'Authentication required' using errcode = '28000'; end if;
  if p_token is null or p_token !~ '^[A-Za-z0-9_-]{32}$' then raise exception 'Invalid widget code'; end if;
  insert into ev_private.widget_access(user_id,token_hash,expires_at)
    values (auth.uid(),pg_catalog.sha256(pg_catalog.convert_to(p_token,'UTF8')),now()+interval '365 days')
    on conflict(user_id) do update set token_hash=excluded.token_hash,expires_at=excluded.expires_at;
end $$;
revoke all on function public.ev_widget_pair(text) from public, anon;
grant execute on function public.ev_widget_pair(text) to authenticated;

create function public.ev_widget_revoke()
returns void language sql security invoker set search_path = '' as $$
  delete from ev_private.widget_access where user_id = auth.uid();
$$;
revoke all on function public.ev_widget_revoke() from public, anon;
grant execute on function public.ev_widget_revoke() to authenticated;

-- Capability authentication is deliberately used here instead of a user JWT.
-- Keep the definer in a schema that is not exposed by PostgREST; the public
-- wrapper below runs as invoker. Every read is scoped to the credential owner.
create function ev_private.widget_snapshot(p_token text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_owner uuid; v_items jsonb;
begin
  if p_token is null or p_token !~ '^[A-Za-z0-9_-]{32}$' then
    raise exception 'Widget code invalid or revoked' using errcode = '28000';
  end if;
  select user_id into v_owner from ev_private.widget_access
    where token_hash=pg_catalog.sha256(pg_catalog.convert_to(p_token,'UTF8')) and expires_at>now();
  if v_owner is null then raise exception 'Widget code invalid or revoked' using errcode = '28000'; end if;
  with numbered as (
    select id,payload,
      row_number() over(partition by payload->>'workspace' order by
        case when jsonb_typeof(payload->'created')='number' then (payload->>'created')::numeric else 0 end,
        upper(id::text)) as ordinal,
      case when payload->'hasDate'='true'::jsonb and jsonb_typeof(payload->'date')='number' then (payload->>'date')::double precision
        when payload->'reminderEnabled'='true'::jsonb and jsonb_typeof(payload->'reminderDate')='number' then (payload->>'reminderDate')::double precision end as due
    from public.ev_sync_records
    where user_id=v_owner and not deleted and coalesce(payload->'ev'->>'entity','') not like 'passwordVault%' and payload->>'kind'='Zadanie' and payload->>'workspace' in ('Dom','Praca')
  ), active as (
    select *,row_number() over(partition by payload->>'workspace' order by due nulls last,payload->>'title',id) as visible
    from numbered where coalesce(payload->'done','false'::jsonb)='false'::jsonb
  )
  select coalesce(jsonb_agg(jsonb_build_object('id',id,'title',left(payload->>'title',500),
    'workspace',payload->>'workspace','kind','Zadanie','date',due,'number',ordinal,
    'iconID',payload->>'iconID','industry',payload->>'industry')
    order by due nulls last,payload->>'title',id),'[]'::jsonb) into v_items from active where visible<=32;
  return jsonb_build_object('updated',extract(epoch from now())-978307200,'items',v_items);
end $$;
revoke all on function ev_private.widget_snapshot(text) from public;
grant execute on function ev_private.widget_snapshot(text) to anon, authenticated;

create function public.ev_widget_snapshot(p_token text)
returns jsonb language sql security invoker set search_path = '' as $$
  select ev_private.widget_snapshot(p_token);
$$;
revoke all on function public.ev_widget_snapshot(text) from public;
grant execute on function public.ev_widget_snapshot(text) to anon, authenticated;
