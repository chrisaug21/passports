-- Run in the Supabase SQL editor (project: tqxvtsdghobustiatiqm).
-- Safe to re-run. Independent of the matching mcp-server deploy: either can
-- go first.
--
-- mcp_connections.expires_at was set once (90 days after the row was created)
-- and never moved, so a connection died after 90 days even if used daily.
-- Now each successful use pushes it to 90 days from now, up to a hard limit of
-- 1 year after the user last approved the app (created_at, which
-- mcp-server/src/oauth/approve.js resets on every reconnect).
--
-- Only the UPDATE differs from the previous version of this function.
create or replace function public.mcp_validate_access_token(p_access_token_hash text)
returns table(connection_id uuid, user_id uuid, encrypted_refresh_token text)
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_row public.mcp_connections;
begin
  select * into v_row
  from public.mcp_connections
  where access_token_hash = p_access_token_hash;

  if v_row.id is null
     or v_row.revoked_at is not null
     or v_row.status = 'needs_reconnect'
     or v_row.expires_at < now()
     or v_row.access_token_expires_at < now() then
    raise exception 'invalid_token' using errcode = 'P0001';
  end if;

  -- greatest() so this only ever extends the expiry, never shortens it.
  update public.mcp_connections mc
  set last_used_at = now(),
      expires_at = greatest(
        mc.expires_at,
        least(now() + interval '90 days', mc.created_at + interval '1 year')
      )
  where mc.id = v_row.id;

  return query select v_row.id, v_row.user_id, v_row.encrypted_supabase_refresh_token;
end;
$function$;
