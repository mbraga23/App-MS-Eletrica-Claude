-- Banco da MS Elétrica. Cada registro do app é uma linha com o conteúdo em JSON.
-- O dono só enxerga as próprias linhas, e toda mudança guarda a versão anterior.

create schema interno;
revoke all on schema interno from public, anon, authenticated;

create sequence interno.ordem;

create table public.registros (
  dono uuid not null default auth.uid() references auth.users (id) on delete restrict,
  tipo text not null check (tipo in ('cliente', 'item', 'orcamento', 'conferencia', 'ajustes')),
  id text not null check (length(id) between 1 and 64),
  dados jsonb not null check (jsonb_typeof(dados) = 'object'),
  excluido boolean not null default false,
  seq bigint not null default 0,
  alterado_em timestamptz not null default now(),
  alterado_por text not null default 'app',
  primary key (dono, tipo, id)
);
create index registros_dono_seq on public.registros (dono, seq);

create table interno.historico (
  n bigint generated always as identity primary key,
  dono uuid not null,
  tipo text not null,
  id text not null,
  acao text not null,
  dados jsonb not null,
  excluido boolean not null,
  seq bigint not null,
  por text not null,
  quando timestamptz not null default now()
);
create index historico_registro on interno.historico (dono, tipo, id, quando desc);

-- Numera cada mudança. A trava garante que a numeração siga a ordem de gravação:
-- sem ela, um aparelho poderia pular uma mudança que terminou depois.
create function interno.numerar() returns trigger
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
  new.alterado_por := case when auth.uid() is null then 'fora do app' else 'app' end;
  return new;
end $$;

-- Guarda como estava antes. Durante a digitação o app grava várias vezes: nesse
-- caso basta a versão de antes da sequência, uma a cada dez minutos.
create function interno.guardar_anterior() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  quem text := case when auth.uid() is null then 'fora do app' else 'app' end;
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

create trigger numerar before insert or update on public.registros
for each row execute function interno.numerar();
create trigger guardar_anterior after update or delete on public.registros
for each row execute function interno.guardar_anterior();

alter table public.registros enable row level security;
alter table interno.historico enable row level security;
revoke all on public.registros from public, anon, authenticated;
grant select, insert, update on public.registros to authenticated;
create policy "dono lê" on public.registros for select to authenticated
  using (dono = (select auth.uid()));
create policy "dono cria" on public.registros for insert to authenticated
  with check (dono = (select auth.uid()));
create policy "dono altera" on public.registros for update to authenticated
  using (dono = (select auth.uid())) with check (dono = (select auth.uid()));

-- Envia e recebe numa chamada só. Cada mudança diz sobre qual versão foi feita;
-- se a linha já andou, ela é recusada e o app junta as duas versões.
create function public.sincronizar(desde bigint, mudancas jsonb default '[]')
returns jsonb language plpgsql security invoker set search_path = '' as $$
declare
  eu uuid := auth.uid();
  m jsonb;
  atual bigint;
  novo bigint;
  aceitos jsonb := '[]';
  recusados jsonb := '[]';
  linhas jsonb;
begin
  if eu is null then
    raise exception 'Entre na sua conta' using errcode = '28000';
  end if;
  perform pg_advisory_xact_lock(28418);
  for m in select value from jsonb_array_elements(mudancas) loop
    select r.seq into atual from public.registros r
    where r.dono = eu and r.tipo = m ->> 'tipo' and r.id = m ->> 'id';
    if coalesce(atual, 0) <> (m ->> 'base')::bigint then
      recusados := recusados || jsonb_build_object('tipo', m -> 'tipo', 'id', m -> 'id');
      continue;
    end if;
    if atual is null then
      insert into public.registros (dono, tipo, id, dados, excluido)
      values (eu, m ->> 'tipo', m ->> 'id', m -> 'dados', coalesce((m ->> 'excluido')::boolean, false))
      returning seq into novo;
    else
      update public.registros r
      set dados = m -> 'dados', excluido = coalesce((m ->> 'excluido')::boolean, false)
      where r.dono = eu and r.tipo = m ->> 'tipo' and r.id = m ->> 'id'
      returning r.seq into novo;
    end if;
    aceitos := aceitos || jsonb_build_object('tipo', m -> 'tipo', 'id', m -> 'id', 'seq', novo);
  end loop;
  select coalesce(jsonb_agg(jsonb_build_object(
    'tipo', r.tipo, 'id', r.id, 'dados', r.dados, 'excluido', r.excluido, 'seq', r.seq
  ) order by r.seq), '[]') into linhas
  from public.registros r where r.dono = eu and r.seq > desde;
  return jsonb_build_object('aceitos', aceitos, 'recusados', recusados, 'registros', linhas);
