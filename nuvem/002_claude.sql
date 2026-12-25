-- O Claude entra com uma autorização própria (OAuth), com o mesmo acesso do
-- dono. Em troca, tudo o que ele altera ou apaga guarda a versão anterior, sem
-- exceção, e dá para voltar atrás.

create function interno.origem() returns text
language sql stable set search_path = '' as $$
  select case
    when auth.uid() is null then 'fora do app'
    when auth.jwt() ->> 'client_id' is not null then 'claude'
    else 'app'
  end
$$;

create or replace function interno.numerar() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'UPDATE' then
    if new.dono <> old.dono or new.tipo <> old.tipo or new.id <> old.id then
      raise exception 'A identificação do registro não muda';
    end if;
    if new.dados = old.dados and new.excluido = old.excluido then
      return old;
    end if;
  end if;
  perform pg_advisory_xact_lock(28418);
  new.seq := nextval('interno.ordem');
  new.alterado_em := now();
  new.alterado_por := interno.origem();
  return new;
end $$;

create or replace function interno.guardar_anterior() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  quem text := interno.origem();
begin
  if tg_op = 'UPDATE' and new.seq = old.seq then
    return null;
  end if;
  if tg_op = 'UPDATE' and quem = 'app' and not new.excluido
     and old.alterado_por = 'app' and exists (
    select 1 from interno.historico h
    where h.dono = old.dono and h.tipo = old.tipo and h.id = old.id
      and h.por = 'app' and h.quando > now() - interval '10 minutes'
  ) then
    return null;
  end if;
  insert into interno.historico (dono, tipo, id, acao, dados, excluido, seq, por)
  values (old.dono, old.tipo, old.id, tg_op, old.dados, old.excluido, old.seq, quem);
  return null;
end $$;

-- Versões anteriores de um registro, para conferir e voltar atrás.
create function public.versoes(p_tipo text, p_id text)
returns table (versao bigint, trocada_em timestamptz, trocada_por text, excluido boolean, dados jsonb)
language sql stable security definer set search_path = '' as $$
  select h.n, h.quando, h.por, h.excluido, h.dados
  from interno.historico h
  where h.dono = auth.uid() and h.tipo = p_tipo and h.id = p_id
  order by h.n desc
  limit 50
$$;
revoke all on function public.versoes(text, text) from public, anon;
grant execute on function public.versoes(text, text) to authenticated;
