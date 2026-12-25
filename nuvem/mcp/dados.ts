// Leitura e escrita dos registros no mesmo formato do aplicativo
// (lib/data/models.dart). Dinheiro fica em centavos no banco e em reais aqui.

export type Json = Record<string, any>
export type Registro = { id: string; seq: number; dados: Json; alterado_em: string }

export const situacoes = {
  primeiro_contato: 'contact',
  so_fiz_orcamento: 'quoted',
  falta_fechar: 'closing',
  fechado_a_executar: 'closed',
  concluido: 'done',
  nao_fechou: 'lost',
} as const
export type Situacao = keyof typeof situacoes
export const nomesSituacao = Object.keys(situacoes) as [Situacao, ...Situacao[]]
export const situacaoDe = (stage: unknown) =>
  nomesSituacao.find((n) => situacoes[n] === stage) ?? 'primeiro_contato'

export const reais = (centavos: unknown) =>
  typeof centavos === 'number' ? Math.round(centavos) / 100 : null
export const centavos = (valor: number) => Math.round(valor * 100 + 1e-6)
const vezes = (q: number, c: number) => Math.round(q * c + 1e-6)

export const novoId = () =>
  (Date.now() * 1000).toString(36) +
  crypto.getRandomValues(new Uint32Array(1))[0].toString(36)

/** Data no fuso de quem usa o app, no formato AAAA-MM-DD. */
export const dia = (v: unknown) => {
  const d = new Date(String(v))
  return isNaN(+d) ? null : d.toLocaleDateString('sv-SE', { timeZone: 'America/Sao_Paulo' })
}
export const diasDesde = (v: unknown) => {
  const a = dia(v), b = dia(new Date().toISOString())
  return a && b ? Math.round((Date.parse(b) - Date.parse(a)) / 86400000) : null
}

