-- Além do Claude, outras IAs podem usar o mesmo servidor MCP. O histórico passa
-- a dizer qual delas mexeu, pelo nome com que se registrou.

create or replace function interno.origem() returns text
language sql stable security definer set search_path = '' as $$
  select case
    when auth.uid() is null then 'fora do app'
    when auth.jwt() ->> 'client_id' is null then 'app'
    else 'ia: ' || coalesce((
      select left(lower(c.client_name), 60) from auth.oauth_clients c
      where c.id::text = auth.jwt() ->> 'client_id'
    ), 'sem nome')
  end
$$;
