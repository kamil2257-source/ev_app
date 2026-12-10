create table public.ev_sync_heads (
  user_id uuid primary key references auth.users(id) on delete cascade,
  revision bigint not null default 0 check (revision >= 0)
);
create table public.ev_sync_records (
  user_id uuid not null references auth.users(id) on delete cascade,
  id uuid not null,
  revision bigint not null check (revision > 0),
  payload jsonb,
  deleted boolean not null default false,
  mutation_id uuid not null,
  primary key (user_id,id),
  check ((deleted and payload is null) or (not deleted and jsonb_typeof(payload)='object'))
);
create index ev_sync_records_revision on public.ev_sync_records(user_id,revision);
alter table public.ev_sync_heads enable row level security;
alter table public.ev_sync_records enable row level security;
revoke all on public.ev_sync_heads,public.ev_sync_records from anon,authenticated;
grant select,insert,update on public.ev_sync_heads,public.ev_sync_records to authenticated;
create policy ev_heads_select on public.ev_sync_heads for select to authenticated using ((select auth.uid())=user_id);
create policy ev_heads_insert on public.ev_sync_heads for insert to authenticated with check ((select auth.uid())=user_id);
create policy ev_heads_update on public.ev_sync_heads for update to authenticated using ((select auth.uid())=user_id) with check ((select auth.uid())=user_id);
create policy ev_records_select on public.ev_sync_records for select to authenticated using ((select auth.uid())=user_id);
create policy ev_records_insert on public.ev_sync_records for insert to authenticated with check ((select auth.uid())=user_id);
create policy ev_records_update on public.ev_sync_records for update to authenticated using ((select auth.uid())=user_id) with check ((select auth.uid())=user_id);
create function public.ev_sync_exchange(p_cursor bigint default 0,p_changes jsonb default '[]'::jsonb)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare
  v_user uuid:=auth.uid();
  v_head bigint;
  v_change jsonb;
  v_id uuid;
  v_base bigint;
  v_mutation uuid;
  v_deleted boolean;
  v_payload jsonb;
  v_current public.ev_sync_records%rowtype;
  v_conflicts jsonb:='[]';
  v_rows jsonb;
  v_cursor bigint;
begin
  if v_user is null then raise exception 'Authentication required' using errcode='28000'; end if;
  if p_cursor<0 or jsonb_typeof(p_changes)<>'array' or jsonb_array_length(p_changes)>100 then raise exception 'Invalid synchronization request'; end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_user::text,0));
  insert into public.ev_sync_heads(user_id) values(v_user) on conflict do nothing;
  select revision into v_head from public.ev_sync_heads where user_id=v_user for update;
  for v_change in select value from jsonb_array_elements(p_changes) loop
    v_id:=(v_change->>'id')::uuid;
    v_base:=(v_change->>'base')::bigint;
    v_mutation:=(v_change->>'mutation_id')::uuid;
    v_deleted:=coalesce((v_change->>'deleted')::boolean,false);
    v_payload:=case when v_deleted then null else v_change->'payload' end;
    if v_id is null or v_base is null or v_base<0 or v_mutation is null then raise exception 'Invalid change'; end if;
    if not v_deleted and (jsonb_typeof(v_payload) is distinct from 'object' or (v_payload->>'id')::uuid is distinct from v_id) then raise exception 'Invalid record'; end if;
    select * into v_current from public.ev_sync_records where user_id=v_user and id=v_id;
    if found and v_current.mutation_id=v_mutation then continue; end if;
    if coalesce(v_current.revision,0)<>v_base then
      v_conflicts:=v_conflicts||jsonb_build_array(jsonb_build_object('id',v_id,'revision',coalesce(v_current.revision,0),'payload',v_current.payload,'deleted',coalesce(v_current.deleted,true),'mutation_id',v_current.mutation_id));
      continue;
    end if;
    v_head:=v_head+1;
    insert into public.ev_sync_records(user_id,id,revision,payload,deleted,mutation_id)
      values(v_user,v_id,v_head,v_payload,v_deleted,v_mutation)
      on conflict(user_id,id) do update set revision=excluded.revision,payload=excluded.payload,deleted=excluded.deleted,mutation_id=excluded.mutation_id;
  end loop;
  update public.ev_sync_heads set revision=v_head where user_id=v_user;
  select coalesce(jsonb_agg(to_jsonb(r) order by r.revision),'[]') into v_rows from
    (select id,revision,payload,deleted,mutation_id from public.ev_sync_records where user_id=v_user and revision>p_cursor order by revision limit 1000) r;
  select case when jsonb_array_length(v_rows)=1000 then max((value->>'revision')::bigint) else v_head end
    into v_cursor from jsonb_array_elements(v_rows);
  return jsonb_build_object('cursor',coalesce(v_cursor,v_head),'rows',v_rows,'conflicts',v_conflicts);
end $$;
revoke all on function public.ev_sync_exchange(bigint,jsonb) from public,anon;
grant execute on function public.ev_sync_exchange(bigint,jsonb) to authenticated;
insert into storage.buckets(id,name,public) values('ev-photos','ev-photos',false);
create policy ev_photos_select on storage.objects for select to authenticated using (bucket_id='ev-photos' and (storage.foldername(name))[1]=(select auth.uid())::text);
create policy ev_photos_insert on storage.objects for insert to authenticated with check (bucket_id='ev-photos' and (storage.foldername(name))[1]=(select auth.uid())::text);
create policy ev_photos_update on storage.objects for update to authenticated using (bucket_id='ev-photos' and (storage.foldername(name))[1]=(select auth.uid())::text) with check (bucket_id='ev-photos' and (storage.foldername(name))[1]=(select auth.uid())::text);
