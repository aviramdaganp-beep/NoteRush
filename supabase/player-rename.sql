-- Teacher-authorized rename. Scores and grade groups remain attached to player UUID.
create table public.noterush_name_aliases (
 name_key text primary key,
 player_id uuid not null references public.noterush_players(id)
);
create index noterush_name_alias_player_idx on public.noterush_name_aliases(player_id);
alter table public.noterush_name_aliases enable row level security;
revoke all on public.noterush_name_aliases from public,anon,authenticated;
grant select on public.noterush_name_aliases to anon,authenticated;
grant select,insert,delete on public.noterush_name_aliases to service_role;
create policy alias_public_read on public.noterush_name_aliases for select to anon,authenticated using(true);
grant select on public.noterush_players to service_role;
grant update(display_name) on public.noterush_players to service_role;

create function public.noterush_guard_reserved_name() returns trigger
language plpgsql security invoker set search_path = pg_catalog, public as $$
begin
 perform pg_advisory_xact_lock(2491672081::bigint);
 if exists(select 1 from public.noterush_name_aliases a
   where a.name_key=lower(normalize(regexp_replace(btrim(new.display_name),'[[:space:]]+',' ','g'),NFKC))) then
   raise exception 'Name belongs to an existing player' using errcode='23505';
 end if;
 return new;
end;
$$;
revoke execute on function public.noterush_guard_reserved_name() from public,anon,authenticated;
create trigger noterush_reserved_name before insert on public.noterush_players
for each row execute function public.noterush_guard_reserved_name();

create function public.noterush_teacher_rename(p_player_id uuid,p_expected_name text,p_new_name text) returns jsonb
language plpgsql security invoker set search_path = pg_catalog, public as $$
declare old_player public.noterush_players%rowtype;
new_name text; new_key text;
begin
 perform pg_advisory_xact_lock(2491672081::bigint);
 new_name := normalize(regexp_replace(btrim(p_new_name),'[[:space:]]+',' ','g'),NFKC);
 if new_name is null or char_length(new_name) not between 1 and 30 or new_name ~ '[[:cntrl:]]' then
   raise exception 'Invalid name' using errcode='22023';
 end if;
 new_key := lower(new_name);
 select * into old_player from public.noterush_players where id=p_player_id for update;
 if not found then raise exception 'Player not found' using errcode='P0002'; end if;
 if old_player.display_name=new_name then return jsonb_build_object('id',old_player.id,'display_name',old_player.display_name,'name_key',old_player.name_key); end if;
 if old_player.display_name is distinct from p_expected_name then raise exception 'Player name changed; refresh first' using errcode='40001'; end if;
 if exists(select 1 from public.noterush_players where name_key=new_key and id<>p_player_id)
 or exists(select 1 from public.noterush_name_aliases where name_key=new_key and player_id<>p_player_id) then
   raise exception 'Name already in use' using errcode='23505';
 end if;
 if new_key<>old_player.name_key then
   delete from public.noterush_name_aliases where name_key=new_key and player_id=p_player_id;
   insert into public.noterush_name_aliases(name_key,player_id) values(old_player.name_key,p_player_id) on conflict(name_key) do nothing;
 end if;
 update public.noterush_players set display_name=new_name where id=p_player_id;
 return jsonb_build_object('id',p_player_id,'display_name',new_name,'name_key',new_key);
end;
$$;
revoke all on function public.noterush_teacher_rename(uuid,text,text) from public,anon,authenticated;
grant execute on function public.noterush_teacher_rename(uuid,text,text) to service_role;