end $$;
revoke all on function public.sincronizar(bigint, jsonb) from public, anon;
grant execute on function public.sincronizar(bigint, jsonb) to authenticated;

-- Só existe uma conta. Para dar acesso a outra pessoa, isto precisa ser revisto.
create function interno.conta_unica() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform pg_advisory_xact_lock(28419);
  if exists (select 1 from auth.users) then
    raise exception 'Este aplicativo já tem dono';
  end if;
  return new;
end $$;
create trigger conta_unica before insert on auth.users
for each row execute function interno.conta_unica();

-- Fotos das conferências: pasta privada, uma por dono.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('fotos', 'fotos', false, 8388608, array['image/jpeg', 'image/png', 'image/webp']);
create policy "dono vê fotos" on storage.objects for select to authenticated
  using (bucket_id = 'fotos' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "dono envia fotos" on storage.objects for insert to authenticated
  with check (bucket_id = 'fotos' and (storage.foldername(name))[1] = (select auth.uid())::text);

-- Leitura pronta para análise. Este esquema não é exposto na internet.
create schema analise;
revoke all on schema analise from public, anon, authenticated;

create view analise.clientes with (security_invoker = true) as
select r.id, r.dados ->> 'name' as nome, r.dados ->> 'city' as cidade,
  case r.dados ->> 'stage'
    when 'contact' then 'Primeiro contato' when 'quoted' then 'Só fiz orçamento'
    when 'closing' then 'Falta fechar' when 'closed' then 'Fechado, a executar'
    when 'done' then 'Serviço concluído' when 'lost' then 'Não fechou'
  end as situacao,
  (r.dados ->> 'created')::timestamptz as cadastrado_em,
  (r.dados ->> 'stageAt')::timestamptz as situacao_desde,
  r.alterado_em
from public.registros r where r.tipo = 'cliente' and not r.excluido;

create view analise.orcamentos with (security_invoker = true) as
select r.id, r.dados ->> 'number' as numero, c.nome as cliente, c.situacao,
  r.dados ->> 'title' as servico, (r.dados ->> 'date')::timestamptz as data,
  round(l.material, 2) as material, round(l.mao_de_obra, 2) as mao_de_obra,
  round(l.material + l.mao_de_obra, 2) as total,
  round(l.custo_itens + coalesce((r.dados ->> 'otherCosts')::numeric, 0) / 100, 2) as custo_previsto,
  l.materiais_sem_custo,
  round((r.dados ->> 'realCost')::numeric / 100, 2) as custo_real,
  (r.dados ->> 'realHours')::numeric as horas,
  r.alterado_em
from public.registros r
left join analise.clientes c on c.id = r.dados ->> 'clientId'
cross join lateral (
  select
    coalesce(sum(round(q * preco)) filter (where tipo = 'material'), 0)::bigint / 100.00 as material,
    coalesce(sum(round(q * preco)) filter (where tipo = 'service'), 0)::bigint / 100.00 as mao_de_obra,
    coalesce(sum(round(q * custo)), 0)::bigint / 100.00 as custo_itens,
    count(*) filter (where tipo = 'material' and custo is null) as materiais_sem_custo
  from (
    select i ->> 'kind' as tipo, (i ->> 'qty')::numeric as q,
      (i ->> 'price')::numeric as preco, (i ->> 'cost')::numeric as custo
    from jsonb_array_elements(coalesce(r.dados -> 'lines', '[]')) i
  ) x
) l
where r.tipo = 'orcamento' and not r.excluido;