export const semAcento = (s: unknown) =>
  String(s ?? '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase()

export function contas(q: Json) {
  let material = 0, servico = 0, custo = 0, semCusto = 0, semPreco = 0
  for (const l of q.lines ?? []) {
    const qtd = Number(l.qty ?? 1), preco = Number(l.price ?? 0)
    if (l.kind === 'service') servico += vezes(qtd, preco)
    else material += vezes(qtd, preco)
    if (typeof l.cost === 'number') custo += vezes(qtd, l.cost)
    else if (l.kind !== 'service') semCusto++
    if (qtd <= 0 || preco <= 0) semPreco++
  }
  const total = material + servico, previsto = custo + Number(q.otherCosts ?? 0)
  const real = typeof q.realCost === 'number' ? q.realCost : null
  const horas = typeof q.realHours === 'number' ? q.realHours : null
  return {
    material: reais(material),
    mao_de_obra: reais(servico),
    total: reais(total),
    itens_sem_preco: semPreco,
    custo_previsto: reais(previsto),
    materiais_sem_custo: semCusto,
    sobra_prevista: reais(total - previsto),
    gasto_real: reais(real),
    horas,
    sobra_real: real === null ? null : reais(total - real),
    sobra_por_hora: real === null || !horas ? null : reais((total - real) / horas),
  }
}

export function resumoCliente(r: Registro) {
  const d = r.dados
  return {
    id: r.id,
    nome: d.name ?? '',
    cidade: d.city ?? '',
    telefone: d.phone ?? '',
    situacao: situacaoDe(d.stage),
    dias_nessa_situacao: diasDesde(d.stageAt),
    cadastrado_em: dia(d.created),
  }
}

export function resumoOrcamento(r: Registro, clientes: Map<string, Registro>) {
  const d = r.dados, c = clientes.get(d.clientId)
  return {
    id: r.id,
    numero: d.number ?? '',
    cliente: c?.dados.name ?? null,
    cliente_id: c?.id ?? null,
    situacao_do_cliente: c ? situacaoDe(c.dados.stage) : null,
    servico: d.title ?? '',
    data: dia(d.date),
    dias: diasDesde(d.date),
    ...contas(d),
  }
}

export function detalheOrcamento(r: Registro, clientes: Map<string, Registro>) {
  const d = r.dados
  return {
    ...resumoOrcamento(r, clientes),
    resumo: d.summary ?? '',
    prazo: d.deadline ?? '',
    validade_dias: d.validityDays ?? 15,
    observacoes: d.notes ?? '',
    outros_custos: reais(d.otherCosts ?? 0),
    oferece_cartao: d.showCard !== false,
    itens: (d.lines ?? []).map((l: Json) => ({
      item_id: l.id,
      tipo: l.kind === 'service' ? 'mao_de_obra' : 'material',
      nome: l.name,
      quantidade: l.qty ?? 1,
      unidade: l.unit ?? 'un.',
      preco_unitario: reais(l.price ?? 0),
      custo_unitario: reais(l.cost),
      observacao: l.note ?? '',
    })),
  }
}

export type Item = {
  tipo: 'material' | 'mao_de_obra'
  nome: string
  quantidade: number
  unidade?: string
  preco_unitario?: number
  custo_unitario?: number
  observacao?: string
}

/** Sem preço, o item entra pendente e o app pede para completar. */
export const linhaDe = (i: Item): Json => ({
  id: novoId(),
  kind: i.tipo === 'mao_de_obra' ? 'service' : 'material',
  name: i.nome,
  unit: i.unidade ?? (i.tipo === 'mao_de_obra' ? 'serv.' : 'un.'),
  qty: i.quantidade,
  cost: i.custo_unitario === undefined ? null : centavos(i.custo_unitario),
  price: centavos(i.preco_unitario ?? 0),
  note: i.observacao ?? '',
})

export function proximoNumero(orcamentos: Registro[]) {
  const ano = dia(new Date().toISOString())!.slice(0, 4)
  let ultimo = 0
  for (const o of orcamentos) {
    const m = /^(\d{4})-(\d+)$/.exec(o.dados.number ?? '')
    if (m && m[1] === ano) ultimo = Math.max(ultimo, Number(m[2]))
  }
  return `${ano}-${String(ultimo + 1).padStart(3, '0')}`
}

function base64(b: Uint8Array) {
  let s = ''
  for (let i = 0; i < b.length; i += 32768) s += String.fromCharCode(...b.subarray(i, i + 32768))
  return btoa(s)
}

export class Banco {
  constructor(private supabase: any) {}

  async todos(tipo: string): Promise<Registro[]> {
    const linhas: Registro[] = []
    for (let de = 0; ; de += 500) {
      const { data, error } = await this.supabase
        .from('registros')
        .select('id, seq, dados, alterado_em')
        .eq('tipo', tipo)
        .eq('excluido', false)
        .order('seq')
        .range(de, de + 499)
      if (error) throw new Error('Não consegui ler o banco: ' + error.message)
      linhas.push(...data)
      if (data.length < 500) return linhas
    }
  }

  async mapa(tipo: string) {
    return new Map((await this.todos(tipo)).map((r) => [r.id, r]))
  }

  async um(tipo: string, id: string): Promise<Registro> {
    const { data, error } = await this.supabase
      .from('registros')
      .select('id, seq, dados, alterado_em')
      .eq('tipo', tipo)
      .eq('id', id)
      .eq('excluido', false)
      .maybeSingle()
    if (error) throw new Error('Não consegui ler o banco: ' + error.message)
    if (!data) throw new Error('Não existe registro com esse id. Procure de novo antes de alterar.')
    return data
  }

  async apagados(): Promise<(Registro & { tipo: string })[]> {
    const { data, error } = await this.supabase
      .from('registros')
      .select('tipo, id, seq, dados, alterado_em')
      .eq('excluido', true)
      .order('alterado_em', { ascending: false })
      .limit(100)
    if (error) throw new Error('Não consegui ler o banco: ' + error.message)
    return data
  }

  async versoes(tipo: string, id: string): Promise<Json[]> {
    const { data, error } = await this.supabase.rpc('versoes', { p_tipo: tipo, p_id: id })
    if (error) throw new Error('Não consegui ler o histórico: ' + error.message)
    return data
  }

  /** Lê também o que foi apagado, para recuperar. */
  async qualquer(tipo: string, id: string): Promise<Registro & { excluido: boolean }> {
    const { data, error } = await this.supabase
      .from('registros')
      .select('id, seq, dados, alterado_em, excluido')
      .eq('tipo', tipo)
      .eq('id', id)
      .maybeSingle()
    if (error) throw new Error('Não consegui ler o banco: ' + error.message)
    if (!data) throw new Error('Não existe registro com esse id.')
    return data
  }

  async foto(chave: string): Promise<{ base64: string; tipo: string }> {
    const dono = (await this.supabase.from('registros').select('dono').limit(1)).data?.[0]?.dono
    const { data, error } = await this.supabase.storage.from('fotos').download(`${dono}/${chave}`)
    if (error) throw new Error('A foto ainda não chegou à nuvem.')
    return { base64: base64(new Uint8Array(await data.arrayBuffer())), tipo: data.type || 'image/jpeg' }
  }

  /** Grava só se ninguém mexeu desde a leitura; [base] zero cria. */
  async gravar(tipo: string, id: string, base: number, dados: Json, excluido = false) {
    const { data, error } = await this.supabase.rpc('sincronizar', {
      desde: Number.MAX_SAFE_INTEGER,
      mudancas: [{ tipo, id, base, dados, excluido }],
    })
    if (error) throw new Error('O banco recusou a mudança: ' + error.message)
    if (data.recusados.length) {
      throw new Error('O registro mudou no app neste momento. Leia de novo e repita a alteração.')
    }
  }
}
